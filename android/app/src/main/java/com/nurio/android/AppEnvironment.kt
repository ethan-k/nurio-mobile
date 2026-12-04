package com.nurio.android

internal object AppEnvironment {
    fun tabLocation(baseUrl: String, tab: String): String = "${baseUrl.trimEnd('/')}/$tab"
}
