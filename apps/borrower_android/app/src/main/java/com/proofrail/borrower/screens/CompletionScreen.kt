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
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.proofrail.borrower.ui.theme.BackgroundCanvas
import com.proofrail.borrower.ui.theme.BorderHairline
import com.proofrail.borrower.ui.theme.CodeLabel
import com.proofrail.borrower.ui.theme.CodeLabelSmall
import com.proofrail.borrower.ui.theme.PrimaryButton
import com.proofrail.borrower.ui.theme.PrimaryButtonText
import com.proofrail.borrower.ui.theme.StatusEmerald
import com.proofrail.borrower.ui.theme.StatusEmeraldBg
import com.proofrail.borrower.ui.theme.SurfaceCard
import com.proofrail.borrower.ui.theme.TextPrimary
import com.proofrail.borrower.ui.theme.TextSecondary

@Composable
fun CompletionScreen(
    caseId: String,
    onStartNewVerification: () -> Unit
) {
    val scrollState = rememberScrollState()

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
                    text = "Verification Complete",
                    fontSize = 12.sp,
                    color = TextSecondary
                )
            }
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(4.dp))
                    .background(StatusEmeraldBg)
                    .padding(horizontal = 8.dp, vertical = 4.dp)
            ) {
                Text(
                    text = "SUBMITTED",
                    style = CodeLabel.copy(fontSize = 10.sp, fontWeight = FontWeight.Bold, color = StatusEmerald)
                )
            }
        }

        Spacer(modifier = Modifier.height(24.dp))

        // Success Icon & Title
        Box(
            modifier = Modifier
                .size(64.dp)
                .clip(RoundedCornerShape(32.dp))
                .background(StatusEmeraldBg)
                .border(1.dp, StatusEmerald.copy(alpha = 0.3f), RoundedCornerShape(32.dp)),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = Icons.Default.CheckCircle,
                contentDescription = "Success",
                tint = StatusEmerald,
                modifier = Modifier.size(36.dp)
            )
        }

        Spacer(modifier = Modifier.height(16.dp))

        Text(
            text = "Verification Pipeline Complete",
            fontWeight = FontWeight.SemiBold,
            fontSize = 18.sp,
            color = TextPrimary
        )

        Spacer(modifier = Modifier.height(4.dp))

        Text(
            text = "All forensic attestations and cryptographically signed tokens have been transmitted to the lender.",
            fontSize = 13.sp,
            color = TextSecondary,
            lineHeight = 18.sp,
            modifier = Modifier.padding(horizontal = 16.dp),
            textAlign = androidx.compose.ui.text.style.TextAlign.Center
        )

        Spacer(modifier = Modifier.height(24.dp))

        // Dossier Card
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(8.dp))
                .background(SurfaceCard)
                .border(1.dp, BorderHairline, RoundedCornerShape(8.dp))
                .padding(16.dp)
        ) {
            Text(
                text = "CASE SUMMARY DOSSIER",
                style = CodeLabelSmall.copy(fontWeight = FontWeight.Bold, color = TextSecondary)
            )

            Spacer(modifier = Modifier.height(8.dp))

            Text(
                text = caseId,
                style = CodeLabel.copy(fontWeight = FontWeight.SemiBold, fontSize = 13.sp),
                color = TextPrimary
            )

            Spacer(modifier = Modifier.height(16.dp))
            HorizontalDivider(color = BorderHairline, thickness = 1.dp)
            Spacer(modifier = Modifier.height(16.dp))

            // Check 1: Bank Statement PDF
            VerificationCheckRow(
                title = "Income Bank Statement PDF",
                subtitle = "Arithmetic balance audit & font glyph forensic scan",
                status = "COMPLETED"
            )

            Spacer(modifier = Modifier.height(12.dp))

            // Check 2: On-Device DPDP ID Masking
            VerificationCheckRow(
                title = "On-Device DPDP ID Redaction",
                subtitle = "100% local text recognition & PII redaction",
                status = "DPDP MASKED"
            )

            Spacer(modifier = Modifier.height(12.dp))

            // Check 3: Active Color-Flash Liveness
            VerificationCheckRow(
                title = "Active Color-Flash Liveness",
                subtitle = "Photometric reflection verification vs challenge sequence",
                status = "VERIFIED"
            )

            Spacer(modifier = Modifier.height(16.dp))
            HorizontalDivider(color = BorderHairline, thickness = 1.dp)
            Spacer(modifier = Modifier.height(12.dp))

            // Real-time synchronization note
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "Lender Live Feed Status:",
                    style = CodeLabelSmall.copy(color = TextSecondary)
                )
                Text(
                    text = "SYNCED (WS / HTTP)",
                    style = CodeLabelSmall.copy(fontWeight = FontWeight.Bold, color = StatusEmerald)
                )
            }
        }

        Spacer(modifier = Modifier.height(24.dp))

        // Start new verification button
        Button(
            onClick = onStartNewVerification,
            modifier = Modifier
                .fillMaxWidth()
                .height(48.dp),
            colors = ButtonDefaults.buttonColors(
                containerColor = PrimaryButton,
                contentColor = PrimaryButtonText
            ),
            shape = RoundedCornerShape(6.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    imageVector = Icons.Default.Refresh,
                    contentDescription = "New Session",
                    modifier = Modifier.size(16.dp)
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = "Start New Verification",
                    fontWeight = FontWeight.Medium,
                    fontSize = 14.sp
                )
            }
        }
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

        Box(
            modifier = Modifier
                .clip(RoundedCornerShape(4.dp))
                .background(StatusEmeraldBg)
                .padding(horizontal = 6.dp, vertical = 2.dp)
        ) {
            Text(
                text = status,
                style = CodeLabel.copy(
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Bold,
                    color = StatusEmerald
                )
            )
        }
    }
}
