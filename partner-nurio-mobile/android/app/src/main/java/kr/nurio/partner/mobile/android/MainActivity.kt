package kr.nurio.partner.mobile.android

import android.net.Uri
import android.os.Bundle
import android.view.View
import android.webkit.CookieManager
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.withResumed
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.Navigator
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import java.io.IOException
import java.net.URI
import javax.net.ssl.HttpsURLConnection
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : HotwireActivity() {
    private var pendingReport: String? = null
    private val saveReport =
        registerForActivityResult(ActivityResultContracts.CreateDocument("text/csv")) { document ->
            val url = pendingReport
            pendingReport = null
            if (document != null && url != null && PartnerRoute.report(url)) {
                download(url, document)
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingReport = savedInstanceState?.getString("report")
        setContentView(R.layout.activity_main)
        WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightStatusBars =
            true
        ViewCompat.setOnApplyWindowInsetsListener(findViewById<View>(R.id.safe_area)) { view, insets
            ->
            val edges =
                insets.getInsets(
                    WindowInsetsCompat.Type.systemBars() or
                        WindowInsetsCompat.Type.displayCutout() or
                        WindowInsetsCompat.Type.ime()
                )
            view.setPadding(edges.left, edges.top, edges.right, edges.bottom)
            WindowInsetsCompat.CONSUMED
        }
        findViewById<View>(R.id.scan).setOnClickListener { scan() }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putString("report", pendingReport)
        super.onSaveInstanceState(outState)
    }

    override fun onNavigatorReady(navigator: Navigator) {
        super.onNavigatorReady(navigator)
        navigator.session.webView.setDownloadListener { url, _, _, _, _ -> exportReport(url) }
    }

    override fun navigatorConfigurations() =
        listOf(
            NavigatorConfiguration(
                name = "partner",
                startLocation = PartnerRoute.start,
                navigatorHostId = R.id.nav_host,
            )
        )

    private fun scan() {
        val options =
            GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
        GmsBarcodeScanning.getClient(this, options)
            .startScan()
            .addOnSuccessListener { barcode ->
                val url = barcode.rawValue.orEmpty()
                lifecycleScope.launch {
                    lifecycle.withResumed {
                        if (PartnerRoute.scan(url)) delegate.currentNavigator?.route(url)
                        else message(R.string.invalid_code)
                    }
                }
            }
            .addOnFailureListener { message(R.string.scanner_failed) }
    }

    fun exportReport(url: String) {
        if (pendingReport != null || !PartnerRoute.report(url)) return
        pendingReport = url
        saveReport.launch("nurio-partner.csv")
    }

    private fun download(url: String, document: Uri) {
        val cookies =
            CookieManager.getInstance().getCookie(url) ?: return message(R.string.save_failed)
        lifecycleScope.launch {
            val saved =
                withContext(Dispatchers.IO) {
                    try {
                        val connection = URI(url).toURL().openConnection() as HttpsURLConnection
                        try {
                            connection.instanceFollowRedirects = false
                            connection.useCaches = false
                            connection.connectTimeout = 15000
                            connection.readTimeout = 30000
                            connection.setRequestProperty("Cookie", cookies)
                            if (
                                connection.responseCode != 200 ||
                                    connection.contentType?.substringBefore(';') != "text/csv"
                            ) {
                                return@withContext false
                            }
                            connection.inputStream.use { input ->
                                contentResolver.openOutputStream(document, "wt")?.use { output ->
                                    input.copyTo(output)
                                } != null
                            }
                        } finally {
                            connection.disconnect()
                        }
                    } catch (_: IOException) {
                        false
                    } catch (_: SecurityException) {
                        false
                    }
                }
            message(if (saved) R.string.saved else R.string.save_failed)
        }
    }

    private fun message(label: Int) = Toast.makeText(this, label, Toast.LENGTH_LONG).show()
}
