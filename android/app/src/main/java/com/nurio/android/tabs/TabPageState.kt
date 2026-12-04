package com.nurio.android.tabs

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import java.net.URI

internal class TabPageState {
    private val pages = mutableMapOf<CustomerTab, TabPageReport>()

    fun update(tab: CustomerTab, report: TabPageReport) {
        pages[tab] = report
    }

    fun page(tab: CustomerTab): TabPageReport? = pages[tab]

    fun isVisible(tab: CustomerTab): Boolean = page(tab)?.hasNavigation ?: true
}

internal data class TabPageReport(
    val hasNavigation: Boolean,
    val avatar: AvatarReport,
) {
    companion object {
        val noNavigation = TabPageReport(false, AvatarReport.Absent)

        fun parseForLocation(message: String, location: String): TabPageReport? {
            val data = runCatching { Json.parseToJsonElement(message) }.getOrNull() as? JsonObject
                ?: return null
            val reportedLocation = data["location"] as? JsonPrimitive ?: return null
            if (!reportedLocation.isString || reportedLocation.content != location) return null
            val navigation = data["hasNavigation"] as? JsonPrimitive ?: return null
            val hasNavigation = navigation.takeUnless { it.isString }?.booleanOrNull ?: return null
            if (!hasNavigation) return noNavigation

            val avatar = when (val value = data["avatarURL"]) {
                null -> AvatarReport.Absent
                JsonNull -> AvatarReport.Clear
                is JsonPrimitive -> value.takeIf { it.isString }
                    ?.content?.let(::avatarUrl)?.let { AvatarReport.Photo(it) } ?: AvatarReport.Clear
                else -> AvatarReport.Clear
            }
            return TabPageReport(true, avatar)
        }

        private fun avatarUrl(value: String): String? {
            val uri = runCatching { URI(value) }.getOrNull() ?: return null
            if (uri.scheme?.lowercase() !in setOf("http", "https") ||
                uri.host.isNullOrEmpty() || uri.rawUserInfo != null
            ) return null
            return uri.toASCIIString()
        }
    }
}

internal sealed interface AvatarReport {
    data object Absent : AvatarReport
    data object Clear : AvatarReport
    data class Photo(val url: String) : AvatarReport
}
