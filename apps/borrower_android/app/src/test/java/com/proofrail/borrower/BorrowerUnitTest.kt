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
