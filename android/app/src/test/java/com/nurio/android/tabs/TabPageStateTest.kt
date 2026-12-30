package com.nurio.android.tabs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TabPageStateTest {
    private val standard = CustomerTab.standard { "title" }

    @Test
    fun visibilityDefaultsToVisibleAndFollowsEachTabsOwnPages() {
        val state = TabPageState()
        standard.forEach { assertTrue(state.isVisible(it)) }

        state.update(standard[1], TabPageReport.noNavigation)
        assertFalse(state.isVisible(standard[1]))
        assertTrue(state.isVisible(standard[0]))

        state.update(standard[1], TabPageReport(true, AvatarReport.Absent))
        state.update(standard[5], TabPageReport.noNavigation)
        assertTrue(state.isVisible(standard[1]))
        assertFalse(state.isVisible(standard[5]))
    }

    @Test
    fun reportsCarryBadgeCountsOnlyWhenTheNavigationIsPresent() {
        assertEquals(
            TabBadges(chat = 2, profile = 1),
            reportForEvents(
                """{"location":"$eventsLocation","hasNavigation":true,"chatUnreadCount":2,"profileBadgeCount":1}"""
            )?.badges,
        )
        assertEquals(
            TabBadges(chat = 0, profile = 0),
            reportForEvents("""{"location":"$eventsLocation","hasNavigation":true,"chatUnreadCount":"x"}""")?.badges,
        )
        assertNull(reportForEvents("""{"location":"$eventsLocation","hasNavigation":false}""")?.badges)
    }

    @Test
    fun reportsCarryTheTabsWhenTheyAreUsable() {
        val tabs = """[{"key":"home","path":"/home","title":"Home","icon":"home"},{"key":"chat","path":"/chat","title":"Chat","icon":"chat"}]"""

        assertEquals(
            listOf("home", "chat"),
            reportForEvents("""{"location":"$eventsLocation","hasNavigation":true,"tabs":$tabs}""")?.tabs?.map { it.key },
        )
        assertNull(reportForEvents("""{"location":"$eventsLocation","hasNavigation":true,"tabs":"bad"}""")?.tabs)
    }

    @Test
    fun reportsDistinguishAnAbsentAvatarFromAnExplicitNull() {
        assertEquals(
            TabPageReport(true, AvatarReport.Absent),
            reportForEvents("""{"location":"$eventsLocation","hasNavigation":true}"""),
        )
        assertEquals(
            TabPageReport(true, AvatarReport.Clear),
            reportForEvents("""{"location":"$eventsLocation","hasNavigation":true,"avatarURL":null}"""),
        )
        assertEquals(
            TabPageReport.noNavigation,
            reportForEvents("""{"location":"$eventsLocation","hasNavigation":false}"""),
        )
        assertEquals(
            TabPageReport.noNavigation,
            reportForEvents("""{"location":"$eventsLocation","hasNavigation":false,"avatarURL":"https://nurio.kr/photo"}"""),
        )
    }

    @Test
    fun acceptsOnlyAbsoluteHttpAndHttpsAvatarUrls() {
        for (url in listOf("https://cdn.example.org/photo.webp", "http://localhost:3000/photo")) {
            assertEquals(AvatarReport.Photo(url), reportAvatar(url))
        }
        for (url in listOf(
            "/photo",
            "file:///photo",
            "data:image/png;base64,AAAA",
            "javascript:alert(1)",
            "ftp://example.org/photo",
            "https:///photo",
            "https://user@example.org/photo",
            "https://example.org/bad path",
        )) {
            assertEquals("Unexpectedly accepted $url", AvatarReport.Clear, reportAvatar(url))
        }
    }

    @Test
    fun ignoresMalformedVisibilityReports() {
        for (message in listOf(
            "",
            "[]",
            "{}",
            """{"hasNavigation":true}""",
            """{"location":"$eventsLocation","hasNavigation":"true"}""",
            """{"location":"$eventsLocation","hasNavigation":null}""",
        )) {
            assertNull(reportForEvents(message))
        }
    }

    @Test
    fun backToEventsIgnoresALateReportFromEventDetail() {
        val detailLocation = "$eventsLocation/238"
        val detailReport = """{"location":"$detailLocation","hasNavigation":false}"""

        assertEquals(TabPageReport.noNavigation, TabPageReport.parseForLocation(detailReport, detailLocation))
        assertEquals(
            TabPageReport(true, AvatarReport.Absent),
            reportForEvents("""{"location":"$eventsLocation","hasNavigation":true}"""),
        )
        assertNull(reportForEvents(detailReport))
    }

    private fun reportAvatar(url: String): AvatarReport? =
        reportForEvents("""{"location":"$eventsLocation","hasNavigation":true,"avatarURL":"$url"}""")?.avatar

    private fun reportForEvents(message: String): TabPageReport? =
        TabPageReport.parseForLocation(message, eventsLocation)

    private val eventsLocation = "https://nurio.kr/events"
}
