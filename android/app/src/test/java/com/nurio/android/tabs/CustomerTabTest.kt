package com.nurio.android.tabs

import com.nurio.android.R
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CustomerTabTest {
    private val standard = CustomerTab.standard { "title" }

    @Test
    fun launchPrefersRestoredTabThenMeetThenFirstAvailable() {
        assertEquals("meet", CustomerTab.initial(standard, null).key)
        assertEquals("chat", CustomerTab.initial(standard, "chat").key)
        assertEquals("home", CustomerTab.initial(standard.take(2), null).key)
    }

    @Test
    fun standardTabsKeepMeetThirdAndProfileLast() {
        assertEquals(listOf("home", "events", "meet", "chat", "clubs", "profile"), standard.map { it.key })
    }

    @Test
    fun tabItemsAndNavigatorHostsHaveUniqueDisjointIds() {
        val itemIds = standard.map { it.itemId }.toSet()
        val hostIds = standard.map { it.hostId }.toSet()

        assertEquals("Tab item IDs must be unique", standard.size, itemIds.size)
        assertEquals("Navigator host IDs must be unique", standard.size, hostIds.size)
        assertTrue("Tab items and navigator hosts must have distinct IDs", itemIds.intersect(hostIds).isEmpty())
    }

    @Test
    fun savedTabsKeepTheirOrderLinksAndIcons() {
        val tabs = CustomerTab.decode("[${entry("events")},${entry("games", "/play")},${entry("profile")}]")!!

        assertEquals(tabs, CustomerTab.decode(CustomerTab.encode(tabs)))
        assertEquals(listOf("events", "games", "profile"), tabs.map { it.key })
        assertEquals("/play", tabs[1].path)
        assertEquals(R.drawable.tab_games, tabs[1].icon)
    }

    @Test
    fun rejectsUnusableLists() {
        val home = entry("home")
        for (json in listOf(
            null, "", "broken", "{}", "[]", "[$home]", "[$home,$home]", "[$home,{\"key\":\"events\"}]",
            (0..6).joinToString(",", "[", "]") { entry("tab$it") },
        )) {
            assertNull(json, CustomerTab.decode(json))
        }
        for (path in listOf("", "events", "//example.org", "https://example.org", "/bad path")) {
            assertNull(path, CustomerTab.decode("[$home,${entry("events", path)}]"))
        }
    }

    @Test
    fun dropsThePageLanguageFromLinks() {
        val tabs = CustomerTab.decode("[${entry("home", "/ko/home")},${entry("events", "/en/events?a=1")}]")

        assertEquals(listOf("/home", "/events?a=1"), tabs?.map { it.path })
    }

    @Test
    fun unknownIconsUseAGenericIcon() {
        assertEquals(R.drawable.tab_more, CustomerTab.decode("[${entry("home")},${entry("new")}]")!![1].icon)
    }

    private fun entry(key: String, path: String = "/$key") =
        """{"key":"$key","path":"$path","title":"$key","icon":"$key"}"""
}
