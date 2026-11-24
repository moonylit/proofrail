package com.proofrail.borrower.screens

import android.annotation.SuppressLint
import android.content.Context
import android.view.ViewGroup
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CameraAlt
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.NetworkCheck
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.google.mlkit.vision.barcode.BarcodeScanning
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
import com.proofrail.borrower.ui.theme.StatusCrimson
import com.proofrail.borrower.ui.theme.StatusCrimsonBg
import com.proofrail.borrower.ui.theme.StatusEmerald
import com.proofrail.borrower.ui.theme.StatusEmeraldBg
import com.proofrail.borrower.ui.theme.SurfaceCard
import com.proofrail.borrower.ui.theme.TextPrimary
import com.proofrail.borrower.ui.theme.TextSecondary
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.util.concurrent.Executors

data class QrPayloadResult(
    val gatewayUrl: String,
    val caseId: String,
    val flashChallenge: List<String>,
    val expiresAt: String?
)

object QrPayloadParser {
    /**
     * Parses the payload from QR codes or deep links.
     * Supports:
     * 1. Web URL: http(s)://<host>:<port>/#/verify/<caseId> or /verify/<caseId>
     * 2. Deep Link: proofrail://verify?gateway=<url>&case_id=<id> or proofrail://verify/<caseId>?gateway=<url>
     * 3. Legacy JSON: { "gateway_url": "...", "case_id": "...", "flash_challenge": [...] }
     */
    fun parse(rawInput: String): QrPayloadResult? {
        val trimmed = rawInput.trim()
        if (trimmed.isEmpty()) return null

        // 1. Try JSON payload
        if (trimmed.startsWith("{")) {
            try {
                val obj = JSONObject(trimmed)
                val gatewayUrl = obj.getString("gateway_url").trimEnd('/')
                val caseId = obj.getString("case_id").trim()

                val challengeList = mutableListOf<String>()
                val challengeArray = obj.optJSONArray("flash_challenge")
                if (challengeArray != null) {
                    for (i in 0 until challengeArray.length()) {
                        challengeList.add(challengeArray.getString(i))
                    }
                }
                if (challengeList.isEmpty()) {
                    challengeList.addAll(listOf("#00FF00", "#0066FF", "#FF00AA"))
                }

                val expiresAt = obj.optString("expires_at", null)

                return QrPayloadResult(
                    gatewayUrl = gatewayUrl,
                    caseId = caseId,
                    flashChallenge = challengeList,
                    expiresAt = expiresAt
                )
            } catch (_: Exception) {
                // Not valid JSON
            }
        }

        // 2. Try proofrail:// deep link
        // e.g. proofrail://verify?gateway=http://192.168.1.5:4000&case_id=abc-123
        // or proofrail://verify/abc-123?gateway=http://192.168.1.5:4000
        if (trimmed.startsWith("proofrail://verify", ignoreCase = true)) {
            try {
                val uri = java.net.URI(trimmed)
                val queryMap = parseQueryString(uri.rawQuery)
                var caseId = queryMap["case_id"] ?: queryMap["id"] ?: queryMap["caseId"]
                if (caseId.isNullOrBlank()) {
                    val path = uri.path ?: ""
                    val cleanPath = path.trim().trim('/')
                    if (cleanPath.isNotEmpty()) {
                        caseId = cleanPath
                    }
                }
                val gw = queryMap["gateway"] ?: queryMap["gateway_url"] ?: queryMap["gw"] ?: "http://10.0.2.2:4000"
                if (!caseId.isNullOrBlank()) {
                    return QrPayloadResult(
                        gatewayUrl = gw.trimEnd('/'),
                        caseId = caseId.trim(),
                        flashChallenge = listOf("#00FF00", "#0066FF", "#FF00AA"),
                        expiresAt = null
                    )
                }
            } catch (_: Exception) {
                // Fall through
            }
        }

        // 3. Try HTTP / HTTPS URL
        // e.g. http://192.168.1.5:4000/#/verify/abc-123 or http://192.168.1.5:4000/verify/abc-123
        if (trimmed.startsWith("http://", ignoreCase = true) || trimmed.startsWith("https://", ignoreCase = true)) {
            try {
                val uri = java.net.URI(trimmed)
                val scheme = uri.scheme ?: "http"
                val host = uri.host ?: "10.0.2.2"
                val port = uri.port
                val gatewayUrl = if (port != -1) "$scheme://$host:$port" else "$scheme://$host"

                var caseId: String? = null
                val fragment = uri.fragment // e.g. /verify/abc-123
                if (!fragment.isNullOrBlank()) {
                    val cleanFrag = fragment.trim().removePrefix("/")
                    if (cleanFrag.startsWith("verify/")) {
                        caseId = cleanFrag.removePrefix("verify/").split('?').first().trimEnd('/')
                    }
                }

                if (caseId.isNullOrBlank()) {
                    val path = uri.path ?: ""
                    if (path.contains("/verify/")) {
                        caseId = path.substringAfter("/verify/").split('?').first().trimEnd('/')
                    } else {
                        val queryMap = parseQueryString(uri.rawQuery)
                        caseId = queryMap["case_id"] ?: queryMap["id"]
                    }
                }

                if (!caseId.isNullOrBlank()) {
                    return QrPayloadResult(
                        gatewayUrl = gatewayUrl,
                        caseId = caseId.trim(),
                        flashChallenge = listOf("#00FF00", "#0066FF", "#FF00AA"),
                        expiresAt = null
                    )
                }
            } catch (_: Exception) {
                // Fall through
            }
        }

        return null
    }

    private fun parseQueryString(query: String?): Map<String, String> {
        if (query.isNullOrBlank()) return emptyMap()
        val result = mutableMapOf<String, String>()
        for (pair in query.split('&')) {
            val idx = pair.indexOf('=')
            if (idx > 0) {
                val key = pair.substring(0, idx).trim()
                val value = pair.substring(idx + 1).trim()
                result[key] = value
            }
        }
        return result
    }
}

@SuppressLint("UnsafeOptInUsageError")
@Composable
fun QrScanScreen(
    onHandshakeSuccess: (QrPayloadResult) -> Unit
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val coroutineScope = rememberCoroutineScope()

    val prefs = remember { context.getSharedPreferences("proofrail_prefs", Context.MODE_PRIVATE) }
    val initialGatewayUrl = remember {
        prefs.getString("last_gateway_url", "http://10.0.2.2:4000") ?: "http://10.0.2.2:4000"
    }

    var isManualEntry by remember { mutableStateOf(false) }
    var manualGatewayUrl by remember { mutableStateOf(initialGatewayUrl) }
    var manualCaseId by remember { mutableStateOf("") }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var isProcessingQr by remember { mutableStateOf(false) }

    // Health check test state
    var isTestingHealth by remember { mutableStateOf(false) }
    var healthTestResult by remember { mutableStateOf<String?>(null) }
    var healthTestSuccess by remember { mutableStateOf<Boolean?>(null) }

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

        // Progress Stepper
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
                    .clickable { isManualEntry = false }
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
            // Live CameraX QR Scanner Box with Dimmed Scrim and White Corner Brackets
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .clip(RoundedCornerShape(12.dp))
                    .border(1.dp, BorderHairline, RoundedCornerShape(12.dp))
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

                            val barcodeScanner = BarcodeScanning.getClient()
                            val analysisExecutor = Executors.newSingleThreadExecutor()

                            val imageAnalysis = ImageAnalysis.Builder()
                                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                                .build()
                                .also { analysis ->
                                    analysis.setAnalyzer(analysisExecutor) { imageProxy ->
                                        val mediaImage = imageProxy.image
                                        if (mediaImage != null && !isProcessingQr) {
                                            val image = InputImage.fromMediaImage(
                                                mediaImage,
                                                imageProxy.imageInfo.rotationDegrees
                                            )
                                            barcodeScanner.process(image)
                                                .addOnSuccessListener { barcodes ->
                                                    for (barcode in barcodes) {
                                                        val raw = barcode.rawValue
                                                        if (!raw.isNullOrBlank()) {
                                                            val parsed = QrPayloadParser.parse(raw)
                                                            if (parsed != null && !isProcessingQr) {
                                                                isProcessingQr = true
                                                                prefs.edit()
                                                                    .putString("last_gateway_url", parsed.gatewayUrl)
                                                                    .apply()
                                                                coroutineScope.launch {
                                                                    onHandshakeSuccess(parsed)
                                                                }
                                                                break
                                                            }
                                                        }
                                                    }
                                                }
                                                .addOnCompleteListener {
                                                    imageProxy.close()
                                                }
                                        } else {
                                            imageProxy.close()
                                        }
                                    }
                                }

                            try {
                                cameraProvider.unbindAll()
                                cameraProvider.bindToLifecycle(
                                    lifecycleOwner,
                                    CameraSelector.DEFAULT_BACK_CAMERA,
                                    preview,
                                    imageAnalysis
                                )
                            } catch (exc: Exception) {
                                errorMessage = "Camera error: ${exc.message}"
                            }
                        }, ContextCompat.getMainExecutor(ctx))

                        previewView
                    },
                    modifier = Modifier.fillMaxSize()
                )

                // 260dp Center Target Frame with Crisp 4dp White Corner Brackets
                Box(
                    modifier = Modifier.size(260.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Canvas(modifier = Modifier.fillMaxSize()) {
                        val stroke = 4.dp.toPx()
                        val cornerLen = 28.dp.toPx()
                        val color = Color.White

                        // Top-Left corner
                        drawLine(color, Offset(0f, 0f), Offset(cornerLen, 0f), strokeWidth = stroke)
                        drawLine(color, Offset(0f, 0f), Offset(0f, cornerLen), strokeWidth = stroke)

                        // Top-Right corner
                        drawLine(color, Offset(size.width, 0f), Offset(size.width - cornerLen, 0f), strokeWidth = stroke)
                        drawLine(color, Offset(size.width, 0f), Offset(size.width, cornerLen), strokeWidth = stroke)

                        // Bottom-Left corner
                        drawLine(color, Offset(0f, size.height), Offset(cornerLen, size.height), strokeWidth = stroke)
                        drawLine(color, Offset(0f, size.height), Offset(0f, size.height - cornerLen), strokeWidth = stroke)

                        // Bottom-Right corner
                        drawLine(color, Offset(size.width, size.height), Offset(size.width - cornerLen, size.height), strokeWidth = stroke)
                        drawLine(color, Offset(size.width, size.height), Offset(size.width, size.height - cornerLen), strokeWidth = stroke)
                    }
                }

                if (isProcessingQr) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(Color.Black.copy(alpha = 0.65f)),
                        contentAlignment = Alignment.Center
                    ) {
                        CircularProgressIndicator(color = StatusEmerald, strokeWidth = 2.dp)
                    }
                }
            }

            Spacer(modifier = Modifier.height(12.dp))
            Text(
                text = "Align camera with the handshake QR code displayed on the Lender Dashboard.",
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

                // Test Connection Row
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
                                    healthTestResult = "CONNECTED • ${elapsedMs}ms"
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

                        // Persist last valid URL in SharedPreferences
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
