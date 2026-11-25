package com.proofrail.borrower

import com.proofrail.borrower.network.GatewayApi
import com.proofrail.borrower.privacy.OnDeviceDpdpMasker
import com.proofrail.borrower.screens.QrPayloadParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.util.zip.ZipInputStream

class BorrowerUnitTest {

    @Test
    fun testNormalizeGatewayUrl() {
        assertEquals("http://192.168.1.10:4000", GatewayApi.normalizeGatewayUrl("192.168.1.10:4000"))
        assertEquals("http://10.0.2.2:4000", GatewayApi.normalizeGatewayUrl("http://10.0.2.2:4000/"))
        assertEquals("http://10.0.2.2:4000", GatewayApi.normalizeGatewayUrl("  http://10.0.2.2:4000///  "))
        assertEquals("https://gateway.proofrail.com/api", GatewayApi.normalizeGatewayUrl("  https://gateway.proofrail.com/api/  "))
        assertEquals("", GatewayApi.normalizeGatewayUrl("   "))
    }

    @Test
    fun testParseCaseStatusPending() {
        val rawJson = """
            {
                "id": "case-test-101",
                "borrower_name": "Aditya Verma",
                "status": "PENDING",
                "verdict": null,
                "composite_score": null,
                "final_decision": null,
                "decision_reason": null
            }
        """.trimIndent()

        val snapshot = GatewayApi.parseCaseStatus(rawJson)
        assertEquals("case-test-101", snapshot.caseId)
        assertEquals("Aditya Verma", snapshot.borrowerName)
        assertEquals("PENDING", snapshot.status)
        assertNull(snapshot.verdict)
        assertNull(snapshot.riskScore)
        assertNull(snapshot.lenderDecision)
        assertFalse(snapshot.pdfAnalyzed)
        assertFalse(snapshot.idMasked)
        assertFalse(snapshot.livenessVerified)
        assertNull(snapshot.trustTokenSignature)
    }

    @Test
    fun testParseCaseStatusApprovedWithTrustToken() {
        val rawJson = """
            {
                "id": "case-test-202",
                "borrower_name": "Priya Sharma",
                "status": "APPROVED",
                "verdict": "ALLOW",
                "composite_score": 0.04,
                "final_decision": "APPROVE",
                "decision_reason": "Low risk profile and valid attestations.",
                "pdf_report": { "tampering_detected": false },
                "id_report": { "dpdp_compliant": true },
                "liveness_report": { "passed": true },
                "trust_token": {
                    "signature": "8a3f91b7d4e5c2a10f8b6e4d2c0a9f7e5b3d1c9a8f7e6d4c2b0a8f6e4d2c0a9f",
                    "public_key": "ed25519_pk_test_123"
                }
            }
        """.trimIndent()

        val snapshot = GatewayApi.parseCaseStatus(rawJson)
        assertEquals("case-test-202", snapshot.caseId)
        assertEquals("Priya Sharma", snapshot.borrowerName)
        assertEquals("APPROVED", snapshot.status)
        assertEquals("ALLOW", snapshot.verdict)
        assertEquals(0.04, snapshot.riskScore ?: 0.0, 0.001)
        assertEquals("APPROVE", snapshot.lenderDecision)
        assertEquals("Low risk profile and valid attestations.", snapshot.decisionReason)
        assertTrue(snapshot.pdfAnalyzed)
        assertTrue(snapshot.idMasked)
        assertTrue(snapshot.livenessVerified)
        assertNotNull(snapshot.trustTokenSignature)
        assertNotNull(snapshot.trustTokenFingerprint)
        assertTrue(snapshot.trustTokenFingerprint!!.contains("..."))
    }

    @Test
    fun testParseCaseStatusRejectedBlocked() {
        val rawJson = """
            {
                "id": "case-test-303",
                "borrower_name": "Fraudulent Entity",
                "status": "REJECTED",
                "verdict": "BLOCK",
                "composite_score": 0.95,
                "final_decision": "REJECT",
                "decision_reason": "Mathematical discrepancy detected in bank PDF.",
                "pdf_report": { "tampering_detected": true },
                "id_report": null,
                "liveness_report": null
            }
        """.trimIndent()

        val snapshot = GatewayApi.parseCaseStatus(rawJson)
        assertEquals("case-test-303", snapshot.caseId)
        assertEquals("REJECTED", snapshot.status)
        assertEquals("BLOCK", snapshot.verdict)
        assertEquals(0.95, snapshot.riskScore ?: 0.0, 0.001)
        assertEquals("REJECT", snapshot.lenderDecision)
        assertTrue(snapshot.pdfAnalyzed)
        assertFalse(snapshot.idMasked)
        assertFalse(snapshot.livenessVerified)
    }

    @Test
    fun testQrPayloadParserValidFullPayload() {
        val sampleQrJson = """
            {
                "gateway_url": "http://192.168.1.15:4000",
                "case_id": "d3b07384-d113-46fb-a0ef-2fcb0fa8ffb0",
                "flash_challenge": ["#00FF00", "#0066FF", "#FF00AA"],
                "expires_at": "2026-11-24T16:00:00Z"
            }
        """.trimIndent()

        val parsed = QrPayloadParser.parse(sampleQrJson)
        assertNotNull(parsed)
        assertEquals("http://192.168.1.15:4000", parsed!!.gatewayUrl)
        assertEquals("d3b07384-d113-46fb-a0ef-2fcb0fa8ffb0", parsed.caseId)
        assertEquals(3, parsed.flashChallenge.size)
        assertEquals("#00FF00", parsed.flashChallenge[0])
        assertEquals("#0066FF", parsed.flashChallenge[1])
        assertEquals("#FF00AA", parsed.flashChallenge[2])
        assertEquals("2026-11-24T16:00:00Z", parsed.expiresAt)
    }

    @Test
    fun testQrPayloadParserMinimalPayloadDefaultsColors() {
        val minimalJson = """
            {
                "gateway_url": "http://10.0.2.2:4000/",
                "case_id": "case-99124-x"
            }
        """.trimIndent()

        val parsed = QrPayloadParser.parse(minimalJson)
        assertNotNull(parsed)
        assertEquals("http://10.0.2.2:4000", parsed!!.gatewayUrl)
        assertEquals("case-99124-x", parsed.caseId)
        assertEquals(3, parsed.flashChallenge.size)
        assertEquals("#00FF00", parsed.flashChallenge[0])
    }

    @Test
    fun testQrPayloadParserInvalidJsonReturnsNull() {
        assertNull(QrPayloadParser.parse("NOT_A_VALID_JSON_STRING"))
        assertNull(QrPayloadParser.parse("{ \"gateway_url\": \"http://foo\" }")) // missing case_id
    }

    @Test
    fun testQrPayloadParserUrl() {
        val urlWithHash = "http://192.168.1.5:4000/#/verify/abc-123"
        val parsed1 = QrPayloadParser.parse(urlWithHash)
        assertNotNull(parsed1)
        assertEquals("http://192.168.1.5:4000", parsed1!!.gatewayUrl)
        assertEquals("abc-123", parsed1.caseId)
        assertEquals(3, parsed1.flashChallenge.size)

        val urlWithPath = "http://10.176.203.34:4000/verify/case-456"
        val parsed2 = QrPayloadParser.parse(urlWithPath)
        assertNotNull(parsed2)
        assertEquals("http://10.176.203.34:4000", parsed2!!.gatewayUrl)
        assertEquals("case-456", parsed2.caseId)

        val urlWithTrailingSlash = "http://192.168.1.42:4000/verify/case-react-789/"
        val parsed3 = QrPayloadParser.parse(urlWithTrailingSlash)
        assertNotNull(parsed3)
        assertEquals("http://192.168.1.42:4000", parsed3!!.gatewayUrl)
        assertEquals("case-react-789", parsed3.caseId)

        val urlWithQueryAndWhitespace = "  http://192.168.1.5:4000/verify/case-123?source=lender_qr  "
        val parsed4 = QrPayloadParser.parse(urlWithQueryAndWhitespace)
        assertNotNull(parsed4)
        assertEquals("http://192.168.1.5:4000", parsed4!!.gatewayUrl)
        assertEquals("case-123", parsed4.caseId)
    }

    @Test
    fun testQrPayloadParserDeepLink() {
        val deepLink1 = "proofrail://verify?gateway=http://192.168.1.5:4000&case_id=xyz-789"
        val parsed1 = QrPayloadParser.parse(deepLink1)
        assertNotNull(parsed1)
        assertEquals("http://192.168.1.5:4000", parsed1!!.gatewayUrl)
        assertEquals("xyz-789", parsed1.caseId)

        val deepLink2 = "proofrail://verify/case-999?gateway=http://10.0.2.2:4000"
        val parsed2 = QrPayloadParser.parse(deepLink2)
        assertNotNull(parsed2)
        assertEquals("http://10.0.2.2:4000", parsed2!!.gatewayUrl)
        assertEquals("case-999", parsed2.caseId)

        val encodedWebDeepLink =
            "proofrail://verify?case_id=case-web-001&gateway_url=http%3A%2F%2F192.168.1.9%3A4000&flash=%2300FF00%2C%230066FF%2C%23FF00AA"
        val parsed3 = QrPayloadParser.parse(encodedWebDeepLink)
        assertNotNull(parsed3)
        assertEquals("http://192.168.1.9:4000", parsed3!!.gatewayUrl)
        assertEquals("case-web-001", parsed3.caseId)
        assertEquals(listOf("#00FF00", "#0066FF", "#FF00AA"), parsed3.flashChallenge)
    }

    @Test
    fun testQrPayloadParserNonProofRailReturnsNull() {
        assertNull(QrPayloadParser.parse(""))
        assertNull(QrPayloadParser.parse("upi://pay?pa=merchant@upi&pn=Store"))
        assertNull(QrPayloadParser.parse("WIFI:S:MyNetwork;T:WPA;P:secret;;"))
        assertNull(QrPayloadParser.parse("https://example.com/about"))
    }

    @Test
    fun testIsSensitiveIdTextMatches12DigitIds() {
        // Grouped 4-4-4
        assertTrue(OnDeviceDpdpMasker.isSensitiveIdText("1234 5678 9012"))
        assertTrue(OnDeviceDpdpMasker.isSensitiveIdText("9876-5432-1098"))
        // Continuous 12 digits
        assertTrue(OnDeviceDpdpMasker.isSensitiveIdText("123456789012"))
        assertTrue(OnDeviceDpdpMasker.isSensitiveIdText("Aadhaar No: 5544 3322 1100"))
    }

    @Test
    fun testIsSensitiveIdTextMatchesPanCodes() {
        assertTrue(OnDeviceDpdpMasker.isSensitiveIdText("ABCDE1234F"))
        assertTrue(OnDeviceDpdpMasker.isSensitiveIdText("pan: BKZPM8492L"))
        assertTrue(OnDeviceDpdpMasker.isSensitiveIdText("Permanent Account Number: ABCDE1234F"))
    }

    @Test
    fun testIsSensitiveIdTextMatchesProofRailDemoId() {
        assertTrue(OnDeviceDpdpMasker.isSensitiveIdText("PR-IND-8841-9023"))
        assertTrue(OnDeviceDpdpMasker.isSensitiveIdText("ID: PR-IND-1234-5678"))
        assertTrue(OnDeviceDpdpMasker.isSensitiveIdText("PR-IND-ABCD-EFGH"))
    }

    @Test
    fun testIsSensitiveIdTextIgnoresNonSensitiveHeaderAndNameText() {
        assertFalse(OnDeviceDpdpMasker.isSensitiveIdText("Aditya Verma"))
        assertFalse(OnDeviceDpdpMasker.isSensitiveIdText("GOVERNMENT OF INDIA"))
        assertFalse(OnDeviceDpdpMasker.isSensitiveIdText("INCOME TAX DEPARTMENT"))
        assertFalse(OnDeviceDpdpMasker.isSensitiveIdText("DOB: 15/08/1990"))
        assertFalse(OnDeviceDpdpMasker.isSensitiveIdText("Male"))
        assertFalse(OnDeviceDpdpMasker.isSensitiveIdText("Flat 402, Sunrise Towers, Bangalore"))
        assertFalse(OnDeviceDpdpMasker.isSensitiveIdText("PROOFRAIL VERIFICATION"))
    }

    @Test
    fun testFramesZipCreation() {
        val baseline = "BASELINE_IMAGE_BYTES".toByteArray()
        val flash1 = "FLASH_1_GREEN".toByteArray()
        val flash2 = "FLASH_2_BLUE".toByteArray()
        val flash3 = "FLASH_3_MAGENTA".toByteArray()

        val zipBytes = GatewayApi.createFramesZip(baseline, listOf(flash1, flash2, flash3))
        assertTrue(zipBytes.isNotEmpty())

        val entryNames = mutableListOf<String>()
        ZipInputStream(ByteArrayInputStream(zipBytes)).use { zis ->
            var entry = zis.nextEntry
            while (entry != null) {
                entryNames.add(entry.name)
                entry = zis.nextEntry
            }
        }

        assertEquals(4, entryNames.size)
        assertEquals("frame_0_baseline.jpg", entryNames[0])
        assertEquals("frame_1_flash.jpg", entryNames[1])
        assertEquals("frame_2_flash.jpg", entryNames[2])
        assertEquals("frame_3_flash.jpg", entryNames[3])
    }
}
