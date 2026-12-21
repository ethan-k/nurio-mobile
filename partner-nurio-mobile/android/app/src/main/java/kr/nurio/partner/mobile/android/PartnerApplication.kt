package kr.nurio.partner.mobile.android

import android.app.Application
import dev.hotwire.core.config.Hotwire
import dev.hotwire.core.turbo.visit.VisitProposal
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.config.defaultFragmentDestination
import dev.hotwire.navigation.config.registerFragmentDestinations
import dev.hotwire.navigation.config.registerRouteDecisionHandlers
import dev.hotwire.navigation.destinations.HotwireDestinationDeepLink
import dev.hotwire.navigation.fragments.HotwireWebFragment
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import dev.hotwire.navigation.routing.AppNavigationRouteDecisionHandler
import dev.hotwire.navigation.routing.Router

class PartnerApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        Hotwire.config.applicationUserAgentPrefix = "Nurio Partner Android;"
        Hotwire.defaultFragmentDestination = PartnerFragment::class
        Hotwire.registerFragmentDestinations(PartnerFragment::class)
        Hotwire.registerRouteDecisionHandlers(PartnerBoundary, AppNavigationRouteDecisionHandler())
    }
}

@HotwireDestinationDeepLink(uri = "hotwire://fragment/web")
class PartnerFragment : HotwireWebFragment()

private object PartnerBoundary : Router.RouteDecisionHandler {
    override val name = "partner-boundary"

    override fun matches(proposal: VisitProposal, configuration: NavigatorConfiguration) =
        !PartnerRoute.accepts(proposal.location) || PartnerRoute.report(proposal.location)

    override fun handle(
        proposal: VisitProposal,
        configuration: NavigatorConfiguration,
        activity: HotwireActivity,
    ): Router.Decision {
        if (PartnerRoute.report(proposal.location)) {
            (activity as MainActivity).exportReport(proposal.location)
        }
        return Router.Decision.CANCEL
    }
}
