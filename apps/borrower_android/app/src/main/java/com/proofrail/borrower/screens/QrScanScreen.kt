package com.proofrail.borrower.screens

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Rect as AndroidRect
import android.util.Size
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.ViewGroup
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.core.TorchState
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.animateRectAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CameraAlt
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.FlashlightOff
import androidx.compose.material.icons.filled.FlashlightOn
import androidx.compose.material.icons.filled.NetworkCheck
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.google.mlkit.vision.barcode.BarcodeScannerOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.ZoomSuggestionOptions
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import com.proofrail.borrower.network.GatewayApi
import com.proofrail.borrower.ui.components.InstitutionalCard
import com.proofrail.borrower.ui.components.PrimaryObsidianButton
import com.proofrail.borrower.ui.components.SecondaryOutlineButton
import com.proofrail.borrower.ui.components.StatusBadge
import com.proofrail.borrower.ui.components.VerificationStepper
import com.proofrail.borrower.ui.theme.BackgroundCanvas
import com.proofrail.borrower.ui.theme.BorderHairline
import com.proofrail.borrower.ui.theme.CodeLabel
import com.proofrail.borrower.ui.theme.PrimaryButton
import com.proofrail.borrower.ui.theme.PrimaryButtonText
import com.proofrail.borrower.ui.theme.StatusAmber
import com.proofrail.borrower.ui.theme.StatusCrimson
import com.proofrail.borrower.ui.theme.StatusCrimsonBg
import com.proofrail.borrower.ui.theme.StatusEmerald
import com.proofrail.borrower.ui.theme.StatusEmeraldBg
import com.proofrail.borrower.ui.theme.SurfaceCard
import com.proofrail.borrower.ui.theme.TextPrimary
import com.proofrail.borrower.ui.theme.TextSecondary
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.net.URI
import java.net.URLDecoder
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.max
import kotlin.math.min

data class QrPayloadResult(
    val gatewayUrl: String,
    val caseId: String,
    val flashChallenge: List<String>,
    val expiresAt: String?
)

object QrPayloadParser {
    private val DEFAULT_FLASH_CHALLENGE = listOf("#00FF00", "#0066FF", "#FF00AA")

    /**
     * Parses ProofRail QR payloads and deep links across all supported formats:
     * 1. Clean React URL: http(s)://<host>:<port>/verify/<case_id>?...
     * 2. Hash URL: http(s)://<host>:<port>/#/verify/<case_id>
     * 3. Deep Link: proofrail://verify?gateway=<url>&case_id=<id> or proofrail://verify/<id>?gateway=<url>
     * 4. Legacy JSON: { "gateway_url": "...", "case_id": "...", "flash_challenge": [...] }
     */
    fun parse(rawInput: String): QrPayloadResult? {
        val trimmed = rawInput.trim()
        if (trimmed.isEmpty()) return null

        // 1. JSON payload
        if (trimmed.startsWith("{")) {
            try {
                val obj = JSONObject(trimmed)
                val gatewayUrl = GatewayApi.normalizeGatewayUrl(obj.optString("gateway_url", ""))
                val caseId = obj.optString("case_id", "").trim()
                if (gatewayUrl.isNotEmpty() && caseId.isNotEmpty()) {
                    val challengeList = mutableListOf<String>()
                    val challengeArray = obj.optJSONArray("flash_challenge")
                    if (challengeArray != null) {
                        for (i in 0 until challengeArray.length()) {
                            val c = challengeArray.optString(i, "").trim()
                            if (c.isNotEmpty()) challengeList.add(c)
                        }
                    }
                    if (challengeList.isEmpty()) {
                        challengeList.addAll(DEFAULT_FLASH_CHALLENGE)
                    }
                    val expiresAt = obj.optString("expires_at", "").trim().ifEmpty { null }
                    return QrPayloadResult(
                        gatewayUrl = gatewayUrl,
                        caseId = caseId,
                        flashChallenge = challengeList,
                        expiresAt = expiresAt
                    )
                }
            } catch (_: Exception) {
                return null
            }
            return null
        }

        // 2. Deep link: proofrail://verify...
        if (trimmed.startsWith("proofrail://verify", ignoreCase = true)) {
            try {
                val uri = URI(trimmed)
                val queryMap = parseQueryString(uri.rawQuery)
                var caseId = (queryMap["case_id"] ?: queryMap["id"] ?: queryMap["caseId"])
                    ?.trim()
                    ?.trimEnd('/')
                if (caseId.isNullOrBlank()) {
                    val cleanPath = (uri.path ?: "").trim().trim('/')
                    if (cleanPath.isNotEmpty()) {
                        caseId = cleanPath.substringBefore('/').trim()
                    }
                }
                val rawGateway = queryMap["gateway"]
                    ?: queryMap["gateway_url"]
                    ?: queryMap["gw"]
                    ?: "http://10.0.2.2:4000"
                val gatewayUrl = GatewayApi.normalizeGatewayUrl(rawGateway)
                val challenge = parseChallengeParam(queryMap["flash"] ?: queryMap["flash_challenge"])

                if (!caseId.isNullOrBlank() && gatewayUrl.isNotEmpty()) {
                    return QrPayloadResult(
                        gatewayUrl = gatewayUrl,
                        caseId = caseId,
                        flashChallenge = challenge,
                        expiresAt = null
                    )
                }
            } catch (_: Exception) {
                return null
            }
            return null
        }

        // 3. HTTP / HTTPS URL (clean path /verify/<id> or legacy hash /#/verify/<id>)
        if (trimmed.startsWith("http://", ignoreCase = true) || trimmed.startsWith("https://", ignoreCase = true)) {
            try {
                val uri = URI(trimmed)
                val host = uri.host ?: return null
                val scheme = (uri.scheme ?: "http").lowercase()
                val port = uri.port
                val gatewayUrl = if (port != -1) "$scheme://$host:$port" else "$scheme://$host"

                val queryMap = parseQueryString(uri.rawQuery)
                var caseId: String? = null

                val fragment = uri.fragment
                if (!fragment.isNullOrBlank()) {
                    val cleanFrag = fragment.trim().removePrefix("/")
                    if (cleanFrag.startsWith("verify/", ignoreCase = true)) {
                        caseId = cleanFrag.substringAfter("verify/")
                            .substringBefore('?')
                            .substringBefore('#')
                            .trim()
                            .trimEnd('/')
                            .substringBefore('/')
                    }
                }

                if (caseId.isNullOrBlank()) {
                    val path = uri.path ?: ""
                    val verifyMarkerIdx = path.indexOf("/verify/", ignoreCase = true)
                    if (verifyMarkerIdx >= 0) {
                        caseId = path.substring(verifyMarkerIdx + "/verify/".length)
                            .substringBefore('?')
                            .substringBefore('#')
                            .trim()
                            .trimEnd('/')
                            .substringBefore('/')
                    } else {
                        caseId = (queryMap["case_id"] ?: queryMap["id"] ?: queryMap["caseId"])
                            ?.trim()
                            ?.trimEnd('/')
                    }
                }

                if (!caseId.isNullOrBlank()) {
                    val challenge = parseChallengeParam(queryMap["flash"] ?: queryMap["flash_challenge"])
                    return QrPayloadResult(
                        gatewayUrl = gatewayUrl,
                        caseId = caseId.trim(),
                        flashChallenge = challenge,
                        expiresAt = null
                    )
                }
            } catch (_: Exception) {
                return null
            }
        }

        return null
    }

    private fun parseChallengeParam(rawFlash: String?): List<String> {
        if (rawFlash.isNullOrBlank()) return DEFAULT_FLASH_CHALLENGE
        val parsed = rawFlash.split(',')
            .map { it.trim() }
            .filter { it.isNotEmpty() }
        return if (parsed.size >= 3) parsed.take(3) else DEFAULT_FLASH_CHALLENGE
    }

    private fun parseQueryString(query: String?): Map<String, String> {
        if (query.isNullOrBlank()) return emptyMap()
        val result = mutableMapOf<String, String>()
        for (pair in query.split('&')) {
            val idx = pair.indexOf('=')
            if (idx > 0) {
                val key = decodePart(pair.substring(0, idx)).trim()
                val value = decodePart(pair.substring(idx + 1)).trim()
                if (key.isNotEmpty()) {
                    result[key] = value
                }
            }
        }
        return result
    }

    private fun decodePart(raw: String): String {
        return try {
            URLDecoder.decode(raw, "UTF-8")
        } catch (_: Exception) {
            raw
        }
    }
}

private fun mapBoundingBoxToPreview(
    bbox: AndroidRect,
    imageWidth: Int,
    imageHeight: Int,
    rotationDegrees: Int,
    previewWidth: Float,
    previewHeight: Float
): Rect {
    if (previewWidth <= 0f || previewHeight <= 0f || imageWidth <= 0 || imageHeight <= 0) {
        return Rect.Zero
    }
    val rotatedW = if (rotationDegrees == 90 || rotationDegrees == 270) {
        imageHeight.toFloat()
    } else {
        imageWidth.toFloat()
    }
    val rotatedH = if (rotationDegrees == 90 || rotationDegrees == 270) {
        imageWidth.toFloat()
    } else {
        imageHeight.toFloat()
    }

    // PreviewView uses FILL_CENTER (uniform scale filling viewport and center-cropping overflow)
    val scale = max(previewWidth / rotatedW, previewHeight / rotatedH)
    val scaledW = rotatedW * scale
    val scaledH = rotatedH * scale
    val offsetX = (scaledW - previewWidth) / 2f
    val offsetY = (scaledH - previewHeight) / 2f

    val left = (bbox.left * scale - offsetX).coerceIn(16f, previewWidth - 48f)
    val top = (bbox.top * scale - offsetY).coerceIn(16f, previewHeight - 48f)
    val right = (bbox.right * scale - offsetX).coerceIn(left + 48f, previewWidth - 16f)
    val bottom = (bbox.bottom * scale - offsetY).coerceIn(top + 48f, previewHeight - 16f)

    // Pad slightly so reticle frames the QR code cleanly
    val pad = ((right - left) * 0.12f).coerceIn(8f, 22f)
    return Rect(
        left = max(12f, left - pad),
        top = max(12f, top - pad),
        right = min(previewWidth - 12f, right + pad),
        bottom = min(previewHeight - 12f, bottom + pad)
    )
}

@SuppressLint("UnsafeOptInUsageError", "ClickableViewAccessibility")
@Composable
fun QrScanScreen(
    onHandshakeSuccess: (QrPayloadResult) -> Unit
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val coroutineScope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current

    val prefs = remember { context.getSharedPreferences("proofrail_prefs", Context.MODE_PRIVATE) }
    val initialGatewayUrl = remember {
        prefs.getString("last_gateway_url", "http://10.0.2.2:4000") ?: "http://10.0.2.2:4000"
    }

    var isManualEntry by remember { mutableStateOf(false) }
    var manualGatewayUrl by remember { mutableStateOf(initialGatewayUrl) }
    var manualCaseId by remember { mutableStateOf("") }
    var errorMessage by remember { mutableStateOf<String?>(null) }

    // Camera + QR lock-on states
    var transientBanner by remember { mutableStateOf<String?>(null) }
    var isLockedSuccess by remember { mutableStateOf(false) }
    var lockedQrPayload by remember { mutableStateOf<QrPayloadResult?>(null) }
    var lockedTargetRect by remember { mutableStateOf<Rect?>(null) }
    var potentialTrackRect by remember { mutableStateOf<Rect?>(null) }
    var previewWidthPx by remember { mutableFloatStateOf(0f) }
    var previewHeightPx by remember { mutableFloatStateOf(0f) }

    var activeCamera by remember { mutableStateOf<Camera?>(null) }
    var currentZoomRatio by remember { mutableFloatStateOf(1.0f) }
    var maxZoomRatio by remember { mutableFloatStateOf(4.0f) }
    var minZoomRatio by remember { mutableFloatStateOf(1.0f) }
    var torchEnabled by remember { mutableStateOf(false) }
    var hasFlashUnit by remember { mutableStateOf(false) }

    // Thread-safe atomic navigation guard so frames cannot race or double-trigger
    val hasLockedQr = remember { AtomicBoolean(false) }
    val lastAutoZoomMs = remember { AtomicLong(0L) }
    val lastWarningMs = remember { AtomicLong(0L) }

    // Health check test state for Manual mode
    var isTestingHealth by remember { mutableStateOf(false) }
    var healthTestResult by remember { mutableStateOf<String?>(null) }
    var healthTestSuccess by remember { mutableStateOf<Boolean?>(null) }

    // Auto-clear transient unrecognized QR banner
    LaunchedEffect(transientBanner) {
        if (transientBanner != null && !isLockedSuccess) {
            delay(2600L)
            transientBanner = null
        }
    }

    // Lock-on zoom boost + emerald reticle landing animation + main-thread navigation
    LaunchedEffect(isLockedSuccess, lockedQrPayload) {
        val payload = lockedQrPayload
        if (!isLockedSuccess || payload == null) return@LaunchedEffect

        haptic.performHapticFeedback(HapticFeedbackType.LongPress)

        val cam = activeCamera
        if (cam != null) {
            val upperLimit = min(maxZoomRatio, 4.0f)
            val startZoom = currentZoomRatio.coerceAtLeast(minZoomRatio)
            val boostTarget = (startZoom * 1.35f).coerceIn(min(upperLimit, 1.35f), upperLimit)
            if (boostTarget > startZoom + 0.05f) {
                val steps = 8
                for (step in 1..steps) {
                    val fraction = step / steps.toFloat()
                    val stepZoom = startZoom + (boostTarget - startZoom) * fraction
                    cam.cameraControl.setZoomRatio(stepZoom)
                    delay(35L)
                }
            }
        }

        delay(120L)
        prefs.edit().putString("last_gateway_url", payload.gatewayUrl).apply()
        onHandshakeSuccess(payload)
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(BackgroundCanvas)
            .padding(20.dp)
    ) {
        // Institutional Top Header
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
                    text = "Borrower Verification Terminal",
                    fontSize = 12.sp,
                    color = TextSecondary
                )
            }
            StatusBadge(
                text = "STEP 1 OF 3",
                color = TextPrimary,
                backgroundColor = Color(0xFFF4F4F5),
                borderColor = BorderHairline
            )
        }

        Spacer(modifier = Modifier.height(14.dp))
        VerificationStepper(currentStep = 1)
        Spacer(modifier = Modifier.height(16.dp))

        // Mode Selector Tab (Scan QR vs Manual Entry)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(8.dp))
                .background(SurfaceCard)
                .border(1.dp, BorderHairline, RoundedCornerShape(8.dp))
                .padding(3.dp)
        ) {
            Box(
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(6.dp))
                    .background(if (!isManualEntry) PrimaryButton else Color.Transparent)
                    .clickable {
                        hasLockedQr.set(false)
                        isLockedSuccess = false
                        lockedQrPayload = null
                        lockedTargetRect = null
                        potentialTrackRect = null
                        isManualEntry = false
                    }
                    .padding(vertical = 10.dp),
                contentAlignment = Alignment.Center
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(
                        imageVector = Icons.Default.CameraAlt,
                        contentDescription = "Scan QR",
                        tint = if (!isManualEntry) PrimaryButtonText else TextSecondary,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(modifier = Modifier.width(6.dp))
                    Text(
                        text = "Scan QR Code",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (!isManualEntry) PrimaryButtonText else TextSecondary
                    )
                }
            }

            Box(
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(6.dp))
                    .background(if (isManualEntry) PrimaryButton else Color.Transparent)
                    .clickable { isManualEntry = true }
                    .padding(vertical = 10.dp),
                contentAlignment = Alignment.Center
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(
                        imageVector = Icons.Default.Edit,
                        contentDescription = "Manual Entry",
                        tint = if (isManualEntry) PrimaryButtonText else TextSecondary,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(modifier = Modifier.width(6.dp))
                    Text(
                        text = "Manual Pairing",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (isManualEntry) PrimaryButtonText else TextSecondary
                    )
                }
            }
        }

        Spacer(modifier = Modifier.height(16.dp))

        if (!isManualEntry) {
            val cameraProviderFuture = remember { ProcessCameraProvider.getInstance(context) }
            val analysisExecutor = remember { Executors.newSingleThreadExecutor() }

            DisposableEffect(lifecycleOwner) {
                onDispose {
                    try {
                        cameraProviderFuture.get().unbindAll()
                    } catch (_: Exception) {
                        // Ignore unbind errors during disposal
                    }
                    analysisExecutor.shutdownNow()
                }
            }

            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .clip(RoundedCornerShape(12.dp))
                    .border(1.dp, BorderHairline, RoundedCornerShape(12.dp))
                    .background(Color.Black),
                contentAlignment = Alignment.Center
            ) {
                val boxWidthPx = with(density) { maxWidth.toPx() }
                val boxHeightPx = with(density) { maxHeight.toPx() }
                LaunchedEffect(boxWidthPx, boxHeightPx) {
                    previewWidthPx = boxWidthPx
                    previewHeightPx = boxHeightPx
                }

                AndroidView(
                    factory = { ctx ->
                        val previewView = PreviewView(ctx).apply {
                            layoutParams = ViewGroup.LayoutParams(
                                ViewGroup.LayoutParams.MATCH_PARENT,
                                ViewGroup.LayoutParams.MATCH_PARENT
                            )
                            scaleType = PreviewView.ScaleType.FILL_CENTER
                            implementationMode = PreviewView.ImplementationMode.COMPATIBLE
                        }

                        val mainExecutor = ContextCompat.getMainExecutor(ctx)

                        // Pinch-to-zoom + Tap-to-focus gesture handling
                        val scaleDetector = ScaleGestureDetector(
                            ctx,
                            object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
                                override fun onScale(detector: ScaleGestureDetector): Boolean {
                                    val cam = activeCamera ?: return false
                                    if (hasLockedQr.get()) return false
                                    val zState = cam.cameraInfo.zoomState.value
                                    val current = zState?.zoomRatio ?: currentZoomRatio
                                    val minZ = zState?.minZoomRatio ?: 1.0f
                                    val maxZ = zState?.maxZoomRatio ?: 4.0f
                                    val next = (current * detector.scaleFactor).coerceIn(minZ, min(maxZ, 5.0f))
                                    cam.cameraControl.setZoomRatio(next)
                                    return true
                                }
                            }
                        )

                        previewView.setOnTouchListener { view, event ->
                            scaleDetector.onTouchEvent(event)
                            if (event.action == MotionEvent.ACTION_UP && !scaleDetector.isInProgress) {
                                val cam = activeCamera
                                if (cam != null) {
                                    val factory = previewView.meteringPointFactory
                                    val afPoint = factory.createPoint(event.x, event.y)
                                    val action = FocusMeteringAction.Builder(
                                        afPoint,
                                        FocusMeteringAction.FLAG_AF or FocusMeteringAction.FLAG_AE
                                    )
                                        .setAutoCancelDuration(3, TimeUnit.SECONDS)
                                        .build()
                                    cam.cameraControl.startFocusAndMetering(action)
                                }
                                view.performClick()
                            }
                            true
                        }

                        cameraProviderFuture.addListener({
                            val cameraProvider = cameraProviderFuture.get()
                            val preview = Preview.Builder().build().also {
                                it.setSurfaceProvider(previewView.surfaceProvider)
                            }

                            val zoomCallback = ZoomSuggestionOptions.ZoomCallback { suggestedRatio ->
                                val cam = activeCamera ?: return@ZoomCallback false
                                if (hasLockedQr.get()) return@ZoomCallback false
                                val now = System.currentTimeMillis()
                                if (now - lastAutoZoomMs.get() < 180L) return@ZoomCallback true

                                val zState = cam.cameraInfo.zoomState.value
                                val minZ = zState?.minZoomRatio ?: 1.0f
                                val maxZ = min(zState?.maxZoomRatio ?: 4.0f, 4.0f)
                                val curZ = zState?.zoomRatio ?: currentZoomRatio
                                val target = suggestedRatio.coerceIn(minZ, maxZ)

                                if (target > curZ + 0.08f) {
                                    lastAutoZoomMs.set(now)
                                    val stepped = (curZ + (target - curZ) * 0.55f).coerceIn(minZ, maxZ)
                                    cam.cameraControl.setZoomRatio(stepped)
                                    true
                                } else {
                                    false
                                }
                            }

                            val scannerOptions = BarcodeScannerOptions.Builder()
                                .setBarcodeFormats(Barcode.FORMAT_QR_CODE)
                                .enableAllPotentialBarcodes()
                                .setZoomSuggestionOptions(
                                    ZoomSuggestionOptions.Builder(zoomCallback)
                                        .setMaxSupportedZoomRatio(4.0f)
                                        .build()
                                )
                                .build()
                            val barcodeScanner = BarcodeScanning.getClient(scannerOptions)

                            val resolutionSelector = ResolutionSelector.Builder()
                                .setResolutionStrategy(
                                    ResolutionStrategy(
                                        Size(1280, 720),
                                        ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER
                                    )
                                )
                                .build()

                            val imageAnalysis = ImageAnalysis.Builder()
                                .setResolutionSelector(resolutionSelector)
                                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                                .build()

                            imageAnalysis.setAnalyzer(analysisExecutor) { imageProxy ->
                                val mediaImage = imageProxy.image
                                if (mediaImage == null || hasLockedQr.get()) {
                                    imageProxy.close()
                                    return@setAnalyzer
                                }

                                val rotation = imageProxy.imageInfo.rotationDegrees
                                val imgW = imageProxy.width
                                val imgH = imageProxy.height
                                val image = InputImage.fromMediaImage(mediaImage, rotation)

                                try {
                                    barcodeScanner.process(image)
                                        .addOnSuccessListener(mainExecutor) { barcodes ->
                                            if (hasLockedQr.get()) return@addOnSuccessListener

                                            var sawUnrecognized = false
                                            var smallestTrackRect: Rect? = null

                                            for (barcode in barcodes) {
                                                val raw = barcode.rawValue
                                                val bbox = barcode.boundingBox
                                                val mappedRect = if (bbox != null && previewWidthPx > 0f && previewHeightPx > 0f) {
                                                    mapBoundingBoxToPreview(
                                                        bbox = bbox,
                                                        imageWidth = imgW,
                                                        imageHeight = imgH,
                                                        rotationDegrees = rotation,
                                                        previewWidth = previewWidthPx,
                                                        previewHeight = previewHeightPx
                                                    )
                                                } else {
                                                    null
                                                }

                                                if (!raw.isNullOrBlank()) {
                                                    val parsed = QrPayloadParser.parse(raw)
                                                    if (parsed != null) {
                                                        if (hasLockedQr.compareAndSet(false, true)) {
                                                            potentialTrackRect = null
                                                            transientBanner = null
                                                            lockedTargetRect = mappedRect
                                                            lockedQrPayload = parsed
                                                            isLockedSuccess = true
                                                        }
                                                        return@addOnSuccessListener
                                                    } else {
                                                        sawUnrecognized = true
                                                    }
                                                } else if (bbox != null) {
                                                    // Potential/distant QR detected before raw decode: smart auto-zoom closer
                                                    smallestTrackRect = mappedRect
                                                    val rotatedW = if (rotation == 90 || rotation == 270) imgH.toFloat() else imgW.toFloat()
                                                    val widthFraction = bbox.width().toFloat() / max(1f, rotatedW)
                                                    if (widthFraction < 0.28f) {
                                                        val cam = activeCamera
                                                        val now = System.currentTimeMillis()
                                                        if (cam != null && now - lastAutoZoomMs.get() >= 250L) {
                                                            lastAutoZoomMs.set(now)
                                                            val zState = cam.cameraInfo.zoomState.value
                                                            val curZ = zState?.zoomRatio ?: 1.0f
                                                            val maxZ = min(zState?.maxZoomRatio ?: 4.0f, 4.0f)
                                                            val desired = (0.34f / max(0.06f, widthFraction)) * curZ
                                                            val target = desired.coerceIn(curZ + 0.15f, maxZ)
                                                            if (target > curZ + 0.05f && curZ < maxZ - 0.05f) {
                                                                cam.cameraControl.setZoomRatio(
                                                                    (curZ + (target - curZ) * 0.45f).coerceAtMost(maxZ)
                                                                )
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            potentialTrackRect = smallestTrackRect

                                            if (sawUnrecognized) {
                                                val now = System.currentTimeMillis()
                                                if (now - lastWarningMs.get() > 1500L) {
                                                    lastWarningMs.set(now)
                                                    transientBanner = "Unrecognized QR code — scan the ProofRail Lender QR"
                                                }
                                            }
                                        }
                                        .addOnCompleteListener {
                                            imageProxy.close()
                                        }
                                } catch (_: Exception) {
                                    imageProxy.close()
                                }
                            }

                            try {
                                cameraProvider.unbindAll()
                                val cam = cameraProvider.bindToLifecycle(
                                    lifecycleOwner,
                                    CameraSelector.DEFAULT_BACK_CAMERA,
                                    preview,
                                    imageAnalysis
                                )
                                activeCamera = cam
                                hasFlashUnit = cam.cameraInfo.hasFlashUnit()

                                cam.cameraInfo.zoomState.observe(lifecycleOwner) { z ->
                                    currentZoomRatio = z.zoomRatio
                                    minZoomRatio = z.minZoomRatio
                                    maxZoomRatio = z.maxZoomRatio
                                }
                                cam.cameraInfo.torchState.observe(lifecycleOwner) { state ->
                                    torchEnabled = (state == TorchState.ON)
                                }

                                // Enable initial center autofocus once previewView has layout dimensions
                                previewView.post {
                                    if (previewView.width > 0 && previewView.height > 0) {
                                        val centerPoint = previewView.meteringPointFactory.createPoint(
                                            previewView.width / 2f,
                                            previewView.height / 2f
                                        )
                                        cam.cameraControl.startFocusAndMetering(
                                            FocusMeteringAction.Builder(centerPoint).build()
                                        )
                                    }
                                }
                            } catch (exc: Exception) {
                                errorMessage = "Camera error: ${exc.message}"
                            }
                        }, mainExecutor)

                        previewView
                    },
                    modifier = Modifier.fillMaxSize()
                )

                // Compute animated corner reticle rect (glides from center viewfinder to detected QR rect)
                val centerBoxSizePx = with(density) { 232.dp.toPx() }
                val defaultCenterRect = Rect(
                    left = (boxWidthPx - centerBoxSizePx) / 2f,
                    top = (boxHeightPx - centerBoxSizePx) / 2f,
                    right = (boxWidthPx + centerBoxSizePx) / 2f,
                    bottom = (boxHeightPx + centerBoxSizePx) / 2f
                )

                val targetReticleRect = lockedTargetRect ?: potentialTrackRect ?: defaultCenterRect
                val animatedRect by animateRectAsState(
                    targetValue = targetReticleRect,
                    animationSpec = tween(durationMillis = 280, easing = FastOutSlowInEasing),
                    label = "qr_reticle_rect"
                )
                val lockPulseScale by animateFloatAsState(
                    targetValue = if (isLockedSuccess) 1.08f else 1.0f,
                    animationSpec = tween(durationMillis = 280, easing = FastOutSlowInEasing),
                    label = "qr_reticle_scale"
                )

                // Scrim + PhonePe/Paytm-style Corner Brackets overlay
                Canvas(modifier = Modifier.fillMaxSize()) {
                    val cx = animatedRect.center.x
                    val cy = animatedRect.center.y
                    val halfW = (animatedRect.width / 2f) * lockPulseScale
                    val halfH = (animatedRect.height / 2f) * lockPulseScale
                    val drawRect = Rect(
                        left = cx - halfW,
                        top = cy - halfH,
                        right = cx + halfW,
                        bottom = cy + halfH
                    )

                    if (isLockedSuccess) {
                        drawRect(color = Color.Black.copy(alpha = 0.25f))
                    }

                    val stroke = if (isLockedSuccess) 5.dp.toPx() else 3.5.dp.toPx()
                    val cornerLen = min(30.dp.toPx(), min(drawRect.width, drawRect.height) * 0.28f)
                    val bracketColor = when {
                        isLockedSuccess -> Color(0xFF10B981)
                        potentialTrackRect != null -> Color(0xFFF59E0B)
                        else -> Color.White
                    }

                    // Top-Left
                    drawLine(bracketColor, Offset(drawRect.left, drawRect.top), Offset(drawRect.left + cornerLen, drawRect.top), strokeWidth = stroke, cap = StrokeCap.Round)
                    drawLine(bracketColor, Offset(drawRect.left, drawRect.top), Offset(drawRect.left, drawRect.top + cornerLen), strokeWidth = stroke, cap = StrokeCap.Round)

                    // Top-Right
                    drawLine(bracketColor, Offset(drawRect.right, drawRect.top), Offset(drawRect.right - cornerLen, drawRect.top), strokeWidth = stroke, cap = StrokeCap.Round)
                    drawLine(bracketColor, Offset(drawRect.right, drawRect.top), Offset(drawRect.right, drawRect.top + cornerLen), strokeWidth = stroke, cap = StrokeCap.Round)

                    // Bottom-Left
                    drawLine(bracketColor, Offset(drawRect.left, drawRect.bottom), Offset(drawRect.left + cornerLen, drawRect.bottom), strokeWidth = stroke, cap = StrokeCap.Round)
                    drawLine(bracketColor, Offset(drawRect.left, drawRect.bottom), Offset(drawRect.left, drawRect.bottom - cornerLen), strokeWidth = stroke, cap = StrokeCap.Round)

                    // Bottom-Right
                    drawLine(bracketColor, Offset(drawRect.right, drawRect.bottom), Offset(drawRect.right - cornerLen, drawRect.bottom), strokeWidth = stroke, cap = StrokeCap.Round)
                    drawLine(bracketColor, Offset(drawRect.right, drawRect.bottom), Offset(drawRect.right, drawRect.bottom - cornerLen), strokeWidth = stroke, cap = StrokeCap.Round)
                }

                // Top Overlay Controls: Zoom Pill + Torch Button
                Row(
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .fillMaxWidth()
                        .padding(12.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    val zoomLabel = String.format("%.1fx", currentZoomRatio)
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .background(Color.Black.copy(alpha = 0.62f))
                            .border(1.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(999.dp))
                            .clickable {
                                activeCamera?.cameraControl?.setZoomRatio(minZoomRatio)
                            }
                            .padding(horizontal = 12.dp, vertical = 6.dp)
                    ) {
                        Text(
                            text = if (currentZoomRatio > 1.1f) "Zoom $zoomLabel (tap reset)" else "Zoom $zoomLabel",
                            color = Color.White,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium
                        )
                    }

                    if (hasFlashUnit) {
                        Box(
                            modifier = Modifier
                                .size(38.dp)
                                .clip(CircleShape)
                                .background(
                                    if (torchEnabled) Color(0xFF10B981) else Color.Black.copy(alpha = 0.62f)
                                )
                                .border(1.dp, Color.White.copy(alpha = 0.25f), CircleShape)
                                .clickable {
                                    activeCamera?.cameraControl?.enableTorch(!torchEnabled)
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = if (torchEnabled) Icons.Default.FlashlightOn else Icons.Default.FlashlightOff,
                                contentDescription = "Toggle flashlight",
                                tint = Color.White,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                }

                // Bottom Overlay Status Pill
                if (isLockedSuccess) {
                    Row(
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .padding(16.dp)
                            .clip(RoundedCornerShape(999.dp))
                            .background(Color(0xFF065F46))
                            .border(1.dp, Color(0xFF10B981), RoundedCornerShape(999.dp))
                            .padding(horizontal = 16.dp, vertical = 9.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            imageVector = Icons.Default.CheckCircle,
                            contentDescription = null,
                            tint = Color(0xFF34D399),
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = "Case Found — Opening...",
                            color = Color.White,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                } else if (transientBanner != null) {
                    Row(
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .padding(16.dp)
                            .clip(RoundedCornerShape(999.dp))
                            .background(Color(0xFF7F1D1D).copy(alpha = 0.92f))
                            .border(1.dp, Color(0xFFFCA5A5).copy(alpha = 0.5f), RoundedCornerShape(999.dp))
                            .padding(horizontal = 14.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            imageVector = Icons.Default.Warning,
                            contentDescription = null,
                            tint = Color(0xFFFCA5A5),
                            modifier = Modifier.size(15.dp)
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = transientBanner ?: "",
                            color = Color.White,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium
                        )
                    }
                } else if (potentialTrackRect != null) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .padding(16.dp)
                            .clip(RoundedCornerShape(999.dp))
                            .background(Color.Black.copy(alpha = 0.72f))
                            .border(1.dp, StatusAmber.copy(alpha = 0.6f), RoundedCornerShape(999.dp))
                            .padding(horizontal = 14.dp, vertical = 7.dp)
                    ) {
                        Text(
                            text = "Focusing on distant QR...",
                            color = Color.White,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Medium
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(12.dp))
            Text(
                text = "Point at the ProofRail QR code. Auto-zoom activates for distant codes; pinch to zoom or tap to focus.",
                fontSize = 12.sp,
                color = TextSecondary,
                lineHeight = 16.sp
            )
        } else {
            // Manual Pairing Card
            val scrollState = rememberScrollState()
            InstitutionalCard(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .verticalScroll(scrollState)
            ) {
                Text(
                    text = "Manual Gateway Pairing",
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 16.sp,
                    color = TextPrimary
                )
                Text(
                    text = "Specify gateway address and loan case identifier directly.",
                    fontSize = 12.sp,
                    color = TextSecondary,
                    modifier = Modifier.padding(top = 4.dp, bottom = 16.dp)
                )

                Text(
                    text = "GATEWAY URL",
                    style = CodeLabel.copy(fontSize = 11.sp, color = TextSecondary, fontWeight = FontWeight.SemiBold)
                )
                Spacer(modifier = Modifier.height(4.dp))
                OutlinedTextField(
                    value = manualGatewayUrl,
                    onValueChange = {
                        manualGatewayUrl = it
                        healthTestResult = null
                        healthTestSuccess = null
                    },
                    singleLine = true,
                    textStyle = CodeLabel,
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedBorderColor = TextPrimary,
                        unfocusedBorderColor = BorderHairline
                    ),
                    modifier = Modifier.fillMaxWidth()
                )

                Spacer(modifier = Modifier.height(8.dp))

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    SecondaryOutlineButton(
                        text = if (isTestingHealth) "Testing..." else "Test Connection",
                        onClick = {
                            coroutineScope.launch {
                                isTestingHealth = true
                                healthTestResult = null
                                healthTestSuccess = null
                                val res = GatewayApi.checkHealth(manualGatewayUrl)
                                res.onSuccess { elapsedMs ->
                                    healthTestSuccess = true
                                    healthTestResult = "CONNECTED - ${elapsedMs}ms"
                                }.onFailure { exc ->
                                    healthTestSuccess = false
                                    healthTestResult = "UNREACHABLE (${exc.message ?: "Failed"})"
                                }
                                isTestingHealth = false
                            }
                        },
                        isLoading = isTestingHealth,
                        leadingIcon = Icons.Default.NetworkCheck,
                        modifier = Modifier.width(160.dp)
                    )

                    if (healthTestResult != null) {
                        Spacer(modifier = Modifier.width(8.dp))
                        StatusBadge(
                            text = healthTestResult ?: "",
                            color = if (healthTestSuccess == true) StatusEmerald else StatusCrimson,
                            backgroundColor = if (healthTestSuccess == true) StatusEmeraldBg else StatusCrimsonBg,
                            borderColor = if (healthTestSuccess == true) StatusEmerald.copy(alpha = 0.3f) else StatusCrimson.copy(alpha = 0.3f)
                        )
                    }
                }

                Spacer(modifier = Modifier.height(16.dp))

                Text(
                    text = "CASE ID (UUID)",
                    style = CodeLabel.copy(fontSize = 11.sp, color = TextSecondary, fontWeight = FontWeight.SemiBold)
                )
                Spacer(modifier = Modifier.height(4.dp))
                OutlinedTextField(
                    value = manualCaseId,
                    onValueChange = { manualCaseId = it },
                    placeholder = {
                        Text(
                            "e.g. d3b07384-d113-46fb-a0ef-2fcb0fa8ffb0",
                            style = CodeLabel,
                            color = Color.Gray
                        )
                    },
                    singleLine = true,
                    textStyle = CodeLabel,
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedBorderColor = TextPrimary,
                        unfocusedBorderColor = BorderHairline
                    ),
                    modifier = Modifier.fillMaxWidth()
                )

                if (errorMessage != null) {
                    Spacer(modifier = Modifier.height(12.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            imageVector = Icons.Default.Warning,
                            contentDescription = null,
                            tint = StatusCrimson,
                            modifier = Modifier.size(14.dp)
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        Text(
                            text = errorMessage ?: "",
                            fontSize = 12.sp,
                            color = StatusCrimson
                        )
                    }
                }

                Spacer(modifier = Modifier.height(24.dp))

                PrimaryObsidianButton(
                    text = "Connect to Case Session",
                    onClick = {
                        val normalizedUrl = GatewayApi.normalizeGatewayUrl(manualGatewayUrl)
                        val trimmedCase = manualCaseId.trim()
                        if (normalizedUrl.isBlank() || trimmedCase.isBlank()) {
                            errorMessage = "Please enter both Gateway URL and Case ID."
                            return@PrimaryObsidianButton
                        }
                        errorMessage = null
                        prefs.edit().putString("last_gateway_url", normalizedUrl).apply()

                        onHandshakeSuccess(
                            QrPayloadResult(
                                gatewayUrl = normalizedUrl,
                                caseId = trimmedCase,
                                flashChallenge = listOf("#00FF00", "#0066FF", "#FF00AA"),
                                expiresAt = null
                            )
                        )
                    }
                )
            }
        }
    }
}
