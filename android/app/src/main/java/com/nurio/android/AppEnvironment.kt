package com.nurio.android

internal object AppEnvironment {
    fun tabLocation(baseUrl: String, path: String): String = "${baseUrl.trimEnd('/')}$path"
}
