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

object GatewayApi {
    private val client = OkHttpClient.Builder()
        .connectTimeout(30, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .writeTimeout(60, TimeUnit.SECONDS)
        .build()

    private fun normalizeUrl(url: String): String {
        return url.trim().trimEnd('/')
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
