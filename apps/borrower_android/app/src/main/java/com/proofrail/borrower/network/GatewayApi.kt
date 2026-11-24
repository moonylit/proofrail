package com.proofrail.borrower.network

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.concurrent.TimeUnit
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

data class BankPdfUploadResult(
    val status: String,
    val verdict: String,
    val mathAuditPassed: Boolean,
    val tamperingDetected: Boolean,
    val riskScore: Double,
    val rawJson: String
)

data class IdCardUploadResult(
    val caseId: String,
    val sha256: String,
    val dpdpCompliant: Boolean,
    val maskedAttributes: List<String>,
    val facePreserved: Boolean,
    val rawJson: String
)

data class LivenessUploadResult(
    val status: String,
    val verdict: String,
    val passed: Boolean,
    val faceDetected: Boolean,
    val reflectionConfidence: Double,
    val riskScore: Double,
    val rawJson: String
)

data class CaseDetails(
    val id: String,
    val borrowerId: String,
    val borrowerName: String,
    val requestedAmount: Double,
    val status: String,
    val verdict: String?,
    val flashChallenge: List<String>
)

data class CaseStatusSnapshot(
    val caseId: String,
    val borrowerName: String,
    val status: String,
    val verdict: String?,
    val riskScore: Double?,
    val lenderDecision: String?,
    val decisionReason: String?,
    val pdfAnalyzed: Boolean,
    val idMasked: Boolean,
    val livenessVerified: Boolean,
    val trustTokenSignature: String?,
    val trustTokenFingerprint: String?
)

object GatewayApi {
    private val client = OkHttpClient.Builder()
        .connectTimeout(30, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .writeTimeout(60, TimeUnit.SECONDS)
        .build()

    /**
     * Normalizes a raw gateway URL string:
     * - Trims surrounding whitespace
     * - Adds "http://" scheme if missing
     * - Removes trailing slashes
     */
    fun normalizeGatewayUrl(rawUrl: String): String {
        val trimmed = rawUrl.trim()
        if (trimmed.isEmpty()) return ""
        val withScheme = if (!trimmed.startsWith("http://", ignoreCase = true) &&
            !trimmed.startsWith("https://", ignoreCase = true)
        ) {
            "http://$trimmed"
        } else {
            trimmed
        }
        return withScheme.trimEnd('/')
    }

    private fun normalizeUrl(url: String): String {
        return normalizeGatewayUrl(url)
    }

    /**
     * Checks gateway connectivity by pinging GET /health.
     * Returns elapsed round-trip time in milliseconds on success.
     */
    suspend fun checkHealth(gatewayUrl: String): Result<Long> = withContext(Dispatchers.IO) {
        val normalized = normalizeGatewayUrl(gatewayUrl)
        if (normalized.isBlank()) {
            return@withContext Result.failure(IOException("Gateway URL is empty"))
        }

        try {
            val start = System.currentTimeMillis()
            val request = Request.Builder()
                .url("$normalized/health")
                .get()
                .build()

            val response = client.newCall(request).execute()
            val elapsed = System.currentTimeMillis() - start

            if (response.isSuccessful) {
                Result.success(elapsed)
            } else {
                Result.failure(IOException("Gateway returned HTTP ${response.code}"))
            }
        } catch (e: Exception) {
            Result.failure(IOException("Failed to connect to gateway: ${e.message}", e))
        }
    }

    /**
     * Parses a raw JSON string of a Case into a CaseStatusSnapshot.
     */
    fun parseCaseStatus(jsonString: String): CaseStatusSnapshot {
        val json = JSONObject(jsonString)
        val caseId = json.getString("id")
        val borrowerName = json.optString("borrower_name", "")
        val status = json.optString("status", "PENDING")
        val verdict = if (json.has("verdict") && !json.isNull("verdict")) json.getString("verdict") else null
        val riskScore = if (json.has("composite_score") && !json.isNull("composite_score")) json.getDouble("composite_score") else null
        val lenderDecision = if (json.has("final_decision") && !json.isNull("final_decision")) json.getString("final_decision") else null
        val decisionReason = if (json.has("decision_reason") && !json.isNull("decision_reason")) json.getString("decision_reason") else null

        val pdfAnalyzed = json.has("pdf_report") && !json.isNull("pdf_report")
        val idMasked = json.has("id_report") && !json.isNull("id_report")
        val livenessVerified = json.has("liveness_report") && !json.isNull("liveness_report")

        val trustTokenObj = json.optJSONObject("trust_token")
        val signature = trustTokenObj?.optString("signature")?.takeIf { it.isNotBlank() }
        val publicKey = trustTokenObj?.optString("public_key")?.takeIf { it.isNotBlank() }
        val fingerprint = signature?.let {
            if (it.length > 16) "${it.take(8)}...${it.takeLast(8)}" else it
        } ?: publicKey?.let {
            if (it.length > 16) "${it.take(8)}...${it.takeLast(8)}" else it
        }

        return CaseStatusSnapshot(
            caseId = caseId,
            borrowerName = borrowerName,
            status = status,
            verdict = verdict,
            riskScore = riskScore,
            lenderDecision = lenderDecision,
            decisionReason = decisionReason,
            pdfAnalyzed = pdfAnalyzed,
            idMasked = idMasked,
            livenessVerified = livenessVerified,
            trustTokenSignature = signature,
            trustTokenFingerprint = fingerprint
        )
    }

    /**
     * Retrieves current Case status snapshot from Rust Gateway (/cases/:id).
     */
    suspend fun getCaseStatus(
        gatewayUrl: String,
        caseId: String
    ): Result<CaseStatusSnapshot> = withContext(Dispatchers.IO) {
        try {
            val url = "${normalizeGatewayUrl(gatewayUrl)}/cases/$caseId"
            val request = Request.Builder()
                .url(url)
                .get()
                .build()

            val response = client.newCall(request).execute()
            val responseBody = response.body?.string().orEmpty()

            if (!response.isSuccessful) {
                return@withContext Result.failure(IOException("HTTP ${response.code}: $responseBody"))
            }

            Result.success(parseCaseStatus(responseBody))
        } catch (e: Exception) {
            Result.failure(IOException("Failed to get case status: ${e.message}", e))
        }
    }

    /**
     * Upload Bank Statement PDF to Rust Gateway (/cases/:id/bank-pdf).
     * Multipart field: "file" (application/pdf).
     */
    suspend fun uploadBankPdf(
        gatewayUrl: String,
        caseId: String,
        pdfBytes: ByteArray,
        fileName: String = "statement.pdf"
    ): Result<BankPdfUploadResult> = withContext(Dispatchers.IO) {
        try {
            val url = "${normalizeUrl(gatewayUrl)}/cases/$caseId/bank-pdf"
            val filePart = MultipartBody.Part.createFormData(
                "file",
                fileName,
                pdfBytes.toRequestBody("application/pdf".toMediaTypeOrNull())
            )
            val requestBody = MultipartBody.Builder()
                .setType(MultipartBody.FORM)
                .addPart(filePart)
                .build()

            val request = Request.Builder()
                .url(url)
                .post(requestBody)
                .build()

            val response = client.newCall(request).execute()
            val responseBody = response.body?.string().orEmpty()

            if (!response.isSuccessful) {
                val errorMsg = try {
                    JSONObject(responseBody).optString("error", "HTTP ${response.code}")
                } catch (_: Exception) {
                    "HTTP ${response.code}: $responseBody"
                }
                return@withContext Result.failure(IOException("Gateway error: $errorMsg"))
            }

            val json = JSONObject(responseBody)
            val status = json.optString("status", "ANALYZED")
            val verdict = json.optString("verdict", "UNKNOWN")
            val report = json.optJSONObject("report")

            val mathAuditPassed = report?.optBoolean("math_audit_passed", true) ?: true
            val tamperingDetected = report?.optBoolean("tampering_detected", false) ?: false
            val riskScore = report?.optDouble("risk_score", 0.0) ?: 0.0

            Result.success(
                BankPdfUploadResult(
                    status = status,
                    verdict = verdict,
                    mathAuditPassed = mathAuditPassed,
                    tamperingDetected = tamperingDetected,
                    riskScore = riskScore,
                    rawJson = responseBody
                )
            )
        } catch (e: Exception) {
            Result.failure(IOException("Failed to upload bank PDF: ${e.message}", e))
        }
    }

    /**
     * Upload DPDP-masked Identity document PNG to Rust Gateway (/cases/:id/id-card).
     * Multipart fields: "file" (image/png) and "masked_attributes" (JSON string).
     */
    suspend fun uploadMaskedId(
        gatewayUrl: String,
        caseId: String,
        redactedPngBytes: ByteArray,
        maskedAttributes: List<String> = listOf("AADHAAR_FIRST_8_DIGITS", "PAN_CODE", "DEMO_ID")
    ): Result<IdCardUploadResult> = withContext(Dispatchers.IO) {
        try {
            val url = "${normalizeUrl(gatewayUrl)}/cases/$caseId/id-card"
            val filePart = MultipartBody.Part.createFormData(
                "file",
                "${caseId}_masked_id.png",
                redactedPngBytes.toRequestBody("image/png".toMediaTypeOrNull())
            )

            val attrsJsonArray = JSONArray(maskedAttributes).toString()

            val requestBody = MultipartBody.Builder()
                .setType(MultipartBody.FORM)
                .addPart(filePart)
                .addFormDataPart("masked_attributes", attrsJsonArray)
                .build()

            val request = Request.Builder()
                .url(url)
                .post(requestBody)
                .build()

            val response = client.newCall(request).execute()
            val responseBody = response.body?.string().orEmpty()

            if (!response.isSuccessful) {
                val errorMsg = try {
                    JSONObject(responseBody).optString("error", "HTTP ${response.code}")
                } catch (_: Exception) {
                    "HTTP ${response.code}: $responseBody"
                }
                return@withContext Result.failure(IOException("Gateway error: $errorMsg"))
            }

            val json = JSONObject(responseBody)
            val returnedCaseId = json.optString("case_id", caseId)
            val sha256 = json.optString("sha256", "")
            val dpdpCompliant = json.optBoolean("dpdp_compliant", true)
            val facePreserved = json.optBoolean("face_preserved", true)
            val attrsJson = json.optJSONArray("masked_attributes")
            val attrsList = mutableListOf<String>()
            if (attrsJson != null) {
                for (i in 0 until attrsJson.length()) {
                    attrsList.add(attrsJson.getString(i))
                }
            }

            Result.success(
                IdCardUploadResult(
                    caseId = returnedCaseId,
                    sha256 = sha256,
                    dpdpCompliant = dpdpCompliant,
                    maskedAttributes = if (attrsList.isNotEmpty()) attrsList else maskedAttributes,
                    facePreserved = facePreserved,
                    rawJson = responseBody
                )
            )
        } catch (e: Exception) {
            Result.failure(IOException("Failed to upload masked ID: ${e.message}", e))
        }
    }

    /**
     * Upload color-flash selfie sequence frames to Rust Gateway (/cases/:id/liveness).
     * Multipart fields: "challenge" (JSON string array) and "frames" (zip file of JPEG frames).
     */
    suspend fun uploadLivenessFrames(
        gatewayUrl: String,
        caseId: String,
        baselineJpeg: ByteArray,
        flashFramesJpeg: List<ByteArray>,
        challengeColors: List<String>
    ): Result<LivenessUploadResult> = withContext(Dispatchers.IO) {
        try {
            val url = "${normalizeUrl(gatewayUrl)}/cases/$caseId/liveness"

            // Build zip in-memory containing baseline and flash frames in alphabetical order
            val zipBytes = createFramesZip(baselineJpeg, flashFramesJpeg)

            val zipPart = MultipartBody.Part.createFormData(
                "frames",
                "frames.zip",
                zipBytes.toRequestBody("application/zip".toMediaTypeOrNull())
            )

            val challengeJson = JSONArray(challengeColors).toString()

            val requestBody = MultipartBody.Builder()
                .setType(MultipartBody.FORM)
                .addFormDataPart("challenge", challengeJson)
                .addPart(zipPart)
                .build()

            val request = Request.Builder()
                .url(url)
                .post(requestBody)
                .build()

            val response = client.newCall(request).execute()
            val responseBody = response.body?.string().orEmpty()

            if (!response.isSuccessful) {
                val errorMsg = try {
                    JSONObject(responseBody).optString("error", "HTTP ${response.code}")
                } catch (_: Exception) {
                    "HTTP ${response.code}: $responseBody"
                }
                return@withContext Result.failure(IOException("Gateway error: $errorMsg"))
            }

            val json = JSONObject(responseBody)
            val status = json.optString("status", "ANALYZED")
            val verdict = json.optString("verdict", "UNKNOWN")
            val report = json.optJSONObject("report")

            val passed = report?.optBoolean("passed", false) ?: false
            val faceDetected = report?.optBoolean("face_detected", false) ?: false
            val reflectionConfidence = report?.optDouble("reflection_confidence", 0.0) ?: 0.0
            val riskScore = report?.optDouble("risk_score", 0.0) ?: 0.0

            Result.success(
                LivenessUploadResult(
                    status = status,
                    verdict = verdict,
                    passed = passed,
                    faceDetected = faceDetected,
                    reflectionConfidence = reflectionConfidence,
                    riskScore = riskScore,
                    rawJson = responseBody
                )
            )
        } catch (e: Exception) {
            Result.failure(IOException("Failed to upload liveness sequence: ${e.message}", e))
        }
    }

    /**
     * Retrieve current Case metadata from Rust Gateway (/cases/:id).
     */
    suspend fun getCase(
        gatewayUrl: String,
        caseId: String
    ): Result<CaseDetails> = withContext(Dispatchers.IO) {
        try {
            val url = "${normalizeUrl(gatewayUrl)}/cases/$caseId"
            val request = Request.Builder()
                .url(url)
                .get()
                .build()

            val response = client.newCall(request).execute()
            val responseBody = response.body?.string().orEmpty()

            if (!response.isSuccessful) {
                return@withContext Result.failure(IOException("HTTP ${response.code}: $responseBody"))
            }

            val json = JSONObject(responseBody)
            val qr = json.optJSONObject("qr_payload")
            val challengeArray = qr?.optJSONArray("flash_challenge")
            val challenges = mutableListOf<String>()
            if (challengeArray != null) {
                for (i in 0 until challengeArray.length()) {
                    challenges.add(challengeArray.getString(i))
                }
            }
            if (challenges.isEmpty()) {
                challenges.addAll(listOf("#00FF00", "#0066FF", "#FF00AA"))
            }

            Result.success(
                CaseDetails(
                    id = json.getString("id"),
                    borrowerId = json.optString("borrower_id", ""),
                    borrowerName = json.optString("borrower_name", ""),
                    requestedAmount = json.optDouble("requested_amount", 0.0),
                    status = json.optString("status", "PENDING"),
                    verdict = if (json.has("verdict") && !json.isNull("verdict")) json.getString("verdict") else null,
                    flashChallenge = challenges
                )
            )
        } catch (e: Exception) {
            Result.failure(IOException("Failed to get case details: ${e.message}", e))
        }
    }

    /**
     * Packages baseline frame and flash frames into an ordered zip archive.
     * Entry names are chosen to be strictly ordered alphabetically:
     * frame_0_baseline.jpg, frame_1_flash.jpg, frame_2_flash.jpg...
     */
    fun createFramesZip(baselineJpeg: ByteArray, flashFramesJpeg: List<ByteArray>): ByteArray {
        val baos = ByteArrayOutputStream()
        ZipOutputStream(baos).use { zos ->
            // Frame 0: Baseline
            val baselineEntry = ZipEntry("frame_0_baseline.jpg")
            zos.putNextEntry(baselineEntry)
            zos.write(baselineJpeg)
            zos.closeEntry()

            // Frames 1..N: Flash frames
            flashFramesJpeg.forEachIndexed { index, frameBytes ->
                val flashEntry = ZipEntry("frame_${index + 1}_flash.jpg")
                zos.putNextEntry(flashEntry)
                zos.write(frameBytes)
                zos.closeEntry()
            }
        }
        return baos.toByteArray()
    }
}
