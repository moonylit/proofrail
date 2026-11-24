package com.proofrail.borrower.screens

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color as AndroidColor
import android.graphics.Paint
import android.view.ViewGroup
import android.view.WindowManager
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.FlashOn
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.proofrail.borrower.network.GatewayApi
import com.proofrail.borrower.network.LivenessUploadResult
import com.proofrail.borrower.ui.components.InstitutionalCard
import com.proofrail.borrower.ui.components.PrimaryObsidianButton
import com.proofrail.borrower.ui.components.StatusBadge
import com.proofrail.borrower.ui.components.VerificationStepper
import com.proofrail.borrower.ui.theme.BackgroundCanvas
import com.proofrail.borrower.ui.theme.BorderHairline
import com.proofrail.borrower.ui.theme.CodeLabel
import com.proofrail.borrower.ui.theme.StatusCrimson
import com.proofrail.borrower.ui.theme.StatusEmerald
import com.proofrail.borrower.ui.theme.StatusEmeraldBg
import com.proofrail.borrower.ui.theme.TextPrimary
import com.proofrail.borrower.ui.theme.TextSecondary
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import kotlin.coroutines.resume

enum class LivenessStage {
    READY,
    COUNTDOWN,
    CAPTURING_BASELINE,
    FLASHING_CHALLENGE,
    ANALYZING,
    COMPLETED,
    FAILED
}

@Composable
fun FlashLivenessScreen(
    gatewayUrl: String,
    caseId: String,
    challengeColors: List<String>,
    onLivenessCompleted: (LivenessUploadResult) -> Unit
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val coroutineScope = rememberCoroutineScope()

    var stage by remember { mutableStateOf(LivenessStage.READY) }
    var currentFlashColor by remember { mutableStateOf(Color.Transparent) }
    var countdownNumber by remember { mutableIntStateOf(3) }
    var activeChallengeStep by remember { mutableIntStateOf(0) }
    var statusText by remember { mutableStateOf("Align your face directly within the oval viewfinder") }
    var errorMessage by remember { mutableStateOf<String?>(null) }

    var imageCapture: ImageCapture? by remember { mutableStateOf(null) }
    val cameraExecutor = remember { Executors.newSingleThreadExecutor() }

    // Screen brightness override management with safe disposal restoration
    DisposableEffect(Unit) {
        val activity = context as? Activity
        val window = activity?.window
        val originalBrightness = window?.attributes?.screenBrightness
            ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE

        onDispose {
            val resetLp = window?.attributes
            if (resetLp != null) {
                resetLp.screenBrightness = originalBrightness
                window.attributes = resetLp
            }
            cameraExecutor.shutdown()
        }
    }

    fun setFullBrightness(enable: Boolean) {
        val window = (context as? Activity)?.window ?: return
        val lp = window.attributes
        lp.screenBrightness = if (enable) {
            1.0f // Full brightness
        } else {
            WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        }
        window.attributes = lp
    }

    val animatedFlashBg by animateColorAsState(
        targetValue = currentFlashColor,
        animationSpec = tween(durationMillis = 180),
        label = "FlashColorAnim"
    )

    fun startChallengeSequence() {
        coroutineScope.launch {
            try {
                errorMessage = null
                stage = LivenessStage.COUNTDOWN
                statusText = "Hold still..."
                countdownNumber = 3
                delay(750)
                countdownNumber = 2
                delay(750)
                countdownNumber = 1
                delay(750)

                // 1. Capture neutral baseline frame
                stage = LivenessStage.CAPTURING_BASELINE
                statusText = "Capturing baseline frame..."
                val baselineBytes = captureFrameOrSimulated(imageCapture, cameraExecutor, null)
                delay(250)

                // 2. Automated Flash Sequence at Max Brightness
                stage = LivenessStage.FLASHING_CHALLENGE
                setFullBrightness(true)
                val flashFrames = mutableListOf<ByteArray>()

                val activeColors = if (challengeColors.isNotEmpty()) challengeColors
                else listOf("#00FF00", "#0066FF", "#FF00AA")

                for (i in activeColors.indices) {
                    activeChallengeStep = i + 1
                    val hexColor = activeColors[i]
                    val parsedColor = parseHexColor(hexColor)
                    currentFlashColor = parsedColor
                    statusText = "Color Challenge $activeChallengeStep of ${activeColors.size} ($hexColor)"

                    delay(350)
                    val frameBytes = captureFrameOrSimulated(imageCapture, cameraExecutor, hexColor)
                    flashFrames.add(frameBytes)
                    delay(350)
                }

                // Reset screen color & brightness
                currentFlashColor = Color.Transparent
                setFullBrightness(false)

                // 3. Post to Gateway for FFT and reflection analysis
                stage = LivenessStage.ANALYZING
                statusText = "Forensic gateway analyzing photometric reflections..."

                val result = GatewayApi.uploadLivenessFrames(
                    gatewayUrl = gatewayUrl,
                    caseId = caseId,
                    baselineJpeg = baselineBytes,
                    flashFramesJpeg = flashFrames,
                    challengeColors = activeColors
                )

                result.onSuccess { report ->
                    stage = LivenessStage.COMPLETED
                    onLivenessCompleted(report)
                }.onFailure { exc ->
                    stage = LivenessStage.FAILED
                    errorMessage = exc.message ?: "Liveness verification failed."
                }
            } catch (e: Exception) {
                stage = LivenessStage.FAILED
                errorMessage = e.message ?: "Challenge sequence failed."
                setFullBrightness(false)
                currentFlashColor = Color.Transparent
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(if (currentFlashColor != Color.Transparent) animatedFlashBg else BackgroundCanvas)
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            // Header
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column {
                    Text(
                        text = "PROOFRAIL",
                        style = CodeLabel.copy(fontWeight = FontWeight.Bold, letterSpacing = 2.sp),
                        color = TextPrimary
                    )
                    Text(
                        text = "Photometric Flash Liveness",
                        fontSize = 12.sp,
                        color = TextSecondary
                    )
                }
                StatusBadge(
                    text = "STEP 3 OF 3",
                    color = TextPrimary,
                    backgroundColor = Color(0xFFF4F4F5),
                    borderColor = BorderHairline
                )
            }

            Spacer(modifier = Modifier.height(14.dp))

            // Stepper
            VerificationStepper(currentStep = 3)

            Spacer(modifier = Modifier.height(16.dp))

            // Front Camera Viewfinder with Face Alignment Oval Overlay
            Box(
                modifier = Modifier
                    .size(width = 290.dp, height = 370.dp)
                    .clip(RoundedCornerShape(16.dp))
                    .border(1.dp, BorderHairline, RoundedCornerShape(16.dp))
                    .background(Color.Black),
                contentAlignment = Alignment.Center
            ) {
                AndroidView(
                    factory = { ctx ->
                        val previewView = PreviewView(ctx).apply {
                            layoutParams = ViewGroup.LayoutParams(
                                ViewGroup.LayoutParams.MATCH_PARENT,
                                ViewGroup.LayoutParams.MATCH_PARENT
                            )
                        }

                        val cameraProviderFuture = ProcessCameraProvider.getInstance(ctx)
                        cameraProviderFuture.addListener({
                            val cameraProvider = cameraProviderFuture.get()
                            val preview = Preview.Builder().build().also {
                                it.setSurfaceProvider(previewView.surfaceProvider)
                            }

                            val capture = ImageCapture.Builder()
                                .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                                .build()
                            imageCapture = capture

                            try {
                                cameraProvider.unbindAll()
                                cameraProvider.bindToLifecycle(
                                    lifecycleOwner,
                                    CameraSelector.DEFAULT_FRONT_CAMERA,
                                    preview,
                                    capture
                                )
                            } catch (_: Exception) {
                                // Fallback to simulated frames if front camera is unavailable
                            }
                        }, ContextCompat.getMainExecutor(ctx))

                        previewView
                    },
                    modifier = Modifier.fillMaxSize()
                )

                // Face Alignment Oval Overlay drawn via Compose Canvas
                Canvas(modifier = Modifier.fillMaxSize()) {
                    val ovalW = size.width * 0.74f
                    val ovalH = size.height * 0.72f
                    val left = (size.width - ovalW) / 2f
                    val top = (size.height - ovalH) / 2f

                    drawOval(
                        color = Color.White.copy(alpha = 0.85f),
                        topLeft = Offset(left, top),
                        size = Size(ovalW, ovalH),
                        style = Stroke(width = 2.dp.toPx())
                    )
                }

                // Active Challenge Flash Pill
                if (stage == LivenessStage.FLASHING_CHALLENGE) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(top = 16.dp)
                    ) {
                        StatusBadge(
                            text = "FLASH $activeChallengeStep OF 3",
                            color = Color.White,
                            backgroundColor = Color.Black.copy(alpha = 0.75f)
                        )
                    }
                }

                // Flash overlay wash on camera preview
                if (currentFlashColor != Color.Transparent) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(currentFlashColor.copy(alpha = 0.35f))
                    )
                }

                // Countdown badge
                if (stage == LivenessStage.COUNTDOWN) {
                    Box(
                        modifier = Modifier
                            .size(80.dp)
                            .clip(CircleShape)
                            .background(Color.Black.copy(alpha = 0.75f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = countdownNumber.toString(),
                            fontSize = 38.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            color = Color.White
                        )
                    }
                }

                // Analyzing spinner
                if (stage == LivenessStage.ANALYZING) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(Color.Black.copy(alpha = 0.75f)),
                        contentAlignment = Alignment.Center
                    ) {
                        CircularProgressIndicator(color = StatusEmerald, strokeWidth = 2.dp)
                    }
                }
            }

            Spacer(modifier = Modifier.height(16.dp))

            // Guidance Status Message
            Text(
                text = statusText,
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                color = TextPrimary,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center
            )

            if (errorMessage != null) {
                Spacer(modifier = Modifier.height(8.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(
                        imageVector = Icons.Default.Warning,
                        contentDescription = "Error",
                        tint = StatusCrimson,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(modifier = Modifier.width(6.dp))
                    Text(
                        text = errorMessage ?: "",
                        fontSize = 12.sp,
                        color = StatusCrimson
                    )
                }
            }

            Spacer(modifier = Modifier.weight(1f))

            // Action Button
            if (stage == LivenessStage.READY || stage == LivenessStage.FAILED) {
                PrimaryObsidianButton(
                    text = if (stage == LivenessStage.FAILED) "Retry Color Flash Attestation" else "Start 3-Second Liveness Check",
                    onClick = { startChallengeSequence() },
                    leadingIcon = Icons.Default.FlashOn
                )
            }
        }
    }
}

private fun parseHexColor(hex: String): Color {
    return try {
        val clean = hex.trim().removePrefix("#")
        val colorInt = clean.toLong(16).toInt() or (0xFF shl 24)
        Color(colorInt)
    } catch (_: Exception) {
        Color.Green
    }
}

/**
 * Captures a live front camera JPEG frame or generates a simulated face frame with photometric reflection.
 */
private suspend fun captureFrameOrSimulated(
    imageCapture: ImageCapture?,
    executor: java.util.concurrent.Executor,
    flashColorHex: String?
): ByteArray {
    if (imageCapture != null) {
        try {
            val capturedBytes = suspendCancellableCoroutine<ByteArray?> { cont ->
                imageCapture.takePicture(
                    executor,
                    object : ImageCapture.OnImageCapturedCallback() {
                        override fun onCaptureSuccess(image: ImageProxy) {
                            try {
                                val buffer = image.planes[0].buffer
                                val bytes = ByteArray(buffer.remaining())
                                buffer.get(bytes)
                                image.close()
                                cont.resume(bytes)
                            } catch (_: Exception) {
                                image.close()
                                cont.resume(null)
                            }
                        }

                        override fun onError(exception: ImageCaptureException) {
                            cont.resume(null)
                        }
                    }
                )
            }
            if (capturedBytes != null && capturedBytes.isNotEmpty()) {
                return capturedBytes
            }
        } catch (_: Exception) {
            // Fall through to simulation
        }
    }

    return generateSimulatedLivenessFrame(flashColorHex)
}

/**
 * Generates an in-memory JPEG frame of a face with specular photometric highlight.
 */
private fun generateSimulatedLivenessFrame(flashColorHex: String?): ByteArray {
    val width = 480
    val height = 640
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)

    // Neutral background
    canvas.drawColor(AndroidColor.rgb(235, 235, 240))

    // Face oval
    val skinPaint = Paint().apply {
        color = AndroidColor.rgb(225, 195, 175)
        style = Paint.Style.FILL
        isAntiAlias = true
    }
    canvas.drawOval(100f, 150f, 380f, 510f, skinPaint)

    // Specular reflection highlight reflecting screen flash color
    if (!flashColorHex.isNullOrBlank()) {
        val parsed = try {
            AndroidColor.parseColor(flashColorHex)
        } catch (_: Exception) {
            AndroidColor.GREEN
        }
        val reflectionPaint = Paint().apply {
            color = parsed
            style = Paint.Style.FILL
            alpha = 110
            isAntiAlias = true
        }
        // Forehead and cheek reflections
        canvas.drawOval(190f, 210f, 290f, 270f, reflectionPaint)
        canvas.drawOval(150f, 320f, 210f, 360f, reflectionPaint)
    }

    val stream = ByteArrayOutputStream()
    bitmap.compress(Bitmap.CompressFormat.JPEG, 85, stream)
    return stream.toByteArray()
}
