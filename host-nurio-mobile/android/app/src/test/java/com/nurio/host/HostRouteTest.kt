package com.nurio.host

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HostRouteTest {
    @Test
    fun onlyHostAndLoginRoutesStayInside() {
        listOf(
                "/auth/login",
                "/auth/logout",
                "/signup",
                "/hosts/events",
                "/events/1",
                "/hosts/dashboard",
                "/ko/hosts/events/51/edit",
                "/en/events/51/manage/games",
                "/login?return_to=/hosts/events",
            )
            .forEach { assertTrue(it, HostRoute.accepts("https://nurio.kr$it")) }
        listOf(
                "https://nurio.kr/admin",
                "https://nurio.kr/hosts/events/../admin",
                "https://nurio.kr/events",
                "http://nurio.kr/hosts/events",
                "https://nurio.kr.example.com/hosts/events",
                "https://nurio.kr:8080/login",
            )
            .forEach { assertFalse(it, HostRoute.accepts(it)) }
    }

    @Test
    fun onlyScannerCanRequestTheCamera() {
        val scanner = "https://nurio.kr/ko/events/116/attendance/scanner?mode=express"
        assertTrue(HostRoute.permitsCamera("https://nurio.kr/", scanner))
        assertFalse(HostRoute.permitsCamera("https://example.org", scanner))
        assertFalse(HostRoute.permitsCamera("https://nurio.kr", HostRoute.start))
    }
}
