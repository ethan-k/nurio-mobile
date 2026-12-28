package com.nurio.android

import org.junit.Assert.assertEquals
import org.junit.Test

class AppEnvironmentTest {
    @Test
    fun tabRootsAreBuiltFromTheAppEnvironment() {
        for (tab in listOf("home", "meet", "events", "chat", "clubs", "profile")) {
            assertEquals("https://nurio.kr/$tab", AppEnvironment.tabLocation("https://nurio.kr", tab))
            assertEquals("https://nurio.kr/$tab", AppEnvironment.tabLocation("https://nurio.kr/", tab))
        }
    }
}
