package com.nurio.android.tabs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CustomerTabTest {
    @Test
    fun tabItemsAndNavigatorHostsHaveUniqueDisjointIds() {
        val tabs = CustomerTab.entries
        val itemIds = tabs.map { it.itemId }.toSet()
        val hostIds = tabs.map { it.hostId }.toSet()

        assertEquals("Tab item IDs must be unique", tabs.size, itemIds.size)
        assertEquals("Navigator host IDs must be unique", tabs.size, hostIds.size)
        assertTrue("Tab items and navigator hosts must have distinct IDs", itemIds.intersect(hostIds).isEmpty())
    }
}
