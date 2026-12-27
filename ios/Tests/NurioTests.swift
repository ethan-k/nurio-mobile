import XCTest
import MapKit
import HotwireNative
import WebKit
import SwiftUI
@testable import Nurio

final class NurioTests: XCTestCase {
    func testVenueMapRejectsInvalidPinsAndStartsInTheSelectedRegion() throws {
        let request = try JSONDecoder().decode(VenueMapRequest.self, from: Data(
            #"{"region":"seoul","latitude":91,"longitude":127,"language":"ko","name":"Cafe"}"#.utf8))
        XCTAssertNil(request.pin)
        XCTAssertEqual(request.center.latitude, 37.5665, accuracy: 0.001)
    }

    func testSavedVenuePinTakesPrecedenceOverTheDefaultCity() throws {
        let request = try JSONDecoder().decode(VenueMapRequest.self, from: Data(
            #"{"latitude":36.351,"longitude":127.389,"language":"en","name":"Cafe"}"#.utf8))
        XCTAssertEqual(request.pin?.latitude, 36.351)
        XCTAssertEqual(request.center.longitude, 127.389)
    }

    @MainActor
    func testVenueMapKeepsItsContentInsidePortraitAndLandscapeInsets() throws {
        let request = try JSONDecoder().decode(VenueMapRequest.self, from: Data(
            #"{"latitude":36.351,"longitude":127.389,"language":"en","name":"Cafe"}"#.utf8))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 844, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        for picking in [true, false] {
            let controller = VenueMapController(request: request, picking: picking) { _ in }
            host.addChild(controller)
            let view = try XCTUnwrap(controller.view)
            host.view.addSubview(view)
            controller.didMove(toParent: host)
            controller.additionalSafeAreaInsets = UIEdgeInsets(top: 44, left: 24, bottom: 34, right: 24)
            let stack = try XCTUnwrap(view.subviews.compactMap { $0 as? UIStackView }.first)
            let map = try XCTUnwrap(stack.arrangedSubviews.compactMap { $0 as? MKMapView }.first)
            XCTAssertEqual(map.annotations.count, 1)
            XCTAssertEqual(controller.navigationItem.rightBarButtonItem != nil, picking)
            XCTAssertEqual(stack.arrangedSubviews.contains { $0 is UISearchBar }, picking)
            for size in [CGSize(width: 390, height: 844), CGSize(width: 844, height: 390)] {
                view.frame = CGRect(origin: .zero, size: size)
                window.layoutIfNeeded()
                view.setNeedsLayout()
                view.layoutIfNeeded()
                XCTAssertGreaterThan(view.safeAreaInsets.bottom, 0)
                XCTAssertGreaterThan(map.bounds.height, 0)
                XCTAssertTrue(view.safeAreaLayoutGuide.layoutFrame.contains(stack.frame))
            }
        }
    }

    func testLocalePathStripsOnlyTheFirstLocaleSegment() {
        let cases = [
            ("/ko/events", "/events"),
            ("/en", "/"),
            ("/ko/", "/"),
            ("/KO/events", "/events"),
            ("/korean-program", "/korean-program"),
            ("/kor/x", "/kor/x"),
            ("/english", "/english"),
            ("/events/ko", "/events/ko"),
            ("/ko-kr/x", "/ko-kr/x"),
            ("/Ko/x", "/Ko/x"),
            ("/ko/en/x", "/en/x"),
            ("/en?next=/ko#top", "/?next=/ko#top"),
            ("/KO/events?lang=en#top", "/events?lang=en#top"),
            ("/ko//x", "/x"),
            ("/ko///x?next=//y#//top", "/x?next=//y#//top"),
            ("//admin", "//admin"),
            ("/events", "/events"),
            ("", ""),
        ]
        for (path, expected) in cases {
            XCTAssertEqual(LocalePath.stripLocalePrefix(path), expected, path)
        }
    }

    func testLocalePrefixPreservesScopePolicy() {
        let baseURL = URL(string: "https://nurio.kr")!
        for path in ["/ko/admin", "/ko//admin", "/en/admin/x", "/ko/tutoring"] {
            XCTAssertTrue(CustomerScopePolicy.isBlocked(URL(string: path, relativeTo: baseURL)!.absoluteURL, appHost: baseURL.host), path)
        }
        XCTAssertFalse(CustomerScopePolicy.isBlocked(baseURL.appendingPathComponent("ko/events"), appHost: baseURL.host))
    }

    func testLocalePrefixesPreserveBundledPathConfigurationProperties() throws {
        let asset = try XCTUnwrap(
            Bundle(for: AppDelegate.self).url(forResource: AppEnvironment.pathConfigurationResourceName, withExtension: "json")
        )
        let configuration = PathConfiguration(sources: [.file(asset)])
        let paths = [
            "/orders/new",
            "/orders/new?event_id=12",
            "/orders/12/payment_summary",
            "/pass_packages/4/purchase",
            "/pass_packages/4/payment_summary",
            "/chat?lang=ko",
            "/events/12/chat",
            "/friendships/12/chat",
            "/clubs/seoul/chat",
            "/clubs/seoul/plans/9/chat",
            "/korean-program/cohorts/3/chat",
            "/events/12/participant_summary/play",
            "/events/12/participant_summary/play/taboo_duel?lang=ko",
            "/new",
            "/edit",
            "/settings",
        ]
        let data = try Data(contentsOf: asset)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let rules = try XCTUnwrap(json["rules"] as? [[String: Any]])
        for pattern in rules.flatMap({ $0["patterns"] as? [String] ?? [] }) where pattern.hasPrefix("^") {
            let regex = try NSRegularExpression(pattern: pattern)
            func matches(_ path: String) -> Bool {
                regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) != nil
            }
            let samples = paths.filter(matches)
            XCTAssertFalse(samples.isEmpty, "Missing sample for \(pattern)")
            for sample in samples {
                for locale in ["en", "ko", "KO"] {
                    XCTAssertTrue(matches("/\(locale)\(sample)"), pattern)
                }
            }
        }
        for path in paths {
            let expected = configuration.properties(for: path)
            for locale in ["en", "ko", "KO"] {
                let prefixed = "/\(locale)\(path)"
                XCTAssertEqual(configuration.properties(for: prefixed), expected, prefixed)
            }
        }
    }

    @MainActor
    func testHotwireAdvertisesLocalePathSupport() {
        let prefix = Hotwire.config.applicationUserAgentPrefix
        XCTAssertTrue(prefix?.contains("NurioLocalePaths/1;") == true)
    }

    func testLocalePrefixedPushRoutesToTheSameScreen() {
        let baseURL = URL(string: "https://nurio.kr")!
        let visible = baseURL.appendingPathComponent("events/12/chat")
        let push = ["path": "/ko/events/12/chat?lang=en#latest"]
        XCTAssertTrue(PushNotificationRoute.isShowing(push, visibleURL: visible, baseURL: baseURL))
        XCTAssertEqual(
            PushNotificationRoute.destinationURL(from: push, baseURL: baseURL)?.absoluteString,
            "https://nurio.kr/ko/events/12/chat?lang=en#latest"
        )
        XCTAssertNil(PushNotificationRoute.destinationURL(from: ["path": "/ko/admin"], baseURL: baseURL))
        XCTAssertNil(PushNotificationRoute.destinationURL(from: ["path": "/ko//admin"], baseURL: baseURL))
    }


    @MainActor
    func testWebViewPlaysVideoInlineSoTheQRScannerPreviewStaysOnThePage() {
        let webView = AppDelegate.makeWebView(configuration: WKWebViewConfiguration())

        XCTAssertTrue(webView.configuration.allowsInlineMediaPlayback)
    }

    func testAppBundleEmbedsConfiguredServerURL() throws {
        let value = try XCTUnwrap(Bundle(for: AppDelegate.self).object(forInfoDictionaryKey: "NurioBaseURL") as? String)
        XCTAssertNotNil(AppEnvironment.resolveBaseURL(configuredValue: value, overrideValue: nil))
        XCTAssertFalse(value.contains("$("))
    }

    func testConfiguredServerIsUsedWithoutLaunchOverride() {
        XCTAssertEqual(
            AppEnvironment.resolveBaseURL(configuredValue: "http://localhost:3000", overrideValue: nil)?.absoluteString,
            "http://localhost:3000"
        )
    }

    func testInvalidServerConfigurationIsRejected() {
        for value in [nil, "", "$(NURIO_BASE_URL)", "/events", "ftp://nurio.kr", "https://user:pass@nurio.kr", "https://nurio.kr?token=value"] {
            XCTAssertNil(AppEnvironment.resolveBaseURL(configuredValue: value, overrideValue: nil))
        }
    }

    func testInvalidLaunchOverrideFallsBackToConfiguredServer() {
        XCTAssertEqual(
            AppEnvironment.resolveBaseURL(configuredValue: "https://nurio.kr", overrideValue: "file:///tmp/local")?.absoluteString,
            "https://nurio.kr"
        )
    }

    func testLaunchOverrideOnlyAppliesInDebugBuilds() {
        let url = AppEnvironment.resolveBaseURL(configuredValue: "https://nurio.kr", overrideValue: "http://localhost:3000")
#if DEBUG
        XCTAssertEqual(url?.absoluteString, "http://localhost:3000")
#else
        XCTAssertEqual(url?.absoluteString, "https://nurio.kr")
#endif
    }

    func testAppBundleDeclaresMediaPrivacyUsageDescriptions() {
        let appBundle = Bundle(for: AppDelegate.self)

        XCTAssertEqual(
            appBundle.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String,
            "nurio uses the camera to take a profile photo and to scan Human Bingo QR codes."
        )
        XCTAssertEqual(
            appBundle.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription") as? String,
            "Nurio uses your photo library so you can choose a profile photo."
        )
        XCTAssertEqual(
            appBundle.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") as? String,
            "Nurio may save profile photos you take in the app when needed."
        )
    }

    func testTokenAuthURLFromNativeCallback() {
        let callbackURL = URL(string: "nurio://auth-callback?token=test-token&state=test-state")!
        let tokenAuthURL = NativeAuthCallback.tokenAuthURL(
            from: callbackURL,
            baseURL: URL(string: "https://nurio.kr")!
        )

        XCTAssertEqual(
            tokenAuthURL?.absoluteString,
            "https://nurio.kr/auth/native/token_auth?token=test-token&state=test-state"
        )
    }

    // /auth/native/token_auth is visited on the main stack and redirects to /signup for a
    // brand-new account. A modal rule for that destination makes Hotwire Native present
    // /signup as a sheet on top of the main screen that already rendered the same page.
    func testPathConfigurationKeepsNativeSignInDestinationsOutOfModals() throws {
        let configurationURL = try XCTUnwrap(
            Bundle(for: AppDelegate.self).url(forResource: AppEnvironment.pathConfigurationResourceName, withExtension: "json")
        )
        let configuration = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: configurationURL)) as? [String: Any]
        )
        let rules = try XCTUnwrap(configuration["rules"] as? [[String: Any]])

        let modalPatterns = rules
            .filter { ($0["properties"] as? [String: Any])?["context"] as? String == "modal" }
            .flatMap { $0["patterns"] as? [String] ?? [] }

        for path in [ "/signup", "/login", "/auth/native/token_auth" ] {
            for pattern in modalPatterns {
                let regex = try NSRegularExpression(pattern: pattern)
                let range = NSRange(path.startIndex..., in: path)
                XCTAssertNil(
                    regex.firstMatch(in: path, range: range),
                    "\(path) must not be presented as a modal, but modal pattern \(pattern) matches it"
                )
            }
        }
    }

    func testCheckoutSelectionUsesMainStackAndPreservesOtherModals() throws {
        let configurationURL = try XCTUnwrap(
            Bundle(for: AppDelegate.self).url(forResource: AppEnvironment.pathConfigurationResourceName, withExtension: "json")
        )
        let configuration = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: configurationURL)) as? [String: Any]
        )
        let rules = try XCTUnwrap(configuration["rules"] as? [[String: Any]])
        let destinations = [
            ("/orders/new", "default"),
            ("/orders/new?event_id=34&lang=en&quantity=1&ticket_offer_id=4&step=tickets", "default"),
            ("/orders/new?event_id=34&lang=ko", "default"),
            ("/orders/42/payment_summary?lang=en", "default"),
            ("/pass_packages/4/purchase?lang=en", "default"),
            ("/pass_packages/4/payment_summary", "default"),
            ("/events/34/reviews/new", "modal")
        ]

        for (path, expectedContext) in destinations {
            var properties: [String: Any] = [:]
            for rule in rules {
                let patterns = try XCTUnwrap(rule["patterns"] as? [String])
                if try patterns.contains(where: { pattern in
                    let regex = try NSRegularExpression(pattern: pattern)
                    return regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) != nil
                }) {
                    properties.merge(try XCTUnwrap(rule["properties"] as? [String: Any])) { _, new in new }
                }
            }
            XCTAssertEqual(properties["context"] as? String, expectedContext, path)
            if path.hasPrefix("/orders/new") {
                XCTAssertEqual(properties["pull_to_refresh_enabled"] as? Bool, false, path)
            }
        }
    }

    func testChatAndGameScreensDisablePullToRefreshOnTheDefaultStack() throws {
        let configurationURL = try XCTUnwrap(
            Bundle(for: AppDelegate.self).url(forResource: AppEnvironment.pathConfigurationResourceName, withExtension: "json")
        )
        let configuration = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: configurationURL)) as? [String: Any]
        )
        let rules = try XCTUnwrap(configuration["rules"] as? [[String: Any]])

        func properties(for path: String) throws -> [String: Any] {
            var merged: [String: Any] = [:]
            for rule in rules {
                let patterns = try XCTUnwrap(rule["patterns"] as? [String])
                if try patterns.contains(where: { pattern in
                    let regex = try NSRegularExpression(pattern: pattern)
                    return regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) != nil
                }) {
                    merged.merge(try XCTUnwrap(rule["properties"] as? [String: Any])) { _, new in new }
                }
            }
            return merged
        }

        let fixedPaths = [
            "/chat",
            "/chat?lang=ko",
            "/events/34/chat",
            "/events/34/chat?thread=7&lang=en",
            "/friendships/12/chat",
            "/clubs/seoul-runners/chat",
            "/clubs/seoul-runners/plans/9/chat",
            "/korean-program/cohorts/3/chat",
            "/events/34/participant_summary/play",
            "/events/34/participant_summary/play?keep_in_touch=1",
            "/events/34/participant_summary/play/taboo_duel?lang=ko",
        ]
        for path in fixedPaths {
            let screen = try properties(for: path)
            XCTAssertEqual(screen["pull_to_refresh_enabled"] as? Bool, false, path)
            XCTAssertEqual(screen["context"] as? String, "default", path)
        }

        for path in [ "/events", "/events/34", "/chatbot", "/clubs/seoul-runners", "/events/34/participant_summary/games" ] {
            XCTAssertEqual(try properties(for: path)["pull_to_refresh_enabled"] as? Bool, true, path)
        }
    }

    func testCheckoutRetrySelectsTicketDestinationSessionWithoutMatchingGatewayNavigation() {
        let baseURL = URL(string: "https://nurio.kr")!
        let ticketURL = URL(string: "https://nurio.kr/orders/new?event_id=34&step=tickets")!
        XCTAssertTrue(CheckoutNavigation.usesMainSession(ticketURL))
        XCTAssertTrue(CheckoutNavigation.isCheckoutEntry(ticketURL, baseURL: baseURL))

        for path in [ "/orders/42/payment_summary", "/pass_packages/4/purchase", "/pass_packages/4/payment_summary" ] {
            let url = baseURL.appendingPathComponent(path)
            XCTAssertTrue(CheckoutNavigation.usesMainSession(url))
            XCTAssertTrue(CheckoutNavigation.isCheckoutEntry(url, baseURL: baseURL))
        }
        for destination in [
            "https://mobile.inicis.com/orders/new",
            "https://ksmobile.inicis.com/payment_summary",
            "https://nurio.kr/orders/42",
            "https://nurio.kr/orders/newer",
            "https://nurio.kr/payments/portone/complete?paymentId=123"
        ] {
            XCTAssertFalse(CheckoutNavigation.isCheckoutEntry(URL(string: destination)!, baseURL: baseURL))
        }
    }

    func testForegroundPushForTheVisibleScreenIsRecognized() throws {
        let baseURL = try XCTUnwrap(URL(string: "https://nurio.kr"))
        let visibleURL = try XCTUnwrap(URL(string: "https://nurio.kr/events/34/chat?lang=ko"))

        XCTAssertTrue(PushNotificationRoute.isShowing([ "path": "/events/34/chat" ], visibleURL: visibleURL, baseURL: baseURL))
        XCTAssertTrue(PushNotificationRoute.isShowing([ "path": "/events/34/chat/" ], visibleURL: visibleURL, baseURL: baseURL))
        XCTAssertTrue(PushNotificationRoute.isShowing([ "url": "https://www.nurio.kr/events/34/chat" ], visibleURL: visibleURL, baseURL: baseURL))
    }

    func testForegroundPushForAnotherScreenIsNotRecognized() throws {
        let baseURL = try XCTUnwrap(URL(string: "https://nurio.kr"))
        let visibleURL = try XCTUnwrap(URL(string: "https://nurio.kr/events/34/chat"))

        XCTAssertFalse(PushNotificationRoute.isShowing([ "path": "/events/35/chat" ], visibleURL: visibleURL, baseURL: baseURL))
        XCTAssertFalse(PushNotificationRoute.isShowing([ "path": "/events/34" ], visibleURL: visibleURL, baseURL: baseURL))
        XCTAssertFalse(PushNotificationRoute.isShowing([:], visibleURL: visibleURL, baseURL: baseURL))
        XCTAssertFalse(PushNotificationRoute.isShowing([ "path": "/events/34/chat" ], visibleURL: nil, baseURL: baseURL))
    }

    func testSignInURLUsesExistingAuthLoginRoute() {
        XCTAssertEqual(
            AppEnvironment.signInURL.absoluteString,
            AppEnvironment.baseURL.appendingPathComponent("auth/login").absoluteString
        )
    }

    func testColdStartURLUsesServerAuthenticationGate() {
        let baseURL = URL(string: "https://nurio.kr")!

        XCTAssertEqual(
            AppEnvironment.coldStartURL(for: baseURL).absoluteString,
            "https://nurio.kr"
        )
    }

    func testBlockedRecognizedWebURLFallsBackToEvents() {
        let baseURL = URL(string: "https://nurio.kr")!

        XCTAssertEqual(
            AppRouteCoordinator.destinationURL(
                for: URL(string: "https://nurio.kr/admin/events")!,
                baseURL: baseURL
            )?.absoluteString,
            "https://nurio.kr/events"
        )
    }

    func testAppResumeAndUnknownOwnSchemeURLsNeverRouteBackToTheSystem() {
        for rawURL in ["nurio://", "nurio:///", "nurio:", "nurio://unknown", "nurio://auth-callback?token=incomplete"] {
            XCTAssertNil(AppRouteCoordinator.destinationURL(for: URL(string: rawURL)!, baseURL: AppEnvironment.baseURL))
        }
    }

    func testPaymentResultStillRoutesToServerVerification() {
        let url = URL(string: "nurio://payment-complete?paymentId=test-payment")!
        let destination = AppRouteCoordinator.destinationURL(for: url, baseURL: AppEnvironment.baseURL)
        XCTAssertEqual(destination?.path, "/payments/portone/complete")
        XCTAssertEqual(destination?.host, AppEnvironment.baseURL.host)
        XCTAssertEqual(URLComponents(url: destination!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "test-payment")
    }

    func testInvalidNativeCallbackReturnsNil() {
        let callbackURL = URL(string: "nurio://auth-callback?token=test-token")!
        XCTAssertNil(
            NativeAuthCallback.tokenAuthURL(
                from: callbackURL,
                baseURL: URL(string: "https://nurio.kr")!
            )
        )
    }

    func testPaymentCompleteURLFromNativeCallbackPreservesPortOneParams() {
        let callbackURL = URL(string: "nurio://payment-complete?paymentId=payment-123&tx_id=tx-456&redirect_uri=%2Fevents%2F42")!
        let completeURL = NativePaymentCallback.completeURL(
            from: callbackURL,
            baseURL: URL(string: "https://nurio.kr")!
        )

        XCTAssertEqual(
            completeURL?.absoluteString,
            "https://nurio.kr/payments/portone/complete?paymentId=payment-123&tx_id=tx-456&redirect_uri=/events/42"
        )
    }

    func testMalformedPaymentCallbackFallsBackToTickets() {
        let callbackURL = URL(string: "nurio://payment-complete?tx_id=tx-456")!

        XCTAssertEqual(
            NativePaymentCallback.completeURL(
                from: callbackURL,
                baseURL: URL(string: "https://nurio.kr")!
            )?.absoluteString,
            "https://nurio.kr/settings/tickets"
        )
    }

    func testPaymentCallbackUsesNonemptySnakeCaseIDWhenCamelCaseIDIsBlank() {
        let callbackURL = URL(string: "nurio://payment-complete?paymentId=&payment_id=payment-123")!
        let completeURL = NativePaymentCallback.completeURL(
            from: callbackURL,
            baseURL: URL(string: "https://nurio.kr")!
        )
        let paymentIDs = URLComponents(
            url: completeURL!,
            resolvingAgainstBaseURL: false
        )?.queryItems?.filter { $0.name == "paymentId" }.compactMap(\.value)

        XCTAssertEqual(paymentIDs, ["payment-123"])
    }

    func testPaymentCrashContextHashesReferenceAndClearsState() {
        let reporter = RecordingPaymentCrashReporter()
        let context = PaymentCrashContext(reporter: reporter, appSurface: "nurio")

        context.track(
            stage: "payment_requested",
            orderKind: "ticket",
            paymentReference: "payment-123",
            handoff: "webview",
            failureKind: "none",
            reportNonfatal: false
        )

        XCTAssertTrue(context.isActive)
        XCTAssertEqual(reporter.values["payment_reference"] as? String, "0220adf67b8fcdc0")
        XCTAssertNotEqual(reporter.values["payment_reference"] as? String, "payment-123")

        context.track(
            stage: "flow_finished",
            orderKind: nil,
            paymentReference: nil,
            handoff: nil,
            failureKind: nil,
            reportNonfatal: false
        )

        XCTAssertFalse(context.isActive)
        XCTAssertEqual(reporter.values["payment_reference"] as? String, "none")
        XCTAssertEqual(reporter.values["payment_provider"] as? String, "none")
    }

    func testPaymentCrashReporterFailureCannotEscapeTelemetry() {
        let context = PaymentCrashContext(
            reporter: ThrowingPaymentCrashReporter(),
            appSurface: "nurio"
        )

        context.reset()
        context.track(
            stage: "payment_requested",
            orderKind: "ticket",
            paymentReference: "payment-123",
            handoff: "webview",
            failureKind: "sdk_request",
            reportNonfatal: true
        )

        XCTAssertTrue(context.isActive)
    }

    func testMissingTurboRequestIncludesSafeDiagnosticDetails() throws {
        for (url, page) in [
            ("https://nurio.kr/orders/42/payment_summary?paymentId=private-id", "app"),
            ("https://ksmobile.inicis.com/payment?token=private-token", "external"),
        ] {
            let reporter = RecordingPaymentCrashReporter()
            let context = activePaymentContext(reporter: reporter)

            context.reportNativeRequestFailure(
                HotwireNativeError.load(.notPresent),
                currentURL: URL(string: url)!,
                baseURL: URL(string: "https://nurio.kr")!
            )

            let error = try XCTUnwrap(reporter.errors.first) as NSError
            XCTAssertEqual(reporter.errors.count, 1)
            XCTAssertEqual(error.domain, "com.nurio.payment")
            XCTAssertEqual(error.code, PaymentFailureKind.nativeRequest.code)
            XCTAssertEqual(error.userInfo["native_request_kind"] as? String, "turbo_missing")
            XCTAssertEqual(error.userInfo["native_request_page"] as? String, page)
            XCTAssertEqual(Set(error.userInfo.keys), [
                NSLocalizedDescriptionKey, "native_request_kind", "native_request_code", "native_request_page",
            ])
            XCTAssertFalse(String(describing: error.userInfo).contains("private"))
        }
    }

    func testRequestCancellationAndClientErrorsDoNotCreatePaymentNonfatals() {
        let reporter = RecordingPaymentCrashReporter()
        let context = activePaymentContext(reporter: reporter)
        let errors: [Error] = [
            URLError(.cancelled),
            HotwireNativeError.web(WebError(urlError: URLError(.cancelled))),
            HotwireNativeError.http(HTTPError(statusCode: 401)!),
            HotwireNativeError.http(HTTPError(statusCode: 403)!),
            HotwireNativeError.http(HTTPError(statusCode: 404)!),
            HotwireNativeError.http(HTTPError(statusCode: 409)!),
            HotwireNativeError.http(HTTPError(statusCode: 422)!),
            HotwireNativeError.http(HTTPError(statusCode: 429)!),
        ]

        for error in errors {
            context.reportNativeRequestFailure(error, currentURL: testCheckoutURL, baseURL: testBaseURL)
        }

        XCTAssertTrue(reporter.errors.isEmpty)
        XCTAssertEqual(reporter.values["payment_failure_kind"] as? String, "none")
        XCTAssertTrue(context.isActive)
    }

    func testTechnicalRequestFailuresRemainReportableWithStableKindsAndCodes() throws {
        let cases: [(Error, String, Int)] = [
            (HotwireNativeError.web(WebError(errorCode: 0, message: "private-message")), "network", 0),
            (HotwireNativeError.web(WebError(errorCode: -1, message: "private-message")), "timeout", -1),
            (HotwireNativeError.load(.contentTypeMismatch), "content_type", -2),
            (HotwireNativeError.load(.notReady), "turbo_not_ready", 0),
            (HotwireNativeError.load(.invalidResponse), "invalid_response", 0),
            (HotwireNativeError.web(WebError(urlError: URLError(.notConnectedToInternet))), "url_loading", NSURLErrorNotConnectedToInternet),
            (HotwireNativeError.web(WebError(urlError: URLError(.timedOut))), "url_loading", NSURLErrorTimedOut),
            (HotwireNativeError.web(WebError(errorCode: -999, message: "private-message")), "network", -999),
            (HotwireNativeError.http(HTTPError(statusCode: 500)!), "http", 500),
            (HotwireNativeError.http(HTTPError(statusCode: 503)!), "http", 503),
            (URLError(.notConnectedToInternet), "url_loading", NSURLErrorNotConnectedToInternet),
            (URLError(.timedOut), "url_loading", NSURLErrorTimedOut),
            (NSError(domain: WKError.errorDomain, code: WKError.Code.webContentProcessTerminated.rawValue), "webkit", 2),
            (NSError(domain: "private-domain", code: -999, userInfo: [
                NSLocalizedDescriptionKey: "private-token",
                NSURLErrorFailingURLErrorKey: URL(string: "https://example.com/private-url")!,
            ]), "unknown", 0),
        ]

        for (input, kind, code) in cases {
            let reporter = RecordingPaymentCrashReporter()
            let context = activePaymentContext(reporter: reporter)
            context.reportNativeRequestFailure(input, currentURL: testCheckoutURL, baseURL: testBaseURL)

            let error = try XCTUnwrap(reporter.errors.first) as NSError
            XCTAssertEqual(reporter.errors.count, 1)
            XCTAssertEqual(error.userInfo["native_request_kind"] as? String, kind)
            XCTAssertEqual(error.userInfo["native_request_code"] as? Int, code)
            XCTAssertFalse(String(describing: error.userInfo).contains("private"))
        }
    }

    func testRequestDiagnosticsDoNotLeakIntoLaterPaymentFailures() throws {
        let reporter = RecordingPaymentCrashReporter()
        let context = activePaymentContext(reporter: reporter)
        context.reportNativeRequestFailure(HotwireNativeError.load(.notPresent), currentURL: testCheckoutURL, baseURL: testBaseURL)
        context.reportTechnicalFailure(.sdkRequest)

        let error = try XCTUnwrap(reporter.errors.last) as NSError
        XCTAssertEqual(Set(error.userInfo.keys), [NSLocalizedDescriptionKey])
        XCTAssertNil(reporter.values["native_request_kind"])

        context.reset()
        context.reportNativeRequestFailure(HotwireNativeError.load(.notPresent), currentURL: testCheckoutURL, baseURL: testBaseURL)
        XCTAssertEqual(reporter.errors.count, 2)
    }

    func testNativeRequestReporterFailureCannotEscape() {
        let context = activePaymentContext(reporter: ThrowingPaymentCrashReporter())
        context.reportNativeRequestFailure(HotwireNativeError.load(.notPresent), currentURL: testCheckoutURL, baseURL: testBaseURL)
        XCTAssertTrue(context.isActive)
    }

    func testAppRequestRetryRemainsUserTriggeredForTicketAndPassCheckout() {
        var retries = 0
        for path in ["/orders/new", "/orders/42/payment_summary", "/pass_packages/4/payment_summary", "/pass_packages/4/purchase", "/payments/portone/complete"] {
            let url = testBaseURL.appendingPathComponent(path)
            let previousRetries = retries
            let retry = CheckoutNavigation.safeRetryHandler(
                { retries += 1 }, initialURL: url, currentURL: url, baseURL: testBaseURL
            )
            XCTAssertNotNil(retry)
            XCTAssertEqual(retries, previousRetries)
            retry?()
            XCTAssertEqual(retries, previousRetries + 1)
        }
    }

    func testGatewayAndNonAppURLsNeverReceiveReloadRetry() {
        var retries = 0
        for rawURL in [
            "https://mobile.inicis.com/smart/payment/", "https://ksmobile.inicis.com/payment",
            "https://checkout-service.prod.iamport.co/", "https://example.com/",
            "https://nurio.kr.example.com/", "https://nurio.kr:444/", "http://nurio.kr/",
            "nurio://payment-complete", "about:blank",
        ] {
            let foreignURL = URL(string: rawURL)!
            for (initialURL, currentURL) in [(testCheckoutURL, foreignURL), (foreignURL, testCheckoutURL)] {
                let retry = CheckoutNavigation.safeRetryHandler(
                    { retries += 1 }, initialURL: initialURL, currentURL: currentURL, baseURL: testBaseURL
                )
                XCTAssertNil(retry, rawURL)
                retry?()
            }
        }
        XCTAssertEqual(retries, 0)
    }

    func testAbsentRetryHandlerStaysAbsentAndAppOriginAliasesAreAccepted() {
        XCTAssertNil(CheckoutNavigation.safeRetryHandler(
            nil, initialURL: testCheckoutURL, currentURL: testCheckoutURL, baseURL: testBaseURL
        ))
        XCTAssertNotNil(CheckoutNavigation.safeRetryHandler(
            {}, initialURL: testCheckoutURL, currentURL: URL(string: "https://www.nurio.kr:443/orders/new")!, baseURL: testBaseURL
        ))
    }

    @MainActor
    func testStructuredSceneFailureDoesNotOfferGatewayRetry() {
        let originalFactory = Hotwire.config.makeCustomErrorView
        defer { Hotwire.config.makeCustomErrorView = originalFactory }
        var receivedError: HotwireNativeError?
        var offeredRetry: (() -> Void)?
        Hotwire.config.makeCustomErrorView = { error, handler in
            receivedError = error
            offeredRetry = handler
            return TestRequestErrorView(error: error, handler: handler)
        }
        let visitable = VisitableViewController(url: URL(string: "https://ksmobile.inicis.com/payment")!)
        let delegate: any NavigatorDelegate = SceneController()
        var retries = 0

        delegate.visitableDidFailRequest(visitable, error: .load(.notReady), retryHandler: { retries += 1 })

        XCTAssertEqual(receivedError, .load(.notReady))
        XCTAssertNil(offeredRetry)
        XCTAssertEqual(retries, 0)
        XCTAssertEqual(visitable.children.count, 1)
    }

    @MainActor
    func testStructuredSceneRetryRunsOnceAndRemovesTheErrorView() {
        let originalFactory = Hotwire.config.makeCustomErrorView
        defer { Hotwire.config.makeCustomErrorView = originalFactory }
        var offeredRetry: (() -> Void)?
        Hotwire.config.makeCustomErrorView = { error, handler in
            offeredRetry = handler
            return TestRequestErrorView(error: error, handler: handler)
        }
        let visitable = VisitableViewController(url: AppEnvironment.baseURL.appendingPathComponent("orders/42/payment_summary"))
        let delegate: any NavigatorDelegate = SceneController()
        var retries = 0

        for _ in 0..<2 {
            delegate.visitableDidFailRequest(visitable, error: .load(.notPresent), retryHandler: { retries += 1 })
        }

        XCTAssertEqual(visitable.children.count, 1)
        XCTAssertEqual(retries, 0)
        XCTAssertNotNil(offeredRetry)
        offeredRetry?()
        XCTAssertEqual(retries, 1)
        XCTAssertTrue(visitable.children.isEmpty)
    }

    @MainActor
    func testRouteHandlersUseTheNewProposalAPIAndPreserveScope() {
        let baseURL = AppEnvironment.baseURL
        let configuration = Navigator.Configuration(name: "test", startLocation: baseURL)
        let customerHandler: any RouteDecisionHandler = CustomerScopeRouteDecisionHandler()
        let oauthHandler: any RouteDecisionHandler = OAuthRouteDecisionHandler()
        for (url, blocked, oauth) in [
            (baseURL.appendingPathComponent("admin/events"), true, false),
            (baseURL.appendingPathComponent("tutoring/sessions"), true, false),
            (baseURL.appendingPathComponent("events/42"), false, false),
            (baseURL.appendingPathComponent("auth/apple"), false, true),
            (baseURL.appendingPathComponent("auth/kakao"), false, true),
            (baseURL.appendingPathComponent("auth/google_oauth2"), false, true),
            (URL(string: "https://example.com/auth/apple")!, false, false),
        ] {
            let proposal = VisitProposal(url: url, options: VisitOptions())
            XCTAssertEqual(customerHandler.matches(proposal: proposal, configuration: configuration), blocked)
            XCTAssertEqual(oauthHandler.matches(proposal: proposal, configuration: configuration), oauth)
        }
    }

    private var testBaseURL: URL { URL(string: "https://nurio.kr")! }
    private var testCheckoutURL: URL { testBaseURL.appendingPathComponent("orders/42/payment_summary") }

    private func activePaymentContext(reporter: PaymentCrashReporting) -> PaymentCrashContext {
        let context = PaymentCrashContext(reporter: reporter, appSurface: "nurio")
        context.track(
            stage: "payment_requested", orderKind: "ticket", paymentReference: "payment-123",
            handoff: "webview", failureKind: "none", reportNonfatal: false
        )
        return context
    }

    func testScopePolicyBlocksAdminAndTutorPaths() {
        let baseURL = AppEnvironment.baseURL
        XCTAssertTrue(CustomerScopePolicy.isBlocked(baseURL.appendingPathComponent("admin/events")))
        XCTAssertTrue(CustomerScopePolicy.isBlocked(baseURL.appendingPathComponent("tutoring/sessions")))
        XCTAssertTrue(CustomerScopePolicy.isBlocked(URL(string: "https://tutors.nurio.kr/events")!))
        XCTAssertFalse(CustomerScopePolicy.isBlocked(baseURL.appendingPathComponent("events/42")))
    }

    func testStudyHostLinksOpenInTheSystemBrowser() {
        let appHost = "nurio.kr"
        XCTAssertTrue(CustomerScopePolicy.opensInSystemBrowser(URL(string: "https://study.nurio.kr/?utm_source=nurio_events")!, appHost: appHost))
        XCTAssertTrue(CustomerScopePolicy.opensInSystemBrowser(URL(string: "https://STUDY.nurio.kr/classes")!, appHost: appHost))
        XCTAssertFalse(CustomerScopePolicy.opensInSystemBrowser(URL(string: "https://nurio.kr/events")!, appHost: appHost))
        XCTAssertFalse(CustomerScopePolicy.opensInSystemBrowser(URL(string: "https://studyleaders.nurio.kr/")!, appHost: appHost))
        XCTAssertFalse(CustomerScopePolicy.opensInSystemBrowser(URL(string: "https://study.example.com/")!, appHost: appHost))
        XCTAssertFalse(CustomerScopePolicy.opensInSystemBrowser(URL(string: "nurio://study.nurio.kr/")!, appHost: appHost))
    }

    func testNativeAppOpenURLRoutesToRequestedCustomerPage() {
        let openURL = URL(string: "nurio://open?url=https%3A%2F%2Fnurio.kr%2Fevents%2F42%3Fref%3Dhome")!
        let webURL = NativeAppOpenURL.webURL(
            from: openURL,
            baseURL: URL(string: "https://nurio.kr")!
        )

        XCTAssertEqual(webURL?.absoluteString, "https://nurio.kr/events/42?ref=home")
    }

    func testNativeAppOpenURLNormalizesWwwHost() {
        let openURL = URL(string: "nurio://open?url=https%3A%2F%2Fwww.nurio.kr%2Fevents%2F42")!
        let webURL = NativeAppOpenURL.webURL(
            from: openURL,
            baseURL: URL(string: "https://nurio.kr")!
        )

        XCTAssertEqual(webURL?.absoluteString, "https://nurio.kr/events/42")
    }

    func testNativeAppOpenURLRejectsBlockedCustomerPaths() {
        let openURL = URL(string: "nurio://open?url=https%3A%2F%2Fnurio.kr%2Fadmin%2Fevents")!
        let webURL = NativeAppOpenURL.webURL(
            from: openURL,
            baseURL: URL(string: "https://nurio.kr")!
        )

        XCTAssertNil(webURL)
    }

    func testNativeAppOpenURLFallsBackToEventsWhenNoURLIsProvided() {
        let openURL = URL(string: "nurio://open")!
        let webURL = NativeAppOpenURL.webURL(
            from: openURL,
            baseURL: URL(string: "https://nurio.kr")!
        )

        XCTAssertEqual(webURL?.absoluteString, "https://nurio.kr/events")
    }

    func testPushNotificationPathRoutesToDedicatedFeedbackPage() {
        let destination = PushNotificationRoute.destinationURL(
            from: [
                "path": "/events/42/feedback/new?t=signed-token&src=push",
                "url": ""
            ],
            baseURL: URL(string: "https://nurio.kr")!
        )

        XCTAssertEqual(
            destination?.absoluteString,
            "https://nurio.kr/events/42/feedback/new?t=signed-token&src=push"
        )
    }

    func testPushNotificationRouteRejectsExternalDestinations() {
        let destination = PushNotificationRoute.destinationURL(
            from: [ "url": "https://example.com/phishing" ],
            baseURL: URL(string: "https://nurio.kr")!
        )

        XCTAssertNil(destination)
    }

    func testPushNotificationRouteRejectsBlockedCustomerPaths() {
        let destination = PushNotificationRoute.destinationURL(
            from: [ "path": "/admin/events" ],
            baseURL: URL(string: "https://nurio.kr")!
        )

        XCTAssertNil(destination)
    }

    func testPushNotificationRefreshURLPreservesExistingQueryParameters() {
        let destination = URL(string: "https://nurio.kr/events/42/chat?from=push")!

        let refreshingURL = PushNotificationRoute.refreshingURL(
            destination,
            token: "notification-123"
        )

        XCTAssertEqual(
            refreshingURL.absoluteString,
            "https://nurio.kr/events/42/chat?from=push&_native_refresh=notification-123"
        )
    }

    func testPushNotificationRefreshURLReplacesAnExistingRefreshToken() {
        let destination = URL(
            string: "https://nurio.kr/events/42/chat?_native_refresh=old&from=push"
        )!

        let refreshingURL = PushNotificationRoute.refreshingURL(
            destination,
            token: "notification-456"
        )

        XCTAssertEqual(
            refreshingURL.absoluteString,
            "https://nurio.kr/events/42/chat?from=push&_native_refresh=notification-456"
        )
    }

    func testPushNotificationRefreshURLPreservesSignedQueryEncoding() {
        let destination = URL(
            string: "https://nurio.kr/events/42/feedback/new?t=a%2Bb%2Fc%3D"
        )!

        let refreshingURL = PushNotificationRoute.refreshingURL(
            destination,
            token: "notification-789"
        )

        XCTAssertEqual(
            refreshingURL.absoluteString,
            "https://nurio.kr/events/42/feedback/new?t=a%2Bb%2Fc%3D&_native_refresh=notification-789"
        )
    }
}

private struct TestRequestErrorView: ErrorPresentableView {
    let error: HotwireNativeError
    let handler: ErrorPresenter.Handler?
    var body: some View { EmptyView() }
}

private final class RecordingPaymentCrashReporter: PaymentCrashReporting {
    var values: [String: Any] = [:]
    var logs: [String] = []
    var errors: [Error] = []

    func setCustomValue(_ value: Any, forKey key: String) throws {
        values[key] = value
    }

    func log(_ message: String) throws {
        logs.append(message)
    }

    func record(error: Error) throws {
        errors.append(error)
    }
}

private final class ThrowingPaymentCrashReporter: PaymentCrashReporting {
    private enum ReportingError: Error {
        case unavailable
    }

    func setCustomValue(_ value: Any, forKey key: String) throws {
        throw ReportingError.unavailable
    }

    func log(_ message: String) throws {
        throw ReportingError.unavailable
    }

    func record(error: Error) throws {
        throw ReportingError.unavailable
    }
}
