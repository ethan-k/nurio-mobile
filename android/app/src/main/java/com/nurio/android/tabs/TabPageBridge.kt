package com.nurio.android.tabs

import android.webkit.JavascriptInterface
import android.webkit.WebView
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import java.net.URI

internal class TabPageBridge(
    private val webView: WebView,
    baseUrl: String,
    private val report: (TabPageReport) -> Unit,
) {
    private val base = URI(baseUrl)
    private val origins = buildSet {
        add("${base.scheme}://${base.rawAuthority}")
        if (base.port == -1 && !base.host.startsWith("www.")) {
            add("${base.scheme}://www.${base.host}")
        }
    }
    private val hasMessageListener = WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)
    private val hasDocumentStart = WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)

    init {
        if (hasMessageListener) {
            WebViewCompat.addWebMessageListener(webView, BRIDGE_NAME, origins) { _, message, _, isMainFrame, _ ->
                if (isMainFrame) message.data?.let(::receive)
            }
        } else {
            webView.addJavascriptInterface(PageChangeSignal(), BRIDGE_NAME)
        }
        if (hasDocumentStart) WebViewCompat.addDocumentStartJavaScript(webView, SCRIPT, origins)
    }

    fun refresh(location: String? = webView.url) {
        if (location == null || location == "about:blank" || location != webView.url) return
        if (isTrusted(location)) {
            // Also installs the script on WebViews without document-start injection.
            webView.evaluateJavascript(SCRIPT, null)
        } else {
            report(TabPageReport.noNavigation)
        }
    }

    private fun receive(message: String) {
        val location = webView.url ?: return
        if (isTrusted(location)) TabPageReport.parseForLocation(message, location)?.let(report)
    }

    private fun isTrusted(location: String?): Boolean {
        val uri = location?.let { runCatching { URI(it) }.getOrNull() } ?: return false
        val authority = uri.rawAuthority ?: return false
        val origin = "${uri.scheme}://$authority"
        return origins.any { it.equals(origin, ignoreCase = true) }
    }

    // Older WebViews can signal a change. Read the payload from the trusted top-level
    // document ourselves, since addJavascriptInterface is also reachable from iframes.
    private inner class PageChangeSignal {
        @JavascriptInterface
        fun pageChanged() {
            webView.post {
                if (isTrusted(webView.url)) {
                    webView.evaluateJavascript(
                        "window.nurioTabPageReport ? window.nurioTabPageReport() : null",
                        ::receive,
                    )
                }
            }
        }
    }

    private companion object {
        const val BRIDGE_NAME = "NurioTabPage"
        const val SCRIPT = """
            (() => {
                if (window !== window.top) return;
                if (window.nurioTabPageReport) {
                    window.nurioReportTabPage();
                    return;
                }

                const selector = 'nav[data-member-navigation="mobile"]';
                const style = document.createElement("style");
                style.textContent = `
                    ${'$'}{selector} { display: none !important; }
                    @media (max-width: 1023px) {
                        body.nurio-native-tab-padding {
                            padding-bottom: 0 !important;
                        }
                        body:has(nav.nurio-mobile-tab-bar[data-member-navigation="mobile"]) {
                            padding-bottom: 0 !important;
                        }
                    }
                `;
                const installStyle = () => {
                    if (!document.documentElement) return false;
                    if (!style.isConnected) document.documentElement.append(style);
                    return true;
                };
                if (!installStyle()) {
                    const observer = new MutationObserver(() => {
                        if (installStyle()) observer.disconnect();
                    });
                    observer.observe(document, { childList: true });
                }

                window.nurioTabPageReport = () => {
                    const nav = document.querySelector(selector);
                    const report = { location: location.href, hasNavigation: Boolean(nav) };
                    if (nav) {
                        report.chatUnreadCount = parseInt(nav.dataset.chatUnreadCount, 10) || 0;
                        report.profileBadgeCount = parseInt(nav.dataset.profileBadgeCount, 10) || 0;
                        report.tabs = Array.from(nav.querySelectorAll('a[data-navigation-key]'), (link) => ({
                            key: link.dataset.navigationKey,
                            path: link.getAttribute("href") || "",
                            title: link.querySelector(".nurio-mobile-tab-label")?.textContent.trim() || "",
                            icon: link.dataset.navigationIcon || link.dataset.navigationKey
                        }));
                        report.avatarURL = null;
                        if (nav.dataset.avatarUrl) {
                            try {
                                report.avatarURL = new URL(nav.dataset.avatarUrl, location.href).href;
                            } catch (_) {}
                        }
                    }
                    return report;
                };
                window.nurioReportTabPage = () => {
                    if (document.readyState === "loading") return;
                    installStyle();
                    if (document.body) {
                        document.body.classList.toggle("nurio-native-tab-padding",
                            Boolean(document.querySelector('nav.nurio-mobile-tab-bar[data-member-navigation="mobile"]')));
                    }
                    const bridge = window.NurioTabPage;
                    if (!bridge) return;
                    if (typeof bridge.postMessage === "function") {
                        bridge.postMessage(JSON.stringify(window.nurioTabPageReport()));
                    } else {
                        bridge.pageChanged();
                    }
                };
                document.addEventListener("DOMContentLoaded", window.nurioReportTabPage);
                document.addEventListener("turbo:load", window.nurioReportTabPage);
                document.addEventListener("turbo:render", window.nurioReportTabPage);
                window.addEventListener("pageshow", window.nurioReportTabPage);
                window.nurioReportTabPage();
            })();
        """
    }
}
