package com.proofrail.borrower.screens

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
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Done
import androidx.compose.material.icons.filled.HourglassTop
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Shield
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.proofrail.borrower.network.CaseStatusSnapshot
import com.proofrail.borrower.network.GatewayApi
import com.proofrail.borrower.ui.components.InstitutionalCard
import com.proofrail.borrower.ui.components.PrimaryObsidianButton
import com.proofrail.borrower.ui.components.SecondaryOutlineButton
import com.proofrail.borrower.ui.components.StatusBadge
import com.proofrail.borrower.ui.theme.BackgroundCanvas
import com.proofrail.borrower.ui.theme.BorderHairline
import com.proofrail.borrower.ui.theme.CodeLabel
import com.proofrail.borrower.ui.theme.CodeLabelSmall
import com.proofrail.borrower.ui.theme.StatusAmber
import com.proofrail.borrower.ui.theme.StatusAmberBg
import com.proofrail.borrower.ui.theme.StatusCrimson
import com.proofrail.borrower.ui.theme.StatusCrimsonBg
import com.proofrail.borrower.ui.theme.StatusEmerald
import com.proofrail.borrower.ui.theme.StatusEmeraldBg
import com.proofrail.borrower.ui.theme.SurfaceCard
import com.proofrail.borrower.ui.theme.TextPrimary
import com.proofrail.borrower.ui.theme.TextSecondary
import kotlinx.coroutines.delay

@Composable
fun CompletionScreen(
    gatewayUrl: String = "http://10.0.2.2:4000",
    caseId: String,
    onStartNewVerification: () -> Unit
) {
    val scrollState = rememberScrollState()

    var caseSnapshot by remember { mutableStateOf<CaseStatusSnapshot?>(null) }
    var isPolling by remember { mutableStateOf(true) }

    // Live sync: poll Rust Gateway every 2.5s for lender review decisions
    LaunchedEffect(gatewayUrl, caseId) {
        if (caseId.isBlank()) return@LaunchedEffect

        while (isPolling) {
            val result = GatewayApi.getCaseStatus(gatewayUrl, caseId)
            result.onSuccess { snapshot ->
                caseSnapshot = snapshot
                if (snapshot.status == "APPROVED" || snapshot.status == "REJECTED" ||
                    snapshot.lenderDecision != null
                ) {
                    isPolling = false
                }
            }
            delay(2500)
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(BackgroundCanvas)
            .padding(20.dp)
            .verticalScroll(scrollState),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        // Top Header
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
                    text = "Verification Dossier & Decision",
                    fontSize = 12.sp,
                    color = TextSecondary
                )
            }
            StatusBadge(
                text = "TRANSMITTED",
                color = StatusEmerald,
                backgroundColor = StatusEmeraldBg,
                borderColor = StatusEmerald.copy(alpha = 0.3f)
            )
        }

        Spacer(modifier = Modifier.height(20.dp))

        // Success Icon / Title
        Box(
            modifier = Modifier
                .size(56.dp)
                .clip(RoundedCornerShape(28.dp))
                .background(StatusEmeraldBg)
                .border(1.dp, StatusEmerald.copy(alpha = 0.3f), RoundedCornerShape(28.dp)),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = Icons.Default.CheckCircle,
                contentDescription = "Success",
                tint = StatusEmerald,
                modifier = Modifier.size(32.dp)
            )
        }

        Spacer(modifier = Modifier.height(14.dp))

        Text(
            text = "Verification Pipeline Submitted",
            fontWeight = FontWeight.SemiBold,
            fontSize = 17.sp,
            color = TextPrimary
        )

        Spacer(modifier = Modifier.height(4.dp))

        Text(
            text = "All forensic attestations and cryptographically signed tokens have been delivered to the institutional lender.",
            fontSize = 12.sp,
            color = TextSecondary,
            lineHeight = 16.sp,
            modifier = Modifier.padding(horizontal = 8.dp),
            textAlign = androidx.compose.ui.text.style.TextAlign.Center
        )

        Spacer(modifier = Modifier.height(20.dp))

        // LIVE LENDER DECISION CARD
        val isApproved = caseSnapshot?.status == "APPROVED" || caseSnapshot?.lenderDecision == "APPROVE"
        val isRejected = caseSnapshot?.status == "REJECTED" || caseSnapshot?.lenderDecision == "REJECT"

        InstitutionalCard {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "LENDER REVIEW STATUS",
                    style = CodeLabelSmall.copy(fontWeight = FontWeight.Bold, color = TextSecondary)
                )

                if (isApproved) {
                    StatusBadge(
                        text = "LOAN APPROVED",
                        color = StatusEmerald,
                        backgroundColor = StatusEmeraldBg,
                        borderColor = StatusEmerald.copy(alpha = 0.4f)
                    )
                } else if (isRejected) {
                    StatusBadge(
                        text = "APPLICATION REJECTED",
                        color = StatusCrimson,
                        backgroundColor = StatusCrimsonBg,
                        borderColor = StatusCrimson.copy(alpha = 0.4f)
                    )
                } else {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        CircularProgressIndicator(
                            color = StatusAmber,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(12.dp)
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        StatusBadge(
                            text = caseSnapshot?.status ?: "POLLING LIVE",
                            color = StatusAmber,
                            backgroundColor = StatusAmberBg
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(12.dp))

            if (isApproved) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(StatusEmeraldBg)
                        .border(1.dp, StatusEmerald.copy(alpha = 0.3f), RoundedCornerShape(8.dp))
                        .padding(12.dp)
                ) {
                    Column {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(
                                imageVector = Icons.Default.CheckCircle,
                                contentDescription = null,
                                tint = StatusEmerald,
                                modifier = Modifier.size(18.dp)
                            )
                            Spacer(modifier = Modifier.width(8.dp))
                            Text(
                                text = "LOAN FACILITY APPROVED",
                                fontWeight = FontWeight.Bold,
                                fontSize = 13.sp,
                                color = StatusEmerald,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                        if (!caseSnapshot?.decisionReason.isNullOrBlank()) {
                            Spacer(modifier = Modifier.height(6.dp))
                            Text(
                                text = caseSnapshot?.decisionReason ?: "",
                                fontSize = 12.sp,
                                color = TextPrimary
                            )
                        }
                    }
                }
            } else if (isRejected) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(StatusCrimsonBg)
                        .border(1.dp, StatusCrimson.copy(alpha = 0.3f), RoundedCornerShape(8.dp))
                        .padding(12.dp)
                ) {
                    Column {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(
                                imageVector = Icons.Default.Close,
                                contentDescription = null,
                                tint = StatusCrimson,
                                modifier = Modifier.size(18.dp)
                            )
                            Spacer(modifier = Modifier.width(8.dp))
                            Text(
                                text = "CREDIT APPLICATION DECLINED",
                                fontWeight = FontWeight.Bold,
                                fontSize = 13.sp,
                                color = StatusCrimson,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                        if (!caseSnapshot?.decisionReason.isNullOrBlank()) {
                            Spacer(modifier = Modifier.height(6.dp))
                            Text(
                                text = caseSnapshot?.decisionReason ?: "",
                                fontSize = 12.sp,
                                color = TextPrimary
                            )
                        }
                    }
                }
            } else {
                Text(
                    text = "Awaiting institutional lender underwriting review. This dashboard syncs live every 2.5 seconds.",
                    fontSize = 12.sp,
                    color = TextSecondary,
                    lineHeight = 16.sp
                )
            }

            Spacer(modifier = Modifier.height(14.dp))
            HorizontalDivider(color = BorderHairline, thickness = 1.dp)
            Spacer(modifier = Modifier.height(10.dp))

            // Forensic Verdict & Score Row
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(text = "Automated Verdict:", style = CodeLabelSmall)
                Text(
                    text = caseSnapshot?.verdict ?: "EVALUATING",
                    style = CodeLabelSmall.copy(
                        fontWeight = FontWeight.Bold,
                        color = when (caseSnapshot?.verdict) {
                            "ALLOW" -> StatusEmerald
                            "FLAG" -> StatusAmber
                            "BLOCK" -> StatusCrimson
                            else -> TextSecondary
                        }
                    )
                )
            }

            if (caseSnapshot?.riskScore != null) {
                Spacer(modifier = Modifier.height(4.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(text = "Composite Risk Score:", style = CodeLabelSmall)
                    Text(
                        text = String.format("%.2f", caseSnapshot?.riskScore),
                        style = CodeLabelSmall.copy(fontWeight = FontWeight.Bold, color = TextPrimary)
                    )
                }
            }

            if (!caseSnapshot?.trustTokenFingerprint.isNullOrBlank()) {
                Spacer(modifier = Modifier.height(4.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(text = "Ed25519 Fingerprint:", style = CodeLabelSmall)
                    Text(
                        text = caseSnapshot?.trustTokenFingerprint ?: "",
                        style = CodeLabelSmall.copy(color = TextSecondary, fontFamily = FontFamily.Monospace)
                    )
                }
            }
        }

        Spacer(modifier = Modifier.height(16.dp))

        // Dossier Checklist Card
        InstitutionalCard {
            Text(
                text = "INGESTED DOSSIER ARTIFACTS",
                style = CodeLabelSmall.copy(fontWeight = FontWeight.Bold, color = TextSecondary)
            )

            Spacer(modifier = Modifier.height(6.dp))

            Text(
                text = caseId,
                style = CodeLabel.copy(fontWeight = FontWeight.SemiBold, fontSize = 12.sp),
                color = TextPrimary
            )

            Spacer(modifier = Modifier.height(12.dp))
            HorizontalDivider(color = BorderHairline, thickness = 1.dp)
            Spacer(modifier = Modifier.height(12.dp))

            // Check 1: Bank Statement PDF
            VerificationCheckRow(
                title = "Income Statement PDF",
                subtitle = "Arithmetic balance check & font glyph forensic audit",
                status = if (caseSnapshot?.pdfAnalyzed == true) "AUDITED" else "RECEIVED"
            )

            Spacer(modifier = Modifier.height(10.dp))

            // Check 2: On-Device DPDP ID Masking
            VerificationCheckRow(
                title = "DPDP Identity Document",
                subtitle = "100% on-device text recognition & irreversible PII masking",
                status = if (caseSnapshot?.idMasked == true) "MASKED & SYNCED" else "RECEIVED"
            )

            Spacer(modifier = Modifier.height(10.dp))

            // Check 3: Active Color-Flash Liveness
            VerificationCheckRow(
                title = "Photometric Flash Liveness",
                subtitle = "Screen reflection frequency response vs dynamic challenge",
                status = if (caseSnapshot?.livenessVerified == true) "ATTESTED" else "RECEIVED"
            )

            Spacer(modifier = Modifier.height(12.dp))
            HorizontalDivider(color = BorderHairline, thickness = 1.dp)
            Spacer(modifier = Modifier.height(10.dp))

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "Gateway Synchronization:",
                    style = CodeLabelSmall.copy(color = TextSecondary)
                )
                Text(
                    text = if (isPolling) "LIVE (ACTIVE)" else "TERMINAL",
                    style = CodeLabelSmall.copy(
                        fontWeight = FontWeight.Bold,
                        color = if (isPolling) StatusEmerald else TextSecondary
                    )
                )
            }
        }

        Spacer(modifier = Modifier.height(20.dp))

        // Start new verification button
        PrimaryObsidianButton(
            text = "Start New Verification Session",
            onClick = onStartNewVerification,
            leadingIcon = Icons.Default.Refresh
        )
    }
}

@Composable
private fun VerificationCheckRow(
    title: String,
    subtitle: String,
    status: String
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                color = TextPrimary
            )
            Text(
                text = subtitle,
                fontSize = 11.sp,
                color = TextSecondary,
                lineHeight = 14.sp
            )
        }

        Spacer(modifier = Modifier.width(8.dp))

        StatusBadge(
            text = status,
            color = StatusEmerald,
            backgroundColor = StatusEmeraldBg,
            borderColor = StatusEmerald.copy(alpha = 0.3f)
        )
    }
}
