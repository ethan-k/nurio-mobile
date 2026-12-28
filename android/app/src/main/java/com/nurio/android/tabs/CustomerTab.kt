package com.nurio.android.tabs

import com.nurio.android.AppEnvironment
import com.nurio.android.BuildConfig
import com.nurio.android.R
import dev.hotwire.navigation.navigator.NavigatorConfiguration

internal enum class CustomerTab(
    val key: String,
    val itemId: Int,
    val hostId: Int,
    val title: Int,
    val icon: Int,
) {
    HOME("home", R.id.tab_item_home, R.id.nav_host_home, R.string.tab_home, R.drawable.tab_home),
    MEET("meet", R.id.tab_item_meet, R.id.nav_host_meet, R.string.tab_meet, R.drawable.tab_meet),
    EVENTS("events", R.id.tab_item_events, R.id.nav_host_events, R.string.tab_events, R.drawable.tab_events),
    CHAT("chat", R.id.tab_item_chat, R.id.nav_host_chat, R.string.tab_chat, R.drawable.tab_chat),
    CLUBS("clubs", R.id.tab_item_clubs, R.id.nav_host_clubs, R.string.tab_clubs, R.drawable.tab_clubs),
    PROFILE("profile", R.id.tab_item_profile, R.id.nav_host_profile, R.string.tab_profile, R.drawable.tab_profile);

    val configuration
        get() = NavigatorConfiguration(key, AppEnvironment.tabLocation(BuildConfig.BASE_URL, key), hostId)
}
