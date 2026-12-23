package kr.nurio.partner.mobile.android

import java.net.URI

object PartnerRoute {
    const val start = "https://partner.nurio.kr/"
    private val token = Regex("token=(?:[a-zA-Z0-9_.=-]|%2[BbFf]|%3[Dd])++")
    private val language = Regex("lang=(ko|en)")

    fun scan(location: String): Boolean {
        if (location.length > 4096 || !accepts(location)) return false
        val uri = URI(location)
        if (uri.rawPath !in listOf("/activate", "/scan") || uri.rawFragment != null) return false
        val fields = uri.rawQuery?.split('&', limit = 3) ?: return false
        return fields.count(token::matches) == 1 &&
            (fields.size == 1 || (fields.size == 2 && fields.any(language::matches)))
    }

    fun accepts(location: String) =
        location.startsWith(start) &&
            runCatching { URI(location).rawAuthority == "partner.nurio.kr" }.getOrDefault(false)

    fun report(location: String) = accepts(location) && URI(location).rawPath == "/report.csv"
}
