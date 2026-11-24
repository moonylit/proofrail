package com.proofrail.borrower.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.proofrail.borrower.ui.theme.BorderHairline
import com.proofrail.borrower.ui.theme.StatusEmerald
import com.proofrail.borrower.ui.theme.StatusEmeraldBg
import com.proofrail.borrower.ui.theme.SurfaceCard
import com.proofrail.borrower.ui.theme.TextPrimary
import com.proofrail.borrower.ui.theme.TextSecondary
import com.proofrail.borrower.ui.theme.TextTertiary

data class StepDefinition(
    val number: String,
    val title: String
)

@Composable
fun VerificationStepper(
    currentStep: Int,
    modifier: Modifier = Modifier
) {
    val steps = listOf(
        StepDefinition("01", "PAIR"),
        StepDefinition("02", "DOCUMENTS"),
        StepDefinition("03", "LIVENESS")
    )

    Box(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(SurfaceCard)
            .border(1.dp, BorderHairline, RoundedCornerShape(8.dp))
            .padding(horizontal = 14.dp, vertical = 10.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            steps.forEachIndexed { index, step ->
                val stepIndex = index + 1
                val isCompleted = stepIndex < currentStep
                val isActive = stepIndex == currentStep
                val isUpcoming = stepIndex > currentStep

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.weight(1f, fill = false)
                ) {
                    // Step Indicator Pill / Circle
                    if (isCompleted) {
                        Box(
                            modifier = Modifier
                                .size(20.dp)
                                .clip(CircleShape)
                                .background(StatusEmeraldBg)
                                .border(1.dp, StatusEmerald, CircleShape),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Default.Check,
                                contentDescription = "Step Completed",
                                tint = StatusEmerald,
                                modifier = Modifier.size(12.dp)
                            )
                        }
                    } else if (isActive) {
                        Box(
                            modifier = Modifier
                                .size(20.dp)
                                .clip(CircleShape)
                                .background(TextPrimary),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = step.number,
                                fontSize = 10.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace,
                                color = Color.White
                            )
                        }
                    } else {
                        Box(
                            modifier = Modifier
                                .size(20.dp)
                                .clip(CircleShape)
                                .background(Color(0xFFF4F4F5))
                                .border(1.dp, BorderHairline, CircleShape),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = step.number,
                                fontSize = 10.sp,
                                fontWeight = FontWeight.Medium,
                                fontFamily = FontFamily.Monospace,
                                color = TextTertiary
                            )
                        }
                    }

                    Spacer(modifier = Modifier.width(6.dp))

                    // Step Title
                    Text(
                        text = step.title,
                        fontSize = 11.sp,
                        fontWeight = if (isActive) FontWeight.Bold else FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        color = when {
                            isActive -> TextPrimary
                            isCompleted -> StatusEmerald
                            else -> TextTertiary
                        },
                        letterSpacing = 0.5.sp
                    )
                }

                // Connector between steps
                if (index < steps.size - 1) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .padding(horizontal = 8.dp)
                            .height(1.dp)
                            .background(
                                if (stepIndex < currentStep) StatusEmerald.copy(alpha = 0.4f)
                                else BorderHairline
                            )
                    )
                }
            }
        }
    }
}
