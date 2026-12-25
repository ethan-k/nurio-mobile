package com.nurio.host

import android.app.Application
import android.content.Intent
import androidx.core.net.toUri
import dev.hotwire.core.config.Hotwire
import dev.hotwire.core.turbo.visit.VisitProposal
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.config.defaultFragmentDestination
import dev.hotwire.navigation.config.registerFragmentDestinations
import dev.hotwire.navigation.config.registerRouteDecisionHandlers
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import dev.hotwire.navigation.routing.AppNavigationRouteDecisionHandler
import dev.hotwire.navigation.routing.Router

class HostApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        Hotwire.config.applicationUserAgentPrefix = "Nurio Host Android;"
        Hotwire.defaultFragmentDestination = HostFragment::class
        Hotwire.registerFragmentDestinations(HostFragment::class)
        Hotwire.registerRouteDecisionHandlers(HostBoundary, AppNavigationRouteDecisionHandler())
    }
}

private object HostBoundary : Router.RouteDecisionHandler {
    override val name = "host-boundary"

    override fun matches(proposal: VisitProposal, configuration: NavigatorConfiguration) =
        !HostRoute.accepts(proposal.location)

    override fun handle(
        proposal: VisitProposal,
        configuration: NavigatorConfiguration,
        activity: HotwireActivity,
    ): Router.Decision {
        val uri = proposal.location.toUri()
        if (uri.scheme == "https") {
            runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW, uri)) }
        }
        return Router.Decision.CANCEL
    }
}
