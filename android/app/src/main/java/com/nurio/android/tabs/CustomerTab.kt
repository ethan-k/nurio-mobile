package com.nurio.android.tabs

import com.nurio.android.AppEnvironment
import com.nurio.android.BuildConfig
import com.nurio.android.LocalePath
import com.nurio.android.R
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.net.URI

/** One bottom tab. The website's bottom navigation supplies the list, so tabs change without an app release. */
internal data class CustomerTab(
    val key: String,
    val path: String,
    val title: String,
    val iconName: String,
    val slot: Int,
) {
    val itemId get() = ITEM_IDS[slot]
    val hostId get() = HOST_IDS[slot]
    val icon get() = ICONS[iconName] ?: R.drawable.tab_more
    val configuration
        get() = NavigatorConfiguration(key, AppEnvironment.tabLocation(BuildConfig.BASE_URL, path), hostId)

    companion object {
        fun initial(tabs: List<CustomerTab>, restoredKey: String?): CustomerTab =
            tabs.firstOrNull { it.key == restoredKey }
                ?: tabs.firstOrNull { it.key == "meet" }
                ?: tabs.first()

        const val CHAT = "chat"
        const val PROFILE = "profile"

        private val ITEM_IDS = listOf(
            R.id.tab_item_0, R.id.tab_item_1, R.id.tab_item_2,
            R.id.tab_item_3, R.id.tab_item_4, R.id.tab_item_5,
        )
        private val HOST_IDS = listOf(
            R.id.nav_host_0, R.id.nav_host_1, R.id.nav_host_2,
            R.id.nav_host_3, R.id.nav_host_4, R.id.nav_host_5,
        )
        private val ICONS = mapOf(
            "home" to R.drawable.tab_home,
            "events" to R.drawable.tab_events,
            "meet" to R.drawable.tab_meet,
            "chat" to R.drawable.tab_chat,
            "clubs" to R.drawable.tab_clubs,
            "profile" to R.drawable.tab_profile,
            "calendar" to R.drawable.tab_calendar,
            "ticket" to R.drawable.tab_ticket,
            "heart" to R.drawable.tab_heart,
            "star" to R.drawable.tab_star,
            "gift" to R.drawable.tab_gift,
            "book" to R.drawable.tab_book,
            "map" to R.drawable.tab_map,
            "bell" to R.drawable.tab_bell,
            "games" to R.drawable.tab_games,
        )
        private val STANDARD_TITLES = listOf(
            "home" to R.string.tab_home,
            "events" to R.string.tab_events,
            "meet" to R.string.tab_meet,
            CHAT to R.string.tab_chat,
            "clubs" to R.string.tab_clubs,
            PROFILE to R.string.tab_profile,
        )

        /** Used until a page has reported its own list. */
        fun standard(title: (Int) -> String): List<CustomerTab> =
            STANDARD_TITLES.mapIndexed { slot, (key, name) -> CustomerTab(key, "/$key", title(name), key, slot) }

        fun decode(json: String?): List<CustomerTab>? =
            json?.let { runCatching { Json.parseToJsonElement(it) }.getOrNull() }?.let(::list)

        fun encode(tabs: List<CustomerTab>): String = buildJsonArray {
            tabs.forEach { tab ->
                add(buildJsonObject {
                    put("key", tab.key)
                    put("path", tab.path)
                    put("title", tab.title)
                    put("icon", tab.iconName)
                })
            }
        }.toString()

        /** Rejects the whole list when any part is unusable, so a bad page cannot break the bar. */
        fun list(value: JsonElement?): List<CustomerTab>? {
            val entries = value as? JsonArray ?: return null
            if (entries.size !in 2..HOST_IDS.size) return null
            val tabs = entries.mapIndexed { slot, entry ->
                val fields = entry as? JsonObject ?: return null
                CustomerTab(
                    key = fields.text("key") ?: return null,
                    // Without the page's language prefix, the server keeps choosing the member's own language.
                    path = fields.text("path")?.let(LocalePath::strip)?.takeIf(::isAppPath) ?: return null,
                    title = fields.text("title") ?: return null,
                    iconName = fields.text("icon") ?: return null,
                    slot = slot,
                )
            }
            return tabs.takeIf { it.distinctBy(CustomerTab::key).size == it.size }
        }

        private fun JsonObject.text(key: String): String? =
            (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content?.ifEmpty { null }

        private fun isAppPath(path: String): Boolean =
            path.startsWith("/") && !path.startsWith("//") && runCatching { URI(path) }.isSuccess
    }
}
