import UIKit

@MainActor
public protocol DecenterAdsInterstitialDelegate: AnyObject {
    func interstitialDidLoad(_ interstitial: DecenterAdsInterstitial)
    func interstitial(_ interstitial: DecenterAdsInterstitial, didFailWith error: DecenterAdsError)
    func interstitialDidRecordImpression(_ interstitial: DecenterAdsInterstitial)
    func interstitialDidClick(_ interstitial: DecenterAdsInterstitial)
    func interstitialDidDismiss(_ interstitial: DecenterAdsInterstitial)
}

public extension DecenterAdsInterstitialDelegate {
    func interstitialDidRecordImpression(_ interstitial: DecenterAdsInterstitial) {}
    func interstitialDidClick(_ interstitial: DecenterAdsInterstitial) {}
    func interstitialDidDismiss(_ interstitial: DecenterAdsInterstitial) {}
}

/// Full-screen ad: `load()`, wait for `interstitialDidLoad`, then `show(from:)` at a natural pause.
/// One ad is shown once; load again for the next one.
@MainActor
public final class DecenterAdsInterstitial {
    private static let defaultCloseDelay = 3
    private static let maxCloseDelay = 5
    private static let defaultTTL = 1800
    private static let size = DecenterAdsBannerSize(width: 320, height: 480)

    public weak var delegate: DecenterAdsInterstitialDelegate?
    public let placementId: String

    private var adView: AdWebView?
    private var response: AdResponse?
    private var expiresAt = Date.distantPast
    private var rendered = false
    private var isLoading = false
    private var controller: FullscreenAdController?

    public init(placementId: String) {
        self.placementId = placementId
    }

    /// Loaded, not expired, and the admin's frequency cap allows a show now.
    public var isReady: Bool {
        rendered && controller == nil && Date() < expiresAt
            && RemoteConfigStore.shared.pacing.blockReason(now: Date(), rules: RemoteConfigStore.shared.current.fullscreen) == nil
    }

    private var closeDelay: TimeInterval {
        let seconds = RemoteConfigStore.shared.current.fullscreen?.closeDelaySec ?? Self.defaultCloseDelay
        return TimeInterval(min(max(seconds, 0), Self.maxCloseDelay))
    }

    public func load() {
        guard !isLoading, controller == nil else { return }
        if rendered, Date() < expiresAt {
            // already loaded: keep it, and tell the caller again
            DispatchQueue.main.async { [weak self] in
                if let self = self { self.delegate?.interstitialDidLoad(self) }
            }
            return
        }
        isLoading = true
        rendered = false
        AdClient.loadAd(placementId: placementId, type: "interstitial", size: Self.size) { [weak self] result in
            guard let self = self else { return }
            self.isLoading = false
            switch result {
            case .success(let response):
                guard response.ad.html != nil else {
                    self.delegate?.interstitial(self, didFailWith: .badResponse(200))
                    return
                }
                self.response = response
                self.expiresAt = Date().addingTimeInterval(TimeInterval(response.ttl ?? Self.defaultTTL))
                let size = DecenterAdsBannerSize(width: response.ad.w, height: response.ad.h)
                let view = AdWebView(placementType: "interstitial", size: size)
                view.delegate = self
                view.clickTrackers = response.trackers?.click
                view.skadn = response.ad.skadn
                self.adView = view
                view.load(response.ad)
            case .failure(let error):
                DecenterAds.log("load failed: \(error)")
                self.delegate?.interstitial(self, didFailWith: error)
            }
        }
    }

    public func show(from viewController: UIViewController) {
        guard rendered, let adView = adView, let response = response, controller == nil else {
            delegate?.interstitial(self, didFailWith: .notReady)
            return
        }
        guard Date() < expiresAt else {
            reset()
            delegate?.interstitial(self, didFailWith: .expired)
            return
        }
        guard let presenter = viewController.adPresenter else {
            DecenterAds.log("interstitial not shown: the view controller is not on screen")
            delegate?.interstitial(self, didFailWith: .notReady)
            return
        }
        if let reason = RemoteConfigStore.shared.pacing.blockReason(now: Date(), rules: RemoteConfigStore.shared.current.fullscreen) {
            DecenterAds.log("interstitial not shown: \(reason)")
            delegate?.interstitial(self, didFailWith: .frequencyCapped(reason))
            return
        }
        let creativeSize = CGSize(width: response.ad.w, height: response.ad.h)
        let controller = FullscreenAdController(adView: adView, closeDelay: closeDelay, creativeSize: creativeSize)
        controller.adInfo = response.info
        controller.placementId = placementId
        controller.onAppear = { [weak self] in
            guard let self = self else { return }
            RemoteConfigStore.shared.pacing.recordShow(now: Date())
            adView.setViewable(true)
            AdClient.fire(response.trackers?.win, label: "win")
            AdClient.fire(response.trackers?.billing, label: "billing")
            AdClient.fire(response.trackers?.impression, label: "impression")
            self.delegate?.interstitialDidRecordImpression(self)
        }
        controller.onClose = { [weak self] in
            guard let self = self else { return }
            self.reset()
            self.delegate?.interstitialDidDismiss(self)
        }
        self.controller = controller
        presenter.present(controller, animated: true)
    }

    private func reset() {
        adView = nil
        response = nil
        controller = nil
        rendered = false
    }
}

extension DecenterAdsInterstitial: AdWebViewDelegate {
    func adWebViewDidFinish(_ view: AdWebView) {
        rendered = true
        delegate?.interstitialDidLoad(self)
    }

    func adWebViewDidFail(_ view: AdWebView) {
        // the user must not be left on a dead full-screen page
        if let controller = controller {
            controller.close()
            return
        }
        reset()
        delegate?.interstitial(self, didFailWith: .rendering)
    }

    func adWebViewDidClick(_ view: AdWebView) {
        delegate?.interstitialDidClick(self)
    }

    func adWebViewRequestsClose(_ view: AdWebView) {
        controller?.close()
    }

    func adWebViewRequestsExpand(_ view: AdWebView) {}
}
