import UIKit

/// The parts of a native ad. The app lays them out in its own design and must mark it as an ad.
public struct DecenterAdsNativeAssets {
    public let title: String
    public let body: String?
    public let callToAction: String?
    public let sponsoredBy: String?
    public let imageURL: URL?
    public let iconURL: URL?
    /// AdChoices / privacy page of the buyer; show a link to it when set.
    public let privacyURL: URL?
}

@MainActor
public protocol DecenterAdsNativeAdDelegate: AnyObject {
    func nativeAdDidLoad(_ ad: DecenterAdsNativeAd)
    func nativeAd(_ ad: DecenterAdsNativeAd, didFailWith error: DecenterAdsError)
    func nativeAdDidRecordImpression(_ ad: DecenterAdsNativeAd)
    func nativeAdDidClick(_ ad: DecenterAdsNativeAd)
}

public extension DecenterAdsNativeAdDelegate {
    func nativeAdDidRecordImpression(_ ad: DecenterAdsNativeAd) {}
    func nativeAdDidClick(_ ad: DecenterAdsNativeAd) {}
}

/// `load()`, read `assets` in `nativeAdDidLoad`, fill your view, then `register(view:)`.
/// The SDK counts the impression (1 s at 50% on screen) and handles taps on that view.
@MainActor
public final class DecenterAdsNativeAd: NSObject {
    private static let tick: TimeInterval = 0.25
    private static let requiredVisibleTime: TimeInterval = 1

    public weak var delegate: DecenterAdsNativeAdDelegate?
    public let placementId: String
    public private(set) var assets: DecenterAdsNativeAssets?

    private var response: AdResponse?
    private var isLoading = false
    private weak var view: UIView?
    private var infoButton: AdInfoButton?
    private var tap: UITapGestureRecognizer?
    private var timer: Timer?
    private var visibleClock = VisibleClock()
    private var impressionRecorded = false
    private var clickRecorded = false

    public init(placementId: String) {
        self.placementId = placementId
    }

    public func load() {
        guard !isLoading else { return }
        isLoading = true
        unregister()
        AdClient.loadAd(placementId: placementId, type: "native") { [weak self] result in
            guard let self = self else { return }
            self.isLoading = false
            switch result {
            case .success(let response):
                guard let native = response.ad.native else {
                    self.delegate?.nativeAd(self, didFailWith: .badResponse(200))
                    return
                }
                self.response = response
                self.impressionRecorded = false
                self.clickRecorded = false
                self.assets = DecenterAdsNativeAssets(
                    title: native.title, body: native.body, callToAction: native.callToAction,
                    sponsoredBy: native.sponsoredBy, imageURL: URL(string: native.imageUrl),
                    iconURL: native.iconUrl.flatMap(URL.init(string:)),
                    privacyURL: native.privacyUrl.flatMap(URL.init(string:))
                )
                self.delegate?.nativeAdDidLoad(self)
            case .failure(let error):
                DecenterAds.log("native failed: \(error)")
                self.delegate?.nativeAd(self, didFailWith: error)
            }
        }
    }

    /// "Why this ad?" data. `register(view:)` adds an info button to the ad view that opens it.
    public var adInfo: DecenterAdsAdInfo? { response?.info }

    /// Opens "Why this ad?" yourself, e.g. from your own AdChoices button.
    public func presentAdInfo(from controller: UIViewController) {
        AdInfoViewController.present(info: response?.info, placementId: placementId, from: controller) { [weak self] in
            self?.load()
        }
    }

    @objc private func infoTapped() {
        guard let controller = view?.hostViewController else { return }
        presentAdInfo(from: controller)
    }

    /// Call once the view shows this ad. Show `assets.sponsoredBy` and an "Ad" label in your layout;
    /// the SDK adds the info button in the top-right corner.
    public func register(view: UIView) {
        unregister()
        self.view = view
        if response?.info != nil {
            let button = AdInfoButton()
            button.addTarget(self, action: #selector(infoTapped), for: .touchUpInside)
            button.pin(in: view, inset: 4)
            infoButton = button
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(onTap))
        view.addGestureRecognizer(tap)
        view.isUserInteractionEnabled = true
        self.tap = tap
        // stops by itself once the app lets go of this ad
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] timer in
            guard self != nil else { return timer.invalidate() }
            Task { @MainActor in self?.onTick() }
        }
    }

    /// Call when the view is reused for something else.
    public func unregister() {
        timer?.invalidate()
        timer = nil
        if let tap = tap {
            view?.removeGestureRecognizer(tap)
        }
        tap = nil
        infoButton?.removeFromSuperview()
        infoButton = nil
        view = nil
        visibleClock.reset()
    }

    private func onTick() {
        guard let view = view else {
            unregister()
            return
        }
        guard !impressionRecorded, let response = response else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard view.isHalfVisible else {
            visibleClock.reset()
            return
        }
        guard visibleClock.tick() >= Self.requiredVisibleTime else { return }
        impressionRecorded = true
        AdClient.fire(response.ad.native?.impressionTrackers, label: "native impression")
        AdClient.fire(response.trackers?.win, label: "win")
        AdClient.fire(response.trackers?.billing, label: "billing")
        AdClient.fire(response.trackers?.impression, label: "impression")
        delegate?.nativeAdDidRecordImpression(self)
    }

    @objc private func onTap() {
        guard let response = response, let link = response.ad.native?.link, let url = URL(string: link) else { return }
        if !clickRecorded {
            clickRecorded = true
            AdClient.fire(response.ad.native?.linkTrackers, label: "native click")
            AdClient.fire(response.trackers?.click, label: "click")
            delegate?.nativeAdDidClick(self)
        }
        AdClickRouter.open(url, skadn: response.ad.skadn, from: view)
    }
}
