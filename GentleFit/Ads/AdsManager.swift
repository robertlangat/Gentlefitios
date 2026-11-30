import SwiftUI
import UIKit
import AppTrackingTransparency
import GoogleMobileAds
import UserMessagingPlatform

/// AdMob ad units. Debug builds always use Google's official test units so
/// you can't accidentally click your own live ads while testing.
enum AdUnits {
    #if DEBUG
    static let banner = "ca-app-pub-3940256099942544/2435281174"
    static let interstitial = "ca-app-pub-3940256099942544/4411468910"
    #else
    static let banner = "ca-app-pub-8306955081407788/4163070199"
    static let interstitial = "ca-app-pub-8306955081407788/9223825181"
    #endif
}

/// Consent (Google UMP), App Tracking Transparency, SDK start-up and a gently
/// rate-limited interstitial. Ads never appear on the puzzle board or while a
/// puzzle is being solved.
@MainActor
final class AdsManager: NSObject, ObservableObject {
    @Published private(set) var canShowAds = false
    @Published private(set) var privacyOptionsRequired = false

    private var interstitial: InterstitialAd?
    private var loadingInterstitial = false
    private var lastInterstitialAt: Date?
    private var completionsSinceAd = 0
    private var onDismiss: (() -> Void)?
    private var sdkStarted = false
    private var consentStarted = false

    /// Show at most one interstitial every 4 minutes, and only after every
    /// second finished puzzle.
    static let minimumInterval: TimeInterval = 240
    static let completionsBetweenAds = 2

    /// Call once the UI is on screen: consent form (if required in the
    /// player's region), then the iOS tracking prompt, then start ads.
    func start() async {
        guard !consentStarted else { return }
        consentStarted = true
        let params = RequestParameters()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            ConsentInformation.shared.requestConsentInfoUpdate(with: params) { _ in cont.resume() }
        }
        do { try await ConsentForm.loadAndPresentIfRequired(from: nil) } catch { /* continue with stored consent */ }
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required

        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            // A short pause so the prompt doesn't collide with the consent form dismissing.
            try? await Task.sleep(nanoseconds: 600_000_000)
            _ = await ATTrackingManager.requestTrackingAuthorization()
        }
        startSDKIfAllowed()
    }

    private func startSDKIfAllowed() {
        guard ConsentInformation.shared.canRequestAds, !sdkStarted else { return }
        sdkStarted = true
        MobileAds.shared.start(completionHandler: nil)
        canShowAds = true
        loadInterstitial()
    }

    func presentPrivacyOptions() async {
        do { try await ConsentForm.presentPrivacyOptionsForm(from: nil) } catch {}
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        startSDKIfAllowed()
    }

    private func loadInterstitial() {
        guard canShowAds, interstitial == nil, !loadingInterstitial else { return }
        loadingInterstitial = true
        Task {
            do {
                let ad = try await InterstitialAd.load(with: AdUnits.interstitial, request: Request())
                ad.fullScreenContentDelegate = self
                interstitial = ad
            } catch {
                interstitial = nil
            }
            loadingInterstitial = false
        }
    }

    /// Called when the player leaves a finished puzzle. Either shows an
    /// interstitial and calls `then` after it closes, or calls `then` at once.
    func afterPuzzleCompleted(then: @escaping () -> Void) {
        completionsSinceAd += 1
        let spacedOut = lastInterstitialAt.map { Date().timeIntervalSince($0) >= Self.minimumInterval } ?? true
        guard canShowAds, spacedOut, completionsSinceAd >= Self.completionsBetweenAds,
              let ad = interstitial, let root = Self.topViewController() else {
            loadInterstitial()
            then()
            return
        }
        interstitial = nil
        onDismiss = then
        completionsSinceAd = 0
        lastInterstitialAt = Date()
        ad.present(from: root)
    }

    private func finishInterstitial() {
        let done = onDismiss
        onDismiss = nil
        loadInterstitial()
        done?()
    }

    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

extension AdsManager: FullScreenContentDelegate {
    nonisolated func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        Task { @MainActor in self.finishInterstitial() }
    }

    nonisolated func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        Task { @MainActor in self.finishInterstitial() }
    }
}

/// Anchored adaptive banner. Rendered only after consent allows ads.
struct BannerSlot: View {
    @ObservedObject private var ads: AdsManager

    init(ads: AdsManager) { self.ads = ads }

    var body: some View {
        if ads.canShowAds {
            GeometryReader { geo in
                let size = currentOrientationAnchoredAdaptiveBanner(width: geo.size.width)
                BannerContainer(adSize: size)
                    .frame(width: size.size.width, height: size.size.height)
                    .frame(maxWidth: .infinity)
            }
            .frame(height: currentOrientationAnchoredAdaptiveBanner(width: UIScreen.main.bounds.width).size.height)
            .background(Color(.secondarySystemBackground))
            .accessibilityLabel("Advertisement")
        }
    }
}

private struct BannerContainer: UIViewRepresentable {
    let adSize: AdSize

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: adSize)
        banner.adUnitID = AdUnits.banner
        banner.rootViewController = AdsManager.topViewController()
        banner.load(Request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {}
}
