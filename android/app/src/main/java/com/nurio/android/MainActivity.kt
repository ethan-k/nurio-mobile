package com.nurio.android

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.view.View
import android.webkit.WebView
import java.util.UUID
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.net.toUri
import androidx.core.os.ConfigurationCompat
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentManager
import androidx.lifecycle.Lifecycle
import com.nurio.android.routing.CustomerScopePolicy
import com.nurio.android.camera.CameraPermissionHost
import com.nurio.android.capture.CapturePermissionRequestAction
import com.nurio.android.capture.CapturePermissionRequestState
import com.nurio.android.localization.LocaleCookieBootstrapper
import com.nurio.android.microphone.MicPermissionHost
import com.nurio.android.notifications.NotificationPermissionRequester
import com.nurio.android.notifications.NotificationPermissionState
import com.nurio.android.notifications.NotificationRoute
import com.nurio.android.notifications.VisibleWebLocation
import com.nurio.android.payments.PaymentCrashTelemetry
import com.nurio.android.payments.PaymentFailureKind
import com.nurio.android.payments.PaymentRecovery
import com.nurio.android.payments.PaymentRecoveryHost
import com.nurio.android.payments.PendingPaymentRecovery
import com.nurio.android.startup.MainActivityStartupCoordinator
import com.nurio.android.fragments.WebFragment
import com.nurio.android.tabs.CustomerTab
import com.nurio.android.tabs.CustomerTabController
import com.nurio.android.tabs.CustomerTabStore
import com.nurio.android.tabs.TabPageReport
import com.nurio.android.webview.LegacyWebViewInsets
import com.nurio.android.webview.PaymentPopupWindow
import com.nurio.android.webview.PaymentNavigation
import com.google.android.material.bottomnavigation.BottomNavigationView
import com.google.android.material.snackbar.Snackbar
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.Navigator

class MainActivity :
    HotwireActivity(),
    PaymentRecoveryHost,
    NotificationPermissionRequester,
    MicPermissionHost,
    CameraPermissionHost {
    private val pendingNotificationPermissionCallbacks = mutableListOf<() -> Unit>()
    private val microphonePermissionRequestState = CapturePermissionRequestState()
    private val cameraPermissionRequestState = CapturePermissionRequestState()
    private var microphoneSettingsDialog: AlertDialog? = null
    private var cameraSettingsDialog: AlertDialog? = null
    private val microphonePermissionLauncher = registerCapturePermission(
        Manifest.permission.RECORD_AUDIO,
        microphonePermissionRequestState,
        ::showMicrophoneSettingsDialog
    )
    private val cameraPermissionLauncher = registerCapturePermission(
        Manifest.permission.CAMERA,
        cameraPermissionRequestState,
        ::showCameraSettingsDialog
    )

    private lateinit var startupCoordinator: MainActivityStartupCoordinator
    private var tabs: CustomerTabController? = null
    private val tabStore by lazy { CustomerTabStore(this) }
    private lateinit var tabList: List<CustomerTab>
    private var hasResumedOnce = false
    private val navigationHandler = Handler(Looper.getMainLooper())
    private val navigationLifecycleCallbacks = object : FragmentManager.FragmentLifecycleCallbacks() {
        override fun onFragmentResumed(fragmentManager: FragmentManager, fragment: Fragment) {
            // A restored NavHost can already have its destination attached.
            if (delegate.currentNavigator != null) startupCoordinator.onNavigatorReady()
            startupCoordinator.onDestinationStateChanged()
            publishVisibleLocation()
        }
    }
    private val paymentRecoveryHandler = Handler(Looper.getMainLooper())
    private var paymentReturnPrompt: Snackbar? = null
    private val paymentRecoveryRunnable = Runnable {
        if (PaymentRecovery.hasPendingExternalAppHandoff()) showPaymentReturnPrompt()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        enableEdgeToEdge()
        // Restored screens belong to the tabs they were opened in, even if a newer list was saved since.
        // Set before super.onCreate, which restores the navigator hosts. State without a tab list
        // comes from an older app version with other host IDs, so that one starts fresh.
        val restoredTabs = CustomerTab.decode(savedInstanceState?.getString(TAB_LIST_KEY))
        tabList = restoredTabs ?: tabStore.load()
        super.onCreate(savedInstanceState.takeIf { restoredTabs != null })

        startupCoordinator = MainActivityStartupCoordinator(
            bootstrapLocale = {
                LocaleCookieBootstrapper().bootstrap(
                    baseUrl = BuildConfig.BASE_URL,
                    languageIdentifiers = configuredLanguageTags(),
                )
            },
            initializeNavigator = {
                setContentView(R.layout.activity_main)
                val bar = findViewById<BottomNavigationView>(R.id.customer_tabs)
                LegacyWebViewInsets.applyIfNeeded(
                    content = findViewById(R.id.main_container),
                    webContent = findViewById(R.id.tab_content),
                    bottomBar = bar,
                )
                val initialTab = tabList.firstOrNull {
                    it.key == savedInstanceState?.getString(SELECTED_TAB_KEY)
                } ?: tabList.first()
                tabs = CustomerTabController(this, bar, tabList, tabStore, initialTab) {
                    startupCoordinator.onDestinationStateChanged()
                    publishVisibleLocation()
                }
            },
            route = { url -> delegate.currentNavigator?.route(url) },
            logFailure = { exception ->
                Log.w(TAG, "Unable to initialize the UI locale", exception)
            },
            isDestinationReady = ::isNavigationDestinationReady,
            postNavigation = { action -> navigationHandler.post { action() } },
        )
        supportFragmentManager.registerFragmentLifecycleCallbacks(navigationLifecycleCallbacks, true)
        startupCoordinator.start()

        handleLaunchIntent(intent)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putString(SELECTED_TAB_KEY, tabs?.selectedTab?.key)
        outState.putString(TAB_LIST_KEY, CustomerTab.encode(tabList))
        super.onSaveInstanceState(outState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleLaunchIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        // The launch resume is not a return to the foreground; every later one is.
        if (hasResumedOnce) dispatchAppResumed() else hasResumedOnce = true
        if (!PaymentRecovery.hasPendingExternalAppHandoff()) return

        paymentRecoveryHandler.removeCallbacks(paymentRecoveryRunnable)
        paymentRecoveryHandler.postDelayed(paymentRecoveryRunnable, PAYMENT_RETURN_GRACE_PERIOD_MILLIS)
    }

    // Some WebView builds do not fire `visibilitychange` reliably on return, so chat
    // listens for this event to re-sync anything it missed while in the background.
    private fun dispatchAppResumed() {
        val webView = delegate.currentNavigator?.session?.webView ?: return
        webView.evaluateJavascript(APP_RESUMED_SCRIPT, null)
    }

    override fun onPostResume() {
        super.onPostResume()
        startupCoordinator.onHostResumed()
        publishVisibleLocation()
    }

    private fun publishVisibleLocation() {
        VisibleWebLocation.current = delegate.currentNavigator?.location
    }

    override fun onPause() {
        VisibleWebLocation.current = null
        paymentRecoveryHandler.removeCallbacks(paymentRecoveryRunnable)
        dismissPaymentReturnPrompt()
        startupCoordinator.onHostPaused()
        super.onPause()
    }

    override fun onDestroy() {
        startupCoordinator.onHostDestroyed()
        navigationHandler.removeCallbacksAndMessages(null)
        supportFragmentManager.unregisterFragmentLifecycleCallbacks(navigationLifecycleCallbacks)
        paymentRecoveryHandler.removeCallbacks(paymentRecoveryRunnable)
        microphonePermissionRequestState.cancel()
        microphoneSettingsDialog?.dismiss()
        microphoneSettingsDialog = null
        cameraPermissionRequestState.cancel()
        cameraSettingsDialog?.dismiss()
        cameraSettingsDialog = null
        super.onDestroy()
    }

    override fun onExternalPaymentLaunchFailed() {
        paymentRecoveryHandler.removeCallbacks(paymentRecoveryRunnable)
        val recovery = PaymentRecovery.takeLaunchFailureRecovery()
        showPaymentMessage(R.string.payment_app_launch_failed, Snackbar.LENGTH_INDEFINITE)
        if (recovery != null) {
            routePaymentResult(buildPaymentRecoveryUrl(recovery))
        }
    }

    override fun onPaymentPopupDismissed() {
        paymentRecoveryHandler.removeCallbacks(paymentRecoveryRunnable)
        val recovery = PaymentRecovery.takeLaunchFailureRecovery() ?: return
        showPaymentMessage(R.string.payment_status_checking, Snackbar.LENGTH_LONG)
        routePaymentResult(buildPaymentRecoveryUrl(recovery))
    }

    override fun onNavigatorReady(navigator: Navigator) {
        super.onNavigatorReady(navigator)
        if (::startupCoordinator.isInitialized) startupCoordinator.onNavigatorReady()
    }

    override fun navigatorConfigurations() = tabList.map { it.configuration }

    internal fun onTabPageReported(webView: WebView, report: TabPageReport) {
        val controller = tabs ?: return
        val tab = tabList.firstOrNull {
            val navigator = delegate.findNavigatorHost(it.hostId)?.navigator ?: return@firstOrNull false
            val destination = navigator.currentDestination as? WebFragment ?: return@firstOrNull false
            val session = navigator.session
            session.webView === webView && session.currentVisit?.location == destination.location
        } ?: return
        controller.report(tab, report)
    }

    private fun handleLaunchIntent(intent: Intent?) {
        handleAuthCallbackIntent(intent) ||
            handlePaymentCallbackIntent(intent) ||
            handleAppOpenIntent(intent) ||
            handleWebLinkIntent(intent) ||
            handleNotificationIntent(intent)
    }

    private fun handleAuthCallbackIntent(intent: Intent?): Boolean {
        val authUrl = intent?.data
            ?.takeIf { it.scheme == "nurio" && it.host == "auth-callback" }
            ?.let(::buildTokenAuthUrl)
            ?: return false

        routeWhenReady(authUrl)
        return true
    }

    private fun handlePaymentCallbackIntent(intent: Intent?): Boolean {
        val callbackUri = intent?.data
            ?.takeIf(PaymentNavigation::isPaymentCompleteUrl)
            ?: return false

        onPaymentReturn(callbackUri)
        return true
    }

    override fun onPaymentReturn(uri: Uri) {
        val callbackUri = uri
        val paymentId = callbackUri.getQueryParameter("paymentId")
            ?: callbackUri.getQueryParameter("payment_id")
        paymentRecoveryHandler.removeCallbacks(paymentRecoveryRunnable)
        val recovery = PaymentRecovery.resolveCallback(paymentId)
        val resolvedPaymentId = recovery?.paymentId ?: paymentId
        PaymentCrashTelemetry.markCallbackReceived(resolvedPaymentId)
        if (resolvedPaymentId.isNullOrBlank()) {
            PaymentCrashTelemetry.reportTechnicalFailure(PaymentFailureKind.MALFORMED_CALLBACK)
        }

        val completeUrl = buildPaymentCompleteUrl(callbackUri, recovery)

        routePaymentResult(completeUrl)
    }

    private fun routePaymentResult(url: String) {
        dismissPaymentReturnPrompt()
        PaymentPopupWindow.closeAll(this)
        routeWhenReady(url)
    }

    private fun showPaymentReturnPrompt() {
        // Returning from authentication is not payment completion. The original
        // gateway must remain alive to approve the payment and deliver its result.
        // Replacing it after a timer can strand an authorized payment in READY.
        val container = PaymentPopupWindow.contentView(this)
            ?: findViewById<View>(R.id.main_container)
            ?: return
        dismissPaymentReturnPrompt()
        paymentReturnPrompt = Snackbar.make(container, R.string.payment_result_pending, Snackbar.LENGTH_INDEFINITE)
            .setAction(R.string.payment_check_status) {
                val recovery = PaymentRecovery.takeExternalAppReturnRecovery() ?: return@setAction
                routePaymentResult(buildPaymentRecoveryUrl(recovery))
                showPaymentMessage(R.string.payment_status_checking, Snackbar.LENGTH_LONG)
            }
            .also { it.show() }
    }

    private fun dismissPaymentReturnPrompt() {
        paymentReturnPrompt?.dismiss()
        paymentReturnPrompt = null
    }

    private fun handleAppOpenIntent(intent: Intent?): Boolean {
        val uri = intent?.data
            ?.takeIf { it.scheme == "nurio" && it.host == "open" }
            ?: return false

        val routeUrl = uri.getQueryParameter("url")
            ?.takeIf { it.isNotBlank() }
            ?.let { Uri.parse(it) }
            ?.takeIf(::isCustomerWebUri)
            ?.let(::normalizeAppUri)
            ?.toString()
            ?: "${BuildConfig.BASE_URL}/events"

        routeWhenReady(routeUrl)
        return true
    }

    private fun handleWebLinkIntent(intent: Intent?): Boolean {
        val routeUrl = intent?.data
            ?.takeIf(::isCustomerWebUri)
            ?.let(::normalizeAppUri)
            ?.toString()
            ?: return false

        routeWhenReady(routeUrl)
        return true
    }

    private fun handleNotificationIntent(intent: Intent?): Boolean {
        val path = intent?.getStringExtra("path")?.takeIf { it.isNotBlank() } ?: return false
        val destination = NotificationRoute.destination(path, BuildConfig.BASE_URL)
            ?: "${BuildConfig.BASE_URL.trimEnd('/')}/events"
        val refreshToken = intent.getStringExtra(EXTRA_NOTIFICATION_ID)
            ?.takeIf { it.isNotBlank() }
            ?: intent.getStringExtra("google.message_id")?.takeIf { it.isNotBlank() }
            ?: UUID.randomUUID().toString()

        // A unique query plus the bundled path rule bypasses back-stack snapshot restoration.
        routeWhenReady(NotificationRoute.refreshingDestination(destination, refreshToken))
        return true
    }

    private fun routeWhenReady(url: String) {
        startupCoordinator.routeWhenReady(url)
    }

    private fun isNavigationDestinationReady(): Boolean {
        if (isFinishing || isDestroyed || supportFragmentManager.isStateSaved) return false

        val navigator = delegate.currentNavigator ?: return false
        if (navigator.host.childFragmentManager.isStateSaved) return false

        val destination = navigator.currentDestination as? Fragment ?: return false
        if (!destination.isAdded || destination.parentFragmentManager.isStateSaved) return false

        // Activity.onPostResume can precede the destination's creation. The
        // destination view's own lifecycle is the readiness boundary we need.
        return destination.viewLifecycleOwnerLiveData.value?.lifecycle
            ?.currentState?.isAtLeast(Lifecycle.State.RESUMED) == true
    }

    private fun configuredLanguageTags(): List<String> {
        val locales = ConfigurationCompat.getLocales(resources.configuration)
        return (0 until locales.size()).mapNotNull { index ->
            locales[index]?.toLanguageTag()
        }
    }

    private fun buildTokenAuthUrl(callbackUri: Uri): String? {
        val token = callbackUri.getQueryParameter("token") ?: return null
        val state = callbackUri.getQueryParameter("state") ?: return null

        return Uri.parse("${BuildConfig.BASE_URL}/auth/native/token_auth")
            .buildUpon()
            .appendQueryParameter("token", token)
            .appendQueryParameter("state", state)
            .build()
            .toString()
    }

    private fun buildPaymentCompleteUrl(
        callbackUri: Uri,
        recovery: PendingPaymentRecovery?,
    ): String {
        val camelCasePaymentId = callbackUri.getQueryParameter("paymentId")
            ?.takeIf { it.isNotBlank() }
        val paymentId = recovery?.paymentId
            ?: camelCasePaymentId
            ?: callbackUri.getQueryParameter("payment_id")?.takeIf { it.isNotBlank() }

        // A payment-complete callback with no payment id means the gateway
        // returned without a payment (e.g. the user backed out). Send the user
        // to their tickets instead of dropping the deep link.
        if (paymentId.isNullOrBlank()) {
            return "${BuildConfig.BASE_URL.trimEnd('/')}/settings/tickets"
        }

        val builder = Uri.parse("${BuildConfig.BASE_URL.trimEnd('/')}/payments/portone/complete").buildUpon()
        callbackUri.queryParameterNames.forEach { name ->
            if (name == "paymentId" && camelCasePaymentId == null) return@forEach

            callbackUri.getQueryParameters(name).forEach { value ->
                builder.appendQueryParameter(name, value)
            }
        }

        if (camelCasePaymentId == null) {
            builder.appendQueryParameter("paymentId", paymentId)
        }
        if (callbackUri.getQueryParameter("redirect_uri").isNullOrBlank() && recovery?.eventPath != null) {
            builder.appendQueryParameter("redirect_uri", recovery.eventPath)
        }

        return builder.build().toString()
    }

    private fun buildPaymentRecoveryUrl(recovery: PendingPaymentRecovery): String {
        return Uri.parse("${BuildConfig.BASE_URL.trimEnd('/')}/payments/portone/complete")
            .buildUpon()
            .appendQueryParameter("paymentId", recovery.paymentId)
            .appendQueryParameter("native_recovery", "1")
            .apply {
                recovery.eventPath?.let { appendQueryParameter("redirect_uri", it) }
            }
            .build()
            .toString()
    }

    private fun showPaymentMessage(messageResId: Int, duration: Int) {
        val container = findViewById<View>(R.id.main_container) ?: return
        Snackbar.make(container, messageResId, duration)
            .setAction(R.string.dismiss) {}
            .show()
    }

    private fun isCustomerWebUri(uri: Uri): Boolean {
        val scheme = uri.scheme?.lowercase()
        if (scheme != "http" && scheme != "https") return false

        val baseHost = Uri.parse(BuildConfig.BASE_URL).host?.lowercase() ?: return false
        val host = uri.host?.lowercase() ?: return false
        if (host != baseHost && host != "www.$baseHost") return false

        return !CustomerScopePolicy.isBlockedPath(uri.path.orEmpty())
    }

    private fun normalizeAppUri(uri: Uri): Uri {
        val baseUri = Uri.parse(BuildConfig.BASE_URL)
        val baseHost = baseUri.host?.lowercase()
        val host = uri.host?.lowercase()

        return if (baseHost != null && host == "www.$baseHost") {
            uri.buildUpon()
                .scheme(baseUri.scheme)
                .authority(baseUri.authority)
                .build()
        } else {
            uri
        }
    }

    override fun requestMicrophonePermission(callback: (Boolean) -> Unit) {
        requestCapturePermission(
            Manifest.permission.RECORD_AUDIO,
            microphonePermissionRequestState,
            microphonePermissionLauncher,
            callback
        )
    }

    override fun requestCameraPermission(callback: (Boolean) -> Unit) {
        requestCapturePermission(
            Manifest.permission.CAMERA,
            cameraPermissionRequestState,
            cameraPermissionLauncher,
            callback
        )
    }

    private fun requestCapturePermission(
        permission: String,
        requestState: CapturePermissionRequestState,
        launcher: ActivityResultLauncher<String>,
        callback: (Boolean) -> Unit
    ) {
        val permissionGranted =
            ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED

        when (requestState.request(permissionGranted, callback)) {
            CapturePermissionRequestAction.LAUNCH_RUNTIME_REQUEST -> launcher.launch(permission)
            CapturePermissionRequestAction.COMPLETE_GRANTED,
            CapturePermissionRequestAction.AWAIT_RUNTIME_RESULT -> Unit
        }
    }

    private fun registerCapturePermission(
        permission: String,
        requestState: CapturePermissionRequestState,
        showSettingsRecovery: () -> Unit
    ) = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        val result = requestState.complete(
            granted = granted,
            shouldShowRequestPermissionRationale = !granted &&
                ActivityCompat.shouldShowRequestPermissionRationale(this, permission)
        ) ?: return@registerForActivityResult

        if (result.showSettingsRecovery) {
            showSettingsRecovery()
        }
    }

    private fun showMicrophoneSettingsDialog() {
        if (isFinishing || isDestroyed || microphoneSettingsDialog?.isShowing == true) return

        microphoneSettingsDialog = showCaptureSettingsDialog(
            R.string.microphone_permission_settings_title,
            R.string.microphone_permission_settings_message
        ) { microphoneSettingsDialog = null }
    }

    private fun showCameraSettingsDialog() {
        if (isFinishing || isDestroyed || cameraSettingsDialog?.isShowing == true) return

        cameraSettingsDialog = showCaptureSettingsDialog(
            R.string.camera_permission_settings_title,
            R.string.camera_permission_settings_message
        ) { cameraSettingsDialog = null }
    }

    private fun showCaptureSettingsDialog(
        title: Int,
        message: Int,
        onDismiss: () -> Unit
    ): AlertDialog = AlertDialog.Builder(this)
        .setTitle(title)
        .setMessage(message)
        .setNegativeButton(R.string.microphone_permission_settings_cancel, null)
        .setPositiveButton(R.string.microphone_permission_settings_open) { _, _ ->
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    "package:$packageName".toUri()
                )
            )
        }
        .setOnDismissListener { onDismiss() }
        .show()

    override fun requestNotificationPermission(onResolved: () -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            onResolved()
            return
        }
        pendingNotificationPermissionCallbacks.add(onResolved)
        requestNotificationPermissionIfNeeded()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != NOTIFICATION_PERMISSION_REQUEST_CODE) return

        if (grantResults.isNotEmpty()) {
            NotificationPermissionState.markRequested(this)
        }
        val callbacks = pendingNotificationPermissionCallbacks.toList()
        pendingNotificationPermissionCallbacks.clear()
        callbacks.forEach { it() }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return

        if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST_CODE
        )
    }

    companion object {
        const val EXTRA_NOTIFICATION_ID = "notification_id"
        const val APP_RESUMED_SCRIPT = "window.dispatchEvent(new Event(\"nurio:app-resumed\"))"

        private const val SELECTED_TAB_KEY = "selected_customer_tab"
        private const val TAB_LIST_KEY = "tab_list"
        private const val TAG = "MainActivity"
        private const val NOTIFICATION_PERMISSION_REQUEST_CODE = 1001
        private const val PAYMENT_RETURN_GRACE_PERIOD_MILLIS = 2_000L
    }
}
