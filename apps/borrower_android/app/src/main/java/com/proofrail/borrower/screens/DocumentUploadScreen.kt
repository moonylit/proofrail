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
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.UploadFile
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.proofrail.borrower.network.BankPdfUploadResult
import com.proofrail.borrower.network.GatewayApi
import com.proofrail.borrower.network.IdCardUploadResult
import com.proofrail.borrower.privacy.DpdpMaskingResult
import com.proofrail.borrower.privacy.OnDeviceDpdpMasker
import com.proofrail.borrower.ui.theme.BackgroundCanvas
import com.proofrail.borrower.ui.theme.BorderHairline
import com.proofrail.borrower.ui.theme.CodeLabel
import com.proofrail.borrower.ui.theme.CodeLabelSmall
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
import java.io.ByteArrayOutputStream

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
    var isUploadingPdf by remember { mutableStateOf(false) }
    var pdfResult by remember { mutableStateOf<BankPdfUploadResult?>(null) }
    var pdfError by remember { mutableStateOf<String?>(null) }

    // ID Card state
    var isMaskingId by remember { mutableStateOf(false) }
    var isUploadingId by remember { mutableStateOf(false) }
    var maskingResult by remember { mutableStateOf<DpdpMaskingResult?>(null) }
    var idResult by remember { mutableStateOf<IdCardUploadResult?>(null) }
    var idError by remember { mutableStateOf<String?>(null) }

    // PDF File Picker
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

    // ID Image Picker
    val idPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.GetContent()
    ) { uri: Uri? ->
        if (uri != null) {
            coroutineScope.launch {
                try {
                    isMaskingId = true
                    idError = null
                    val inputStream = context.contentResolver.openInputStream(uri)
                    val bitmap = BitmapFactory.decodeStream(inputStream)
                    if (bitmap == null) {
                        idError = "Selected image could not be decoded."
                        isMaskingId = false
                        return@launch
                    }

                    // Run 100% On-Device DPDP Masking
                    val masker = OnDeviceDpdpMasker()
                    val maskRes = masker.redactIdentityCard(bitmap)
                    maskingResult = maskRes
                    isMaskingId = false

                    // Upload redacted PNG bytes only
                    isUploadingId = true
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
                } catch (e: Exception) {
                    idError = e.message ?: "Error processing ID"
                } finally {
                    isMaskingId = false
                    isUploadingId = false
                }
            }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(BackgroundCanvas)
            .padding(20.dp)
            .verticalScroll(scrollState)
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
                    text = "Document Verification",
                    fontSize = 12.sp,
                    color = TextSecondary
                )
            }
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(4.dp))
                    .background(Color(0xFFE4E4E7).copy(alpha = 0.5f))
                    .padding(horizontal = 8.dp, vertical = 4.dp)
            ) {
                Text(
                    text = "STEP 2 OF 3",
                    style = CodeLabel.copy(fontSize = 10.sp, fontWeight = FontWeight.SemiBold),
                    color = TextPrimary
                )
            }
        }

        Spacer(modifier = Modifier.height(12.dp))

        // Active Case Token Chip
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(6.dp))
                .background(SurfaceCard)
                .border(1.dp, BorderHairline, RoundedCornerShape(6.dp))
                .padding(12.dp)
        ) {
            Column {
                Text(
                    text = "ACTIVE VERIFICATION SESSION",
                    style = CodeLabelSmall.copy(color = TextSecondary)
                )
                Spacer(modifier = Modifier.height(2.dp))
                Text(
                    text = caseId,
                    style = CodeLabel.copy(fontWeight = FontWeight.SemiBold),
                    color = TextPrimary
                )
            }
        }

        Spacer(modifier = Modifier.height(16.dp))

        // Card 1: Bank Statement PDF
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(8.dp))
                .background(SurfaceCard)
                .border(1.dp, BorderHairline, RoundedCornerShape(8.dp))
                .padding(16.dp)
        ) {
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
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(4.dp))
                            .background(
                                if (pdfResult?.verdict == "BLOCK" || pdfResult?.tamperingDetected == true) StatusCrimsonBg
                                else StatusEmeraldBg
                            )
                            .padding(horizontal = 8.dp, vertical = 2.dp)
                    ) {
                        Text(
                            text = pdfResult?.verdict ?: "ANALYZED",
                            style = CodeLabel.copy(
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Bold,
                                color = if (pdfResult?.verdict == "BLOCK" || pdfResult?.tamperingDetected == true) StatusCrimson
                                else StatusEmerald
                            )
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(6.dp))
            Text(
                text = "Upload authentic bank statement PDF. Python forensic engine audits running balance arithmetic and font glyph structures.",
                fontSize = 12.sp,
                color = TextSecondary,
                lineHeight = 16.sp
            )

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
                        text = if (pdfResult?.mathAuditPassed == true) "PASSED (0 violations)" else "FAILED (Discrepancy)",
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
                Text(text = pdfError ?: "", fontSize = 12.sp, color = StatusCrimson)
            }

            Spacer(modifier = Modifier.height(14.dp))

            Row(modifier = Modifier.fillMaxWidth()) {
                Button(
                    onClick = { pdfPickerLauncher.launch(arrayOf("application/pdf")) },
                    enabled = !isUploadingPdf,
                    colors = ButtonDefaults.buttonColors(
                        containerColor = PrimaryButton,
                        contentColor = PrimaryButtonText
                    ),
                    shape = RoundedCornerShape(6.dp),
                    modifier = Modifier
                        .weight(1f)
                        .height(42.dp)
                ) {
                    if (isUploadingPdf) {
                        CircularProgressIndicator(
                            color = Color.White,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                        Text("Forensic Auditing...", fontSize = 13.sp)
                    } else {
                        Icon(
                            imageVector = Icons.Default.UploadFile,
                            contentDescription = "Upload",
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        Text(if (pdfResult != null) "Re-upload PDF" else "Select PDF", fontSize = 13.sp)
                    }
                }

                Spacer(modifier = Modifier.width(8.dp))

                // Demo fast generator button
                OutlinedButton(
                    onClick = {
                        coroutineScope.launch {
                            isUploadingPdf = true
                            pdfError = null
                            val mockPdfBytes = generateMinimalPdfBytes()
                            val res = GatewayApi.uploadBankPdf(gatewayUrl, caseId, mockPdfBytes, "demo_statement.pdf")
                            res.onSuccess { pdfResult = it }
                                .onFailure { pdfError = it.message ?: "Upload failed" }
                            isUploadingPdf = false
                        }
                    },
                    enabled = !isUploadingPdf,
                    shape = RoundedCornerShape(6.dp),
                    modifier = Modifier.height(42.dp)
                ) {
                    Text("Sample PDF", fontSize = 12.sp, color = TextPrimary)
                }
            }
        }

        Spacer(modifier = Modifier.height(16.dp))

        // Card 2: Identity Document (DPDP On-Device Masked)
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(8.dp))
                .background(SurfaceCard)
                .border(1.dp, BorderHairline, RoundedCornerShape(8.dp))
                .padding(16.dp)
        ) {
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
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(4.dp))
                            .background(StatusEmeraldBg)
                            .padding(horizontal = 8.dp, vertical = 2.dp)
                    ) {
                        Text(
                            text = "DPDP COMPLIANT",
                            style = CodeLabel.copy(
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Bold,
                                color = StatusEmerald
                            )
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(6.dp))
            Text(
                text = "Scans photo locally on device with ML Kit. Permanent solid black mask is drawn over raw PII before transmission.",
                fontSize = 12.sp,
                color = TextSecondary,
                lineHeight = 16.sp
            )

            // Redacted Preview Box
            if (maskingResult != null) {
                Spacer(modifier = Modifier.height(12.dp))
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(6.dp))
                        .border(1.dp, BorderHairline, RoundedCornerShape(6.dp))
                        .background(Color.White)
                        .padding(8.dp)
                ) {
                    Column {
                        // Crucial Compliance Badge
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(4.dp))
                                .background(StatusEmeraldBg)
                                .border(1.dp, StatusEmerald.copy(alpha = 0.3f), RoundedCornerShape(4.dp))
                                .padding(vertical = 4.dp, horizontal = 8.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Icon(
                                    imageVector = Icons.Default.CheckCircle,
                                    contentDescription = "Compliant",
                                    tint = StatusEmerald,
                                    modifier = Modifier.size(14.dp)
                                )
                                Spacer(modifier = Modifier.width(6.dp))
                                Text(
                                    text = "MASKED ON-DEVICE — RAW PII NEVER UPLOADED",
                                    style = CodeLabel.copy(
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = StatusEmerald
                                    )
                                )
                            }
                        }

                        Spacer(modifier = Modifier.height(8.dp))

                        maskingResult?.redactedBitmap?.let { bmp ->
                            Image(
                                bitmap = bmp.asImageBitmap(),
                                contentDescription = "Redacted ID Preview",
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(140.dp)
                                    .clip(RoundedCornerShape(4.dp))
                            )
                        }

                        Spacer(modifier = Modifier.height(8.dp))

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text(text = "Redacted Regions:", style = CodeLabelSmall)
                            Text(
                                text = "${maskingResult?.redactionCount} fields redacted",
                                style = CodeLabelSmall.copy(fontWeight = FontWeight.Bold, color = TextPrimary)
                            )
                        }

                        if (idResult?.sha256?.isNotBlank() == true) {
                            Spacer(modifier = Modifier.height(4.dp))
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Text(text = "Redacted SHA-256:", style = CodeLabelSmall)
                                Text(
                                    text = idResult?.sha256?.take(16) + "...",
                                    style = CodeLabelSmall.copy(color = TextSecondary)
                                )
                            }
                        }
                    }
                }
            }

            if (idError != null) {
                Spacer(modifier = Modifier.height(8.dp))
                Text(text = idError ?: "", fontSize = 12.sp, color = StatusCrimson)
            }

            Spacer(modifier = Modifier.height(14.dp))

            Row(modifier = Modifier.fillMaxWidth()) {
                Button(
                    onClick = { idPickerLauncher.launch("image/*") },
                    enabled = !isMaskingId && !isUploadingId,
                    colors = ButtonDefaults.buttonColors(
                        containerColor = PrimaryButton,
                        contentColor = PrimaryButtonText
                    ),
                    shape = RoundedCornerShape(6.dp),
                    modifier = Modifier
                        .weight(1f)
                        .height(42.dp)
                ) {
                    if (isMaskingId) {
                        CircularProgressIndicator(
                            color = Color.White,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                        Text("Masking On-Device...", fontSize = 13.sp)
                    } else if (isUploadingId) {
                        CircularProgressIndicator(
                            color = Color.White,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                        Text("Uploading Redacted...", fontSize = 13.sp)
                    } else {
                        Icon(
                            imageVector = Icons.Default.Lock,
                            contentDescription = "Select ID",
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        Text(if (idResult != null) "Re-scan ID" else "Select ID Card", fontSize = 13.sp)
                    }
                }

                Spacer(modifier = Modifier.width(8.dp))

                // Demo sample ID card generator button
                OutlinedButton(
                    onClick = {
                        coroutineScope.launch {
                            try {
                                isMaskingId = true
                                idError = null
                                val sampleBitmap = generateSampleIdCardBitmap()
                                val masker = OnDeviceDpdpMasker()
                                val maskRes = masker.redactIdentityCard(sampleBitmap)
                                maskingResult = maskRes
                                isMaskingId = false

                                isUploadingId = true
                                val uploadRes = GatewayApi.uploadMaskedId(
                                    gatewayUrl,
                                    caseId,
                                    maskRes.redactedPngBytes,
                                    maskRes.detectedPatterns
                                )
                                uploadRes.onSuccess { idResult = it }
                                    .onFailure { idError = it.message ?: "ID upload failed" }
                            } catch (e: Exception) {
                                idError = e.message ?: "Failed to generate sample ID"
                            } finally {
                                isMaskingId = false
                                isUploadingId = false
                            }
                        }
                    },
                    enabled = !isMaskingId && !isUploadingId,
                    shape = RoundedCornerShape(6.dp),
                    modifier = Modifier.height(42.dp)
                ) {
                    Text("Sample ID", fontSize = 12.sp, color = TextPrimary)
                }
            }
        }

        Spacer(modifier = Modifier.height(24.dp))

        // Step 3 Action: Proceed to Flash Liveness
        Button(
            onClick = onProceedToLiveness,
            modifier = Modifier
                .fillMaxWidth()
                .height(48.dp),
            colors = ButtonDefaults.buttonColors(
                containerColor = PrimaryButton,
                contentColor = PrimaryButtonText
            ),
            shape = RoundedCornerShape(6.dp)
        ) {
            Text(
                text = "Continue to Color-Flash Liveness",
                fontWeight = FontWeight.Medium,
                fontSize = 14.sp
            )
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
