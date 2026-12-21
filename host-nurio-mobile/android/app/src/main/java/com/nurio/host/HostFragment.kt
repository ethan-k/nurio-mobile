package com.nurio.host

import android.Manifest
import android.webkit.PermissionRequest
import androidx.activity.result.contract.ActivityResultContracts
import dev.hotwire.core.turbo.webview.HotwireWebChromeClient
import dev.hotwire.navigation.destinations.HotwireDestinationDeepLink
import dev.hotwire.navigation.fragments.HotwireWebFragment

@HotwireDestinationDeepLink(uri = "hotwire://fragment/web")
class HostFragment : HotwireWebFragment() {
    private var pending: PermissionRequest? = null
    private val camera =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
            val request = pending ?: return@registerForActivityResult
            pending = null
            if (allowed && trusted(request)) {
                request.grant(arrayOf(PermissionRequest.RESOURCE_VIDEO_CAPTURE))
            } else {
                request.deny()
            }
        }

    private fun trusted(request: PermissionRequest) =
        request.resources.contentEquals(arrayOf(PermissionRequest.RESOURCE_VIDEO_CAPTURE)) &&
            HostRoute.permitsCamera(
                request.origin.toString(),
                navigator.session.webView.url.orEmpty(),
            )

    override fun createWebChromeClient() =
        object : HotwireWebChromeClient(navigator.session) {
            override fun onPermissionRequest(request: PermissionRequest) {
                if (pending != null || !trusted(request)) return request.deny()
                pending = request
                camera.launch(Manifest.permission.CAMERA)
            }

            override fun onPermissionRequestCanceled(request: PermissionRequest) {
                if (pending === request) pending = null
            }
        }

    override fun onDestroyView() {
        pending?.deny()
        pending = null
        super.onDestroyView()
    }
}
