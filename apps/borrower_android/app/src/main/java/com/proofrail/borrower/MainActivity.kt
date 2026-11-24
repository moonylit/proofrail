package com.proofrail.borrower

import android.Manifest
import android.content.pm.PackageManager
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import com.proofrail.borrower.screens.CompletionScreen
import com.proofrail.borrower.screens.DocumentUploadScreen
import com.proofrail.borrower.screens.FlashLivenessScreen
import com.proofrail.borrower.screens.QrPayloadParser
import com.proofrail.borrower.screens.QrPayloadResult
import com.proofrail.borrower.screens.QrScanScreen
import com.proofrail.borrower.ui.theme.BackgroundCanvas
import com.proofrail.borrower.ui.theme.BorrowerTheme
import com.proofrail.borrower.ui.theme.PrimaryButton
import com.proofrail.borrower.ui.theme.PrimaryButtonText
import com.proofrail.borrower.ui.theme.TextPrimary
import com.proofrail.borrower.ui.theme.TextSecondary

sealed class Screen(val route: String) {
    data object QrScan : Screen("qr_scan")
    data object DocumentUpload : Screen("document_upload")
    data object FlashLiveness : Screen("flash_liveness")
    data object Completion : Screen("completion")
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val deepLinkPayload = intent?.data?.toString()?.let { QrPayloadParser.parse(it) }
        setContent {
            BorrowerTheme {
                Surface(
                    modifier = Modifier.fillMaxSize(),
                    color = MaterialTheme.colorScheme.background
                ) {
                    BorrowerApp(initialPayload = deepLinkPayload)
                }
            }
        }
    }
}

@Composable
fun BorrowerApp(initialPayload: QrPayloadResult? = null) {
    val context = LocalContext.current
    val navController = rememberNavController()

    // Permission state
    var hasCameraPermission by remember {
        mutableStateOf(
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.CAMERA
            ) == PackageManager.PERMISSION_GRANTED
        )
    }

    val permissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { isGranted ->
        hasCameraPermission = isGranted
    }

    LaunchedEffect(Unit) {
        if (!hasCameraPermission) {
            permissionLauncher.launch(Manifest.permission.CAMERA)
        }
    }

    // Shared Session State
    var activeGatewayUrl by remember {
        mutableStateOf(initialPayload?.gatewayUrl ?: "http://10.0.2.2:4000")
    }
    var activeCaseId by remember {
        mutableStateOf(initialPayload?.caseId ?: "")
    }
    var activeChallengeColors by remember {
        mutableStateOf(
            if (initialPayload != null && initialPayload.flashChallenge.isNotEmpty()) {
                initialPayload.flashChallenge
            } else {
                listOf("#00FF00", "#0066FF", "#FF00AA")
            }
        )
    }

    if (!hasCameraPermission) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(BackgroundCanvas)
                .padding(24.dp),
            contentAlignment = Alignment.Center
        ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(
                    text = "Camera Permission Required",
                    fontSize = 18.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = TextPrimary
                )
                Spacer(modifier = Modifier.height(8.dp))
                Text(
                    text = "ProofRail requires camera access to scan loan handshake QR codes and perform color-flash liveness attestation.",
                    fontSize = 13.sp,
                    color = TextSecondary,
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center
                )
                Spacer(modifier = Modifier.height(20.dp))
                Button(
                    onClick = { permissionLauncher.launch(Manifest.permission.CAMERA) },
                    colors = ButtonDefaults.buttonColors(
                        containerColor = PrimaryButton,
                        contentColor = PrimaryButtonText
                    )
                ) {
                    Text("Grant Camera Permission")
                }
            }
        }
        return
    }

    val startDest = if (initialPayload != null && initialPayload.caseId.isNotBlank()) {
        Screen.DocumentUpload.route
    } else {
        Screen.QrScan.route
    }

    NavHost(
        navController = navController,
        startDestination = startDest
    ) {
        composable(Screen.QrScan.route) {
            QrScanScreen(
                onHandshakeSuccess = { qrPayload ->
                    activeGatewayUrl = qrPayload.gatewayUrl
                    activeCaseId = qrPayload.caseId
                    if (qrPayload.flashChallenge.isNotEmpty()) {
                        activeChallengeColors = qrPayload.flashChallenge
                    }
                    navController.navigate(Screen.DocumentUpload.route)
                }
            )
        }

        composable(Screen.DocumentUpload.route) {
            DocumentUploadScreen(
                gatewayUrl = activeGatewayUrl,
                caseId = activeCaseId,
                onProceedToLiveness = {
                    navController.navigate(Screen.FlashLiveness.route)
                }
            )
        }

        composable(Screen.FlashLiveness.route) {
            FlashLivenessScreen(
                gatewayUrl = activeGatewayUrl,
                caseId = activeCaseId,
                challengeColors = activeChallengeColors,
                onLivenessCompleted = {
                    navController.navigate(Screen.Completion.route)
                }
            )
        }

        composable(Screen.Completion.route) {
            CompletionScreen(
                gatewayUrl = activeGatewayUrl,
                caseId = activeCaseId,
                onStartNewVerification = {
                    activeCaseId = ""
                    navController.navigate(Screen.QrScan.route) {
                        popUpTo(Screen.QrScan.route) { inclusive = true }
                    }
                }
            )
        }
    }
}
