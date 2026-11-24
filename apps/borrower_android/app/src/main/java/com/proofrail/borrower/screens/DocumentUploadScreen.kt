package com.proofrail.borrower.screens

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color as AndroidColor
import android.graphics.Paint
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CameraAlt
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.Image
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Shield
import androidx.compose.material.icons.filled.Upload
import androidx.compose.material.icons.filled.UploadFile
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.proofrail.borrower.network.BankPdfUploadResult
import com.proofrail.borrower.network.GatewayApi
import com.proofrail.borrower.network.IdCardUploadResult
import com.proofrail.borrower.privacy.DpdpMaskingResult
import com.proofrail.borrower.privacy.OnDeviceDpdpMasker
import com.proofrail.borrower.ui.components.InstitutionalCard
import com.proofrail.borrower.ui.components.PrimaryObsidianButton
import com.proofrail.borrower.ui.components.SecondaryOutlineButton
import com.proofrail.borrower.ui.components.StatusBadge
import com.proofrail.borrower.ui.components.VerificationStepper
import com.proofrail.borrower.ui.theme.BackgroundCanvas
import com.proofrail.borrower.ui.theme.BorderHairline
import com.proofrail.borrower.ui.theme.CodeLabel
import com.proofrail.borrower.ui.theme.CodeLabelSmall
import com.proofrail.borrower.ui.theme.StatusCrimson
import com.proofrail.borrower.ui.theme.StatusCrimsonBg
import com.proofrail.borrower.ui.theme.StatusEmerald
import com.proofrail.borrower.ui.theme.StatusEmeraldBg
import com.proofrail.borrower.ui.theme.SurfaceCard
import com.proofrail.borrower.ui.theme.TextPrimary
import com.proofrail.borrower.ui.theme.TextSecondary
import kotlinx.coroutines.launch

@Composable
fun DocumentUploadScreen(
    gatewayUrl: String,
    caseId: String,
    onProceedToLiveness: () -> Unit
) {
    val context = LocalContext.current
    val coroutineScope = rememberCoroutineScope()
    val scrollState = rememberScrollState()

    // Bank PDF state
    var pdfFileName by remember { mutableStateOf<String?>(null) }
    var pdfSizeBytes by remember { mutableLongStateOf(0L) }
    var isUploadingPdf by remember { mutableStateOf(false) }
    var pdfResult by remember { mutableStateOf<BankPdfUploadResult?>(null) }
    var pdfError by remember { mutableStateOf<String?>(null) }

    // ID Card state
    var isMaskingId by remember { mutableStateOf(false) }
    var isUploadingId by remember { mutableStateOf(false) }
    var pendingMaskingResult by remember { mutableStateOf<DpdpMaskingResult?>(null) }
    var idResult by remember { mutableStateOf<IdCardUploadResult?>(null) }
    var idError by remember { mutableStateOf<String?>(null) }

    // 1. PDF File Picker Launcher
    val pdfPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument()
    ) { uri: Uri? ->
        if (uri != null) {
            coroutineScope.launch {
                try {
                    isUploadingPdf = true
                    pdfError = null
                    val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
                    if (bytes == null || bytes.isEmpty()) {
                        pdfError = "Selected file could not be read."
                        isUploadingPdf = false
                        return@launch
                    }
                    val fileName = "bank_statement.pdf"
                    pdfFileName = fileName
                    pdfSizeBytes = bytes.size.toLong()

                    val result = GatewayApi.uploadBankPdf(gatewayUrl, caseId, bytes, fileName)
                    result.onSuccess {
                        pdfResult = it
                    }.onFailure {
                        pdfError = it.message ?: "Upload failed"
                    }
                } catch (e: Exception) {
                    pdfError = e.message ?: "Error processing PDF"
                } finally {
                    isUploadingPdf = false
                }
            }
        }
    }

    // Helper to process selected raw ID bitmap
    fun processRawIdBitmap(bitmap: Bitmap) {
        coroutineScope.launch {
            try {
                isMaskingId = true
                idError = null
                val masker = OnDeviceDpdpMasker()
                val maskRes = masker.redactIdentityCard(bitmap)
                pendingMaskingResult = maskRes
            } catch (e: Exception) {
                idError = e.message ?: "On-device masking failed"
            } finally {
                isMaskingId = false
            }
        }
    }

    // 2. ID Photo via Camera Launcher
    val idCameraLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.TakePicturePreview()
    ) { bitmap: Bitmap? ->
        if (bitmap != null) {
            processRawIdBitmap(bitmap)
        }
    }

    // 3. ID Photo via Gallery Launcher
    val idGalleryLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.GetContent()
    ) { uri: Uri? ->
        if (uri != null) {
            coroutineScope.launch {
                try {
                    val stream = context.contentResolver.openInputStream(uri)
                    val bitmap = BitmapFactory.decodeStream(stream)
                    if (bitmap != null) {
                        processRawIdBitmap(bitmap)
                    } else {
                        idError = "Could not decode chosen image."
                    }
                } catch (e: Exception) {
                    idError = e.message ?: "Failed to open image"
                }
            }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(BackgroundCanvas)
    ) {
        // Scrollable content area
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(scrollState)
                .padding(20.dp)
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
                        text = "Document Ingestion & Redaction",
                        fontSize = 12.sp,
                        color = TextSecondary
                    )
                }
                StatusBadge(
                    text = "STEP 2 OF 3",
                    color = TextPrimary,
                    backgroundColor = Color(0xFFF4F4F5),
                    borderColor = BorderHairline
                )
            }

            Spacer(modifier = Modifier.height(14.dp))

            // Stepper
            VerificationStepper(currentStep = 2)

            Spacer(modifier = Modifier.height(16.dp))

            // Active Case Token Chip
            InstitutionalCard {
                Text(
                    text = "ACTIVE CASE IDENTIFIER",
                    style = CodeLabelSmall.copy(color = TextSecondary, fontWeight = FontWeight.SemiBold)
                )
                Spacer(modifier = Modifier.height(2.dp))
                Text(
                    text = caseId,
                    style = CodeLabel.copy(fontWeight = FontWeight.SemiBold),
                    color = TextPrimary
                )
            }

            Spacer(modifier = Modifier.height(16.dp))

            // Card 1: Bank Statement PDF
            InstitutionalCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            imageVector = Icons.Default.Description,
                            contentDescription = "Bank PDF",
                            tint = TextPrimary,
                            modifier = Modifier.size(18.dp)
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = "Bank Statement PDF",
                            fontSize = 15.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = TextPrimary
                        )
                    }

                    if (pdfResult != null) {
                        val isBlocked = pdfResult?.verdict == "BLOCK" || pdfResult?.tamperingDetected == true
                        StatusBadge(
                            text = pdfResult?.verdict ?: "ANALYZED",
                            color = if (isBlocked) StatusCrimson else StatusEmerald,
                            backgroundColor = if (isBlocked) StatusCrimsonBg else StatusEmeraldBg,
                            borderColor = if (isBlocked) StatusCrimson.copy(alpha = 0.3f) else StatusEmerald.copy(alpha = 0.3f)
                        )
                    } else if (isUploadingPdf) {
                        StatusBadge(
                            text = "AUDITING",
                            color = Color(0xFFD97706),
                            backgroundColor = Color(0xFFFFFBEB)
                        )
                    } else {
                        StatusBadge(text = "PENDING")
                    }
                }

                Spacer(modifier = Modifier.height(6.dp))
                Text(
                    text = "Upload authentic PDF statement. Forensic engine audits running arithmetic, font outlier glyphs, and revision structures.",
                    fontSize = 12.sp,
                    color = TextSecondary,
                    lineHeight = 16.sp
                )

                if (pdfFileName != null) {
                    Spacer(modifier = Modifier.height(10.dp))
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(6.dp))
                            .background(Color(0xFFF4F4F5))
                            .border(1.dp, BorderHairline, RoundedCornerShape(6.dp))
                            .padding(horizontal = 10.dp, vertical = 6.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = pdfFileName ?: "statement.pdf",
                            style = CodeLabelSmall.copy(color = TextPrimary, fontWeight = FontWeight.Medium)
                        )
                        Text(
                            text = "${(pdfSizeBytes / 1024).coerceAtLeast(1)} KB",
                            style = CodeLabelSmall.copy(color = TextSecondary)
                        )
                    }
                }

                if (pdfResult != null) {
                    Spacer(modifier = Modifier.height(12.dp))
                    HorizontalDivider(color = BorderHairline, thickness = 1.dp)
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(text = "Math Balance Audit:", style = CodeLabelSmall)
                        Text(
                            text = if (pdfResult?.mathAuditPassed == true) "PASSED (0 errors)" else "FAILED (Discrepancy)",
                            style = CodeLabelSmall.copy(
                                fontWeight = FontWeight.Bold,
                                color = if (pdfResult?.mathAuditPassed == true) StatusEmerald else StatusCrimson
                            )
                        )
                    }
                    Spacer(modifier = Modifier.height(4.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(text = "Tampering Anomaly:", style = CodeLabelSmall)
                        Text(
                            text = if (pdfResult?.tamperingDetected == true) "FLAGGED" else "NONE DETECTED",
                            style = CodeLabelSmall.copy(
                                fontWeight = FontWeight.Bold,
                                color = if (pdfResult?.tamperingDetected == true) StatusCrimson else StatusEmerald
                            )
                        )
                    }
                }

                if (pdfError != null) {
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            imageVector = Icons.Default.Warning,
                            contentDescription = null,
                            tint = StatusCrimson,
                            modifier = Modifier.size(14.dp)
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        Text(text = pdfError ?: "", fontSize = 12.sp, color = StatusCrimson)
                    }
                }

                Spacer(modifier = Modifier.height(14.dp))

                Row(modifier = Modifier.fillMaxWidth()) {
                    Box(modifier = Modifier.weight(1f)) {
                        PrimaryObsidianButton(
                            text = if (pdfResult != null) "Replace PDF" else "Select PDF",
                            onClick = { pdfPickerLauncher.launch(arrayOf("application/pdf")) },
                            isLoading = isUploadingPdf,
                            leadingIcon = Icons.Default.UploadFile
                        )
                    }

                    Spacer(modifier = Modifier.width(8.dp))

                    SecondaryOutlineButton(
                        text = "Sample PDF",
                        onClick = {
                            coroutineScope.launch {
                                isUploadingPdf = true
                                pdfError = null
                                val mockPdfBytes = generateMinimalPdfBytes()
                                pdfFileName = "demo_statement.pdf"
                                pdfSizeBytes = mockPdfBytes.size.toLong()

                                val res = GatewayApi.uploadBankPdf(gatewayUrl, caseId, mockPdfBytes, "demo_statement.pdf")
                                res.onSuccess { pdfResult = it }
                                    .onFailure { pdfError = it.message ?: "Upload failed" }
                                isUploadingPdf = false
                            }
                        },
                        isLoading = isUploadingPdf,
                        modifier = Modifier.width(130.dp)
                    )
                }
            }

            Spacer(modifier = Modifier.height(16.dp))

            // Card 2: Identity Document (DPDP On-Device Masked)
            InstitutionalCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            imageVector = Icons.Default.Lock,
                            contentDescription = "DPDP Masked ID",
                            tint = TextPrimary,
                            modifier = Modifier.size(18.dp)
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = "Identity Document",
                            fontSize = 15.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = TextPrimary
                        )
                    }

                    if (idResult != null) {
                        StatusBadge(
                            text = "DPDP COMPLIANT",
                            color = StatusEmerald,
                            backgroundColor = StatusEmeraldBg,
                            borderColor = StatusEmerald.copy(alpha = 0.3f)
                        )
                    } else if (pendingMaskingResult != null) {
                        StatusBadge(
                            text = "AWAITING CONFIRMATION",
                            color = Color(0xFFD97706),
                            backgroundColor = Color(0xFFFFFBEB)
                        )
                    } else if (isMaskingId) {
                        StatusBadge(
                            text = "MASKING LOCAL",
                            color = TextPrimary
                        )
                    } else {
                        StatusBadge(text = "PENDING")
                    }
                }

                Spacer(modifier = Modifier.height(6.dp))
                Text(
                    text = "Scanned 100% on device with ML Kit. Permanent solid black mask is drawn over raw PII before transmission.",
                    fontSize = 12.sp,
                    color = TextSecondary,
                    lineHeight = 16.sp
                )

                // REDACTION REVIEW PANEL (Shown BEFORE upload as strictly required)
                if (pendingMaskingResult != null && idResult == null) {
                    Spacer(modifier = Modifier.height(14.dp))
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .border(1.dp, BorderHairline, RoundedCornerShape(8.dp))
                            .background(Color.White)
                            .padding(10.dp)
                    ) {
                        Column {
                            // Compliance Verification Banner
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(6.dp))
                                    .background(StatusEmeraldBg)
                                    .border(1.dp, StatusEmerald.copy(alpha = 0.3f), RoundedCornerShape(6.dp))
                                    .padding(vertical = 6.dp, horizontal = 10.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Icon(
                                        imageVector = Icons.Default.Shield,
                                        contentDescription = "Compliant",
                                        tint = StatusEmerald,
                                        modifier = Modifier.size(14.dp)
                                    )
                                    Spacer(modifier = Modifier.width(6.dp))
                                    Text(
                                        text = "DPDP MASKED ON-DEVICE — ${pendingMaskingResult?.redactionCount ?: 0} SENSITIVE FIELDS REDACTED • RAW PII NEVER LEAVES DEVICE",
                                        style = CodeLabel.copy(
                                            fontSize = 9.sp,
                                            fontWeight = FontWeight.Bold,
                                            color = StatusEmerald
                                        )
                                    )
                                }
                            }

                            Spacer(modifier = Modifier.height(10.dp))

                            // Masked Image Bitmap Preview
                            pendingMaskingResult?.redactedBitmap?.let { bmp ->
                                Image(
                                    bitmap = bmp.asImageBitmap(),
                                    contentDescription = "Redacted ID Preview",
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(150.dp)
                                        .clip(RoundedCornerShape(6.dp))
                                        .border(1.dp, BorderHairline, RoundedCornerShape(6.dp))
                                )
                            }

                            Spacer(modifier = Modifier.height(10.dp))

                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Text(text = "Protected Regions:", style = CodeLabelSmall)
                                Text(
                                    text = "${pendingMaskingResult?.redactionCount} fields permanently blackened",
                                    style = CodeLabelSmall.copy(fontWeight = FontWeight.Bold, color = TextPrimary)
                                )
                            }

                            Spacer(modifier = Modifier.height(12.dp))

                            // Explicit Confirm & Upload + Retake / Change Buttons
                            Row(modifier = Modifier.fillMaxWidth()) {
                                Box(modifier = Modifier.weight(1f)) {
                                    PrimaryObsidianButton(
                                        text = "Confirm & Upload Redacted ID",
                                        onClick = {
                                            val maskRes = pendingMaskingResult ?: return@PrimaryObsidianButton
                                            coroutineScope.launch {
                                                isUploadingId = true
                                                idError = null
                                                val uploadRes = GatewayApi.uploadMaskedId(
                                                    gatewayUrl,
                                                    caseId,
                                                    maskRes.redactedPngBytes,
                                                    maskRes.detectedPatterns
                                                )
                                                uploadRes.onSuccess {
                                                    idResult = it
                                                }.onFailure {
                                                    idError = it.message ?: "ID upload failed"
                                                }
                                                isUploadingId = false
                                            }
                                        },
                                        isLoading = isUploadingId,
                                        leadingIcon = Icons.Default.Upload
                                    )
                                }

                                Spacer(modifier = Modifier.width(8.dp))

                                SecondaryOutlineButton(
                                    text = "Retake / Change",
                                    onClick = {
                                        pendingMaskingResult = null
                                        idError = null
                                    },
                                    enabled = !isUploadingId,
                                    modifier = Modifier.width(140.dp)
                                )
                            }
                        }
                    }
                }

                // Uploaded ID Summary (when upload is completed)
                if (idResult != null) {
                    Spacer(modifier = Modifier.height(12.dp))
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .background(Color(0xFFF4F4F5))
                            .border(1.dp, BorderHairline, RoundedCornerShape(8.dp))
                            .padding(10.dp)
                    ) {
                        Column {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Icon(
                                        imageVector = Icons.Default.CheckCircle,
                                        contentDescription = null,
                                        tint = StatusEmerald,
                                        modifier = Modifier.size(16.dp)
                                    )
                                    Spacer(modifier = Modifier.width(6.dp))
                                    Text(
                                        text = "Redacted ID Transmitted",
                                        style = CodeLabelSmall.copy(fontWeight = FontWeight.Bold, color = TextPrimary)
                                    )
                                }
                                TextButton(
                                    onClick = {
                                        idResult = null
                                        pendingMaskingResult = null
                                    }
                                ) {
                                    Text("Replace", fontSize = 11.sp, color = TextPrimary)
                                }
                            }
                            Spacer(modifier = Modifier.height(4.dp))
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Text(text = "SHA-256 Digest:", style = CodeLabelSmall)
                                Text(
                                    text = idResult?.sha256?.take(16) + "...",
                                    style = CodeLabelSmall.copy(color = TextSecondary, fontFamily = FontFamily.Monospace)
                                )
                            }
                        }
                    }
                }

                if (idError != null) {
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            imageVector = Icons.Default.Warning,
                            contentDescription = null,
                            tint = StatusCrimson,
                            modifier = Modifier.size(14.dp)
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        Text(text = idError ?: "", fontSize = 12.sp, color = StatusCrimson)
                    }
                }

                // If not currently reviewing and not yet uploaded, show photo acquisition options
                if (pendingMaskingResult == null && idResult == null) {
                    Spacer(modifier = Modifier.height(14.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Box(modifier = Modifier.weight(1f)) {
                            SecondaryOutlineButton(
                                text = "Take Photo",
                                onClick = { idCameraLauncher.launch(null) },
                                isLoading = isMaskingId,
                                leadingIcon = Icons.Default.CameraAlt
                            )
                        }

                        Box(modifier = Modifier.weight(1f)) {
                            SecondaryOutlineButton(
                                text = "Gallery",
                                onClick = { idGalleryLauncher.launch("image/*") },
                                isLoading = isMaskingId,
                                leadingIcon = Icons.Default.Image
                            )
                        }

                        SecondaryOutlineButton(
                            text = "Sample ID",
                            onClick = {
                                coroutineScope.launch {
                                    try {
                                        isMaskingId = true
                                        idError = null
                                        val sampleBitmap = generateSampleIdCardBitmap()
                                        val masker = OnDeviceDpdpMasker()
                                        val maskRes = masker.redactIdentityCard(sampleBitmap)
                                        pendingMaskingResult = maskRes
                                    } catch (e: Exception) {
                                        idError = e.message ?: "Failed to generate sample ID"
                                    } finally {
                                        isMaskingId = false
                                    }
                                }
                            },
                            isLoading = isMaskingId,
                            modifier = Modifier.width(110.dp)
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(20.dp))
        }

        // Sticky Bottom Action Bar
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .background(SurfaceCard)
                .border(1.dp, BorderHairline)
                .padding(horizontal = 20.dp, vertical = 14.dp)
        ) {
            Column {
                PrimaryObsidianButton(
                    text = "Continue to Color-Flash Liveness",
                    onClick = onProceedToLiveness,
                    enabled = true
                )
                Spacer(modifier = Modifier.height(6.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.Center
                ) {
                    TextButton(onClick = onProceedToLiveness) {
                        Text(
                            text = "Skip to Liveness (Test Mode)",
                            fontSize = 12.sp,
                            color = TextSecondary
                        )
                    }
                }
            }
        }
    }
}

/**
 * Creates a minimal valid PDF byte sequence for standalone testing.
 */
private fun generateMinimalPdfBytes(): ByteArray {
    val pdfContent = """
        %PDF-1.4
        1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
        2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj
        3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R >> endobj
        4 0 obj << /Length 44 >> stream
        BT /F1 12 Tf 72 712 Td (PROOFRAIL INCOME VERIFICATION) Tj ET
        endstream endobj
        xref
        0 5
        0000000000 65535 f 
        0000000009 00000 n 
        0000000058 00000 n 
        0000000115 00000 n 
        0000000206 00000 n 
        trailer << /Size 5 /Root 1 0 R >>
        startxref
        300
        %%EOF
    """.trimIndent()
    return pdfContent.toByteArray(Charsets.ISO_8859_1)
}

/**
 * Generates a mock ID card Bitmap with demo PII (PR-IND-8841-9023) for on-device testing.
 */
private fun generateSampleIdCardBitmap(): Bitmap {
    val width = 600
    val height = 380
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)

    // Background
    canvas.drawColor(AndroidColor.WHITE)

    val borderPaint = Paint().apply {
        color = AndroidColor.LTGRAY
        style = Paint.Style.STROKE
        strokeWidth = 3f
    }
    canvas.drawRect(8f, 8f, (width - 8).toFloat(), (height - 8).toFloat(), borderPaint)

    val headerPaint = Paint().apply {
        color = AndroidColor.DKGRAY
        textSize = 22f
        isFakeBoldText = true
    }
    canvas.drawText("GOVERNMENT IDENTITY CARD", 30f, 50f, headerPaint)

    val labelPaint = Paint().apply {
        color = AndroidColor.GRAY
        textSize = 16f
    }
    canvas.drawText("NAME:", 30f, 100f, labelPaint)
    canvas.drawText("DOB:", 30f, 140f, labelPaint)
    canvas.drawText("GENDER:", 30f, 180f, labelPaint)
    canvas.drawText("ID NUMBER:", 30f, 240f, labelPaint)

    val valuePaint = Paint().apply {
        color = AndroidColor.BLACK
        textSize = 18f
    }
    canvas.drawText("Aditya Verma", 150f, 100f, valuePaint)
    canvas.drawText("15/08/1992", 150f, 140f, valuePaint)
    canvas.drawText("Male", 150f, 180f, valuePaint)

    // Sensitive ID Number that MUST be redacted
    val sensitivePaint = Paint().apply {
        color = AndroidColor.BLACK
        textSize = 24f
        isFakeBoldText = true
    }
    canvas.drawText("PR-IND-8841-9023", 150f, 245f, sensitivePaint)

    // Photo placeholder box
    val photoPaint = Paint().apply {
        color = AndroidColor.LTGRAY
        style = Paint.Style.FILL
    }
    canvas.drawRect(430f, 80f, 560f, 220f, photoPaint)

    return bitmap
}
