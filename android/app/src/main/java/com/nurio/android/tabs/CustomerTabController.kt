package com.nurio.android.tabs

import android.view.View
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.isVisible
import androidx.fragment.app.commitNow
import androidx.lifecycle.Lifecycle
import com.google.android.material.bottomnavigation.BottomNavigationView
import com.nurio.android.MainActivity
import com.nurio.android.R
import com.nurio.android.fragments.WebFragment
import dev.hotwire.navigation.navigator.NavigatorHost

internal class CustomerTabController(
    private val activity: MainActivity,
    private val bar: BottomNavigationView,
    private val tabs: List<CustomerTab>,
    private val store: CustomerTabStore,
    initialTab: CustomerTab,
    private val onTabChanged: () -> Unit,
) {
    private val pages = TabPageState()
    private val fragments = activity.supportFragmentManager
    private val avatar: ProfileTabAvatar?
    private val systemBars = WindowCompat.getInsetsController(activity.window, activity.window.decorView)
    private val originalLightNavigationBar = systemBars.isAppearanceLightNavigationBars
    var selectedTab = initialTab
        private set

    init {
        // The state-list vectors supply their own colors. The photo keeps its pixels.
        bar.itemIconTintList = null
        // Material 1.12 uses the legacy system-window bottom inset, which can
        // include the IME. Keep this bar docked to the navigation-bar inset.
        ViewCompat.setOnApplyWindowInsetsListener(bar) { view, insets ->
            val navigation = insets.getInsets(
                WindowInsetsCompat.Type.navigationBars() or WindowInsetsCompat.Type.displayCutout()
            )
            view.setPadding(navigation.left, view.paddingTop, navigation.right, navigation.bottom)
            insets
        }
        ViewCompat.requestApplyInsets(bar)
        avatar = bar.menu.addTabs()?.let { ProfileTabAvatar(activity, it) }
        bar.menu.findItem(initialTab.itemId).isChecked = true
        mount(initialTab)
        render()
        bar.setOnItemSelectedListener { item ->
            if (fragments.isStateSaved || activity.delegate.currentNavigator?.currentDestination !is WebFragment) {
                return@setOnItemSelectedListener false
            }
            selectedTab = tabs.first { it.itemId == item.itemId }
            mount(selectedTab)
            render()
            onTabChanged()
            true
        }
        bar.setOnItemReselectedListener {
            val navigator = activity.delegate.currentNavigator ?: return@setOnItemReselectedListener
            if (fragments.isStateSaved || navigator.currentDestination !is WebFragment) {
                return@setOnItemReselectedListener
            }
            if (navigator.isAtStartDestination()) {
                val webView = navigator.session.webView
                webView.scrollTo(webView.scrollX, 0)
            } else {
                navigator.clearAll()
            }
        }
    }

    fun report(tab: CustomerTab, report: TabPageReport) {
        pages.update(tab, report)
        report.badges?.let(::showBadges)
        report.tabs?.let(store::save)
        if (tab == selectedTab) render()
    }

    private fun showBadges(badges: TabBadges) {
        showBadge(CustomerTab.CHAT, badges.chat)
        showBadge(CustomerTab.PROFILE, badges.profile)
    }

    private fun showBadge(key: String, count: Int) {
        val tab = tabs.firstOrNull { it.key == key } ?: return
        if (count > 0) {
            bar.getOrCreateBadge(tab.itemId).apply {
                maxCharacterCount = 3
                number = count
                isVisible = true
            }
        } else {
            bar.removeBadge(tab.itemId)
        }
    }

    private fun mount(tab: CustomerTab) {
        activity.delegate.setCurrentNavigator(tab.configuration)
        fragments.commitNow {
            // Let Hotwire handle system Back. Popping directly through the primary
            // NavHost bypasses Hotwire's WebView detach before navigation.
            setPrimaryNavigationFragment(null)
            tabs.forEach { candidate ->
                val existing = fragments.findFragmentById(candidate.hostId)
                if (candidate == tab) {
                    val host = existing ?: NavigatorHost().also { add(candidate.hostId, it) }
                    show(host)
                    setMaxLifecycle(host, Lifecycle.State.RESUMED)
                } else if (existing != null) {
                    hide(existing)
                    setMaxLifecycle(existing, Lifecycle.State.STARTED)
                }
            }
        }
    }

    private fun render() {
        val visible = pages.isVisible(selectedTab)
        bar.isVisible = visible
        systemBars.isAppearanceLightNavigationBars = if (visible) {
            activity.resources.getBoolean(R.bool.tab_light_navigation_bar)
        } else {
            originalLightNavigationBar
        }

        val report = pages.page(selectedTab) ?: return
        when (val image = report.avatar) {
            AvatarReport.Absent -> if (!report.hasNavigation) avatar?.show(null)
            AvatarReport.Clear -> avatar?.show(null)
            is AvatarReport.Photo -> avatar?.show(image.url)
        }
    }

    private fun android.view.Menu.addTabs(): android.view.MenuItem? {
        for (tab in tabs) {
            add(0, tab.itemId, tab.slot, tab.title).apply {
                isCheckable = true
                setContentDescription(tab.title)
                setIcon(tab.icon)
            }
        }
        return tabs.firstOrNull { it.key == CustomerTab.PROFILE }?.let { findItem(it.itemId) }
    }
}
