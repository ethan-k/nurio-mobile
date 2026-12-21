package kr.nurio.partner.mobile.android

import java.net.URI

object PartnerRoute {
    const val start = "https://partner.nurio.kr/"
    private val qr =
        Regex("https://partner[.]nurio[.]kr/(activate|scan)[?]token=[a-zA-Z0-9_-]{1,4096}")

    fun scan(location: String) = qr.matches(location)

    fun accepts(location: String) =
        location.startsWith(start) &&
            runCatching { URI(location).rawAuthority == "partner.nurio.kr" }.getOrDefault(false)

    fun report(location: String) = accepts(location) && URI(location).rawPath == "/report.csv"
}
