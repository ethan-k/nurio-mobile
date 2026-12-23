package kr.nurio.partner.mobile.android

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PartnerRouteTest {
    private val host = "https://partner.nurio.kr"

    @Test
    fun scannerSupportsLocalizedSignedCodes() {
        assertTrue(PartnerRoute.scan("$host/activate?lang=ko&token=x"))
        assertTrue(PartnerRoute.scan("$host/scan?token=abc%2BZ%2F%3D&lang=en"))
        for (query in
            listOf("token=x&lang=ja", "lang=en&token=x&lang=ko", "token=%0A", "token=x&")) {
            assertFalse(query, PartnerRoute.scan("$host/scan?$query"))
        }
    }

    @Test
    fun scannerAcceptsOnlyPartnerTokens() {
        for (path in listOf("/activate", "/scan")) {
            assertTrue(PartnerRoute.scan("$host$path?token=q_tp9--dJ0"))
            listOf(
                    "http://partner.nurio.kr",
                    "$host.example.org",
                    "$host:9999",
                    "https://user@partner.nurio.kr",
                    "https://nurio.kr",
                    "$host/admin/..",
                )
                .forEach { assertFalse(it, PartnerRoute.scan("$it$path?token=abcd")) }
            listOf("", "?token=", "?token=1&token=2", "?token[]=2", "?token=xx#abc", "?token=a%26b")
                .forEach { assertFalse(it, PartnerRoute.scan("$host$path$it")) }
        }
        assertFalse(PartnerRoute.scan("$host/report.csv?token=abcd"))
    }

    @Test
    fun onlyExactPartnerOriginCanUseThePortalAndDownloadReports() {
        assertTrue(PartnerRoute.accepts("$host/?lang=ko"))
        assertTrue(PartnerRoute.accepts("$host/offers/2"))
        assertTrue(PartnerRoute.report("$host/report.csv?lang=en&from=2026-01-12"))
        assertFalse(PartnerRoute.report("$host/report.csv.bak"))
        listOf(
                "https://partner.nurio.kr.invalid",
                "https://partner.nurio.kr@evil.org",
                "http://partner.nurio.kr",
                "$host:443",
                "javascript:alert(1)",
                "https://nurio.kr",
            )
            .forEach {
                assertFalse(it, PartnerRoute.accepts("$it/report.csv"))
                assertFalse(it, PartnerRoute.report("$it/report.csv"))
            }
    }
}
