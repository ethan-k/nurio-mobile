package com.nurio.host

import java.net.URI

object HostRoute {
    const val start = "https://nurio.kr/hosts/events"
    private val routes =
        Regex(
            "/(?:en/|ko/)?(?:hosts/(?:dashboard|events(?:/[A-Za-z0-9_-]+)*)" +
                "|events/(?:new|[0-9]+(?:/[A-Za-z0-9_-]+)*)|auth/(?:login|logout)|login|signup|logout)/?"
        )

    fun accepts(location: String): Boolean {
        val uri = runCatching { URI(location) }.getOrNull() ?: return false
        return uri.scheme == "https" &&
            uri.host == "nurio.kr" &&
            uri.userInfo == null &&
            (uri.port == -1 || uri.port == 443) &&
            routes.matches(uri.rawPath)
    }

    fun permitsCamera(origin: String, location: String): Boolean =
        origin.trimEnd('/') == "https://nurio.kr" &&
            accepts(location) &&
            URI(location).rawPath.matches(Regex("/(?:en/|ko/)?events/[0-9]+/attendance/scanner/?"))
}
