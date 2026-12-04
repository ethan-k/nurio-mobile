package com.nurio.android.webview

import android.os.Build
import android.util.Log
import android.view.View
import android.webkit.WebView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.isVisible

/**
 * Android WebView reports `env(safe-area-inset-*)` as 0 on an edge-to-edge activity unless both
 * the WebView is Chromium 140+ and the device runs Android 15+ (older Android, e.g. Android 10 on
 * a Mi 8 Lite, stays at 0 even with an up-to-date WebView), so web content slides under the
 * status and navigation bars. In those cases pad the content view by the system-bar insets
 * natively, so the page sits between the bars. The insets are consumed, so the WebView never
 * double-pads through `env()`.
 */
object LegacyWebViewInsets {
    private const val TAG = "LegacyWebViewInsets"
    private const val FIRST_SAFE_AREA_AWARE_MAJOR = 140
    private const val FIRST_SAFE_AREA_AWARE_SDK = Build.VERSION_CODES.VANILLA_ICE_CREAM

    fun needsNativeSystemBarPadding(sdkInt: Int, webViewVersionName: String?): Boolean {
        if (sdkInt < FIRST_SAFE_AREA_AWARE_SDK) return true
        val major = webViewVersionName?.substringBefore('.')?.toIntOrNull() ?: return false
        return major < FIRST_SAFE_AREA_AWARE_MAJOR
    }

    fun applyIfNeeded(content: View, webContent: View, bottomBar: View) {
        val versionName = WebView.getCurrentWebViewPackage()?.versionName
        if (!needsNativeSystemBarPadding(Build.VERSION.SDK_INT, versionName)) return

        Log.i(TAG, "Android ${Build.VERSION.SDK_INT} / WebView $versionName lacks safe-area insets; padding system bars natively")
        var latestInsets: WindowInsetsCompat? = null

        fun padWebContent(insets: WindowInsetsCompat) {
            val bars = insets.getInsets(
                WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout(),
            )
            val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
            // The visible bar already occupies the navigation inset. When hidden,
            // the WebView extends to the window edge and owns that inset again.
            val bottom = if (bottomBar.isVisible) ime.bottom - bottomBar.height else maxOf(bars.bottom, ime.bottom)
            webContent.setPadding(bars.left, bars.top, bars.right, bottom.coerceAtLeast(0))
        }

        ViewCompat.setOnApplyWindowInsetsListener(content) { _, insets ->
            latestInsets = insets
            padWebContent(insets)
            insets
        }
        // Material's bar is the first sibling, so it receives insets before the
        // WebView container consumes them, including on Android 10 and earlier.
        ViewCompat.setOnApplyWindowInsetsListener(webContent) { _, _ -> WindowInsetsCompat.CONSUMED }
        bottomBar.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            latestInsets?.let(::padWebContent)
        }
        webContent.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            latestInsets?.let(::padWebContent)
        }
    }
}
