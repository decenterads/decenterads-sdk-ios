import UIKit

public struct DecenterAdsBannerSize: Equatable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public static let banner320x50 = DecenterAdsBannerSize(width: 320, height: 50)
    public static let mrec300x250 = DecenterAdsBannerSize(width: 300, height: 250)
    public static let leaderboard728x90 = DecenterAdsBannerSize(width: 728, height: 90)
}

@MainActor
public protocol DecenterAdsBannerViewDelegate: AnyObject {
    func bannerDidLoad(_ banner: DecenterAdsBannerView)
    func banner(_ banner: DecenterAdsBannerView, didFailWith error: DecenterAdsError)
    func bannerDidRecordImpression(_ banner: DecenterAdsBannerView)
    func bannerDidClick(_ banner: DecenterAdsBannerView)
}

public extension DecenterAdsBannerViewDelegate {
    func bannerDidRecordImpression(_ banner: DecenterAdsBannerView) {}
    func bannerDidClick(_ banner: DecenterAdsBannerView) {}
}

/// Banner: `load()` asks the SSP for an ad and renders it.
/// The impression is counted once per ad, after 1 continuous second with at least 50% on screen
/// (the MRC display standard). The ad then refreshes every `refreshInterval` seconds of visible time.
@MainActor
public final class DecenterAdsBannerView: UIView {
    private static let tick: TimeInterval = 0.25
    private static let requiredVisibleTime: TimeInterval = 1
    private static let minimumRefresh: TimeInterval = 30

    public weak var delegate: DecenterAdsBannerViewDelegate?
    public let placementId: String
    public let size: DecenterAdsBannerSize
    /// Seconds of visible time between ads, 30 or more. 0 turns refresh off.
    /// A refresh set in the SSP admin (for the app or this placement) takes precedence.
    public var refreshInterval: TimeInterval = 30 {
        didSet {
            if refreshInterval > 0 { refreshInterval = max(refreshInterval, Self.minimumRefresh) }
        }
    }

    private let adView: AdWebView
    private let infoButton = AdInfoButton()
    private var current: AdResponse?
    private var fullscreen: FullscreenAdController?
    private var impressionRecorded = false
    private var isLoading = false
    private var loadRequested = false
    private var visibilityTimer: Timer?
    private var rendered = false
    private var visibleClock = VisibleClock()
    private var timeSinceImpression: TimeInterval = 0

    /// What the banner really uses: the admin's setting if there is one, else `refreshInterval`.
    var effectiveRefresh: TimeInterval {
        guard let remote = RemoteConfigStore.shared.current.bannerRefresh(placementId: placementId) else {
            return refreshInterval
        }
        return remote > 0 ? max(remote, Self.minimumRefresh) : 0
    }

    public init(placementId: String, size: DecenterAdsBannerSize = .banner320x50) {
        self.placementId = placementId
        self.size = size
        adView = AdWebView(placementType: "inline", size: size)
        super.init(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        adView.delegate = self
        attachAdView()
        infoButton.isHidden = true
        infoButton.addTarget(self, action: #selector(infoTapped), for: .touchUpInside)
        infoButton.pin(in: self)
    }

    /// "Why this ad?" for the ad on screen (App Review 2.5.18). The banner shows an info button for it.
    public var adInfo: DecenterAdsAdInfo? { current?.info }

    /// Opens "Why this ad?" yourself (the banner's own info button does the same).
    public func presentAdInfo(from controller: UIViewController? = nil) {
        AdInfoViewController.present(info: current?.info, placementId: placementId, from: controller ?? topViewController()) { [weak self] in
            self?.load()
        }
    }

    @objc private func infoTapped() {
        AdInfoViewController.present(info: current?.info, placementId: placementId, from: topViewController()) { [weak self] in
            self?.load()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public override var intrinsicContentSize: CGSize {
        CGSize(width: size.width, height: size.height)
    }

    private func attachAdView() {
        adView.transform = .identity
        adView.frame = bounds
        adView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        insertSubview(adView, at: 0)
    }

    /// Requests a new ad. Calls the delegate with `bannerDidLoad` or `didFailWith`.
    public func load() {
        guard !isLoading, fullscreen == nil else { return }
        loadRequested = true
        isLoading = true
        AdClient.loadAd(placementId: placementId, type: "banner", size: size) { [weak self] result in
            guard let self = self else { return }
            self.isLoading = false
            switch result {
            case .success(let response):
                guard response.ad.html != nil else {
                    self.delegate?.banner(self, didFailWith: .badResponse(200))
                    return
                }
                self.current = response
                self.infoButton.isHidden = response.info == nil
                self.resetCounters()
                self.adView.clickTrackers = response.trackers?.click
                self.adView.skadn = response.ad.skadn
                self.adView.load(response.ad)
            case .failure(let error):
                DecenterAds.log("load failed: \(error)")
                self.timeSinceImpression = 0
                self.delegate?.banner(self, didFailWith: error)
            }
        }
    }

    private func resetCounters() {
        impressionRecorded = false
        rendered = false
        visibleClock.reset()
        timeSinceImpression = 0
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopTimer()
            visibleClock.reset()
            adView.setViewable(false)
        } else if visibilityTimer == nil {
            visibilityTimer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.onTick() }
            }
        }
    }

    private func stopTimer() {
        visibilityTimer?.invalidate()
        visibilityTimer = nil
    }

    private func onTick() {
        guard fullscreen == nil else {
            visibleClock.reset()
            return
        }
        let visible = isHalfVisible
        guard current != nil else {
            retryEmptySlot(visible: visible)
            return
        }
        adView.setViewable(visible)
        guard visible else {
            visibleClock.reset()
            return
        }
        if !impressionRecorded {
            guard rendered else { return }
            if visibleClock.tick() >= Self.requiredVisibleTime {
                recordImpression()
            }
        } else if effectiveRefresh > 0 {
            timeSinceImpression += Self.tick
            if timeSinceImpression >= effectiveRefresh {
                timeSinceImpression = 0
                load()
            }
        }
    }

    /// No ad yet (no fill, a network error): the slot asks again after a full interval.
    private func retryEmptySlot(visible: Bool) {
        guard loadRequested, visible, !isLoading, effectiveRefresh > 0 else { return }
        timeSinceImpression += Self.tick
        if timeSinceImpression >= effectiveRefresh {
            timeSinceImpression = 0
            load()
        }
    }

    private func recordImpression() {
        guard let response = current else { return }
        impressionRecorded = true
        AdClient.fire(response.trackers?.win, label: "win")
        AdClient.fire(response.trackers?.billing, label: "billing")
        AdClient.fire(response.trackers?.impression, label: "impression")
        delegate?.bannerDidRecordImpression(self)
    }

    private func topViewController() -> UIViewController? {
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

extension DecenterAdsBannerView: AdWebViewDelegate {
    func adWebViewDidFinish(_ view: AdWebView) {
        rendered = true
        delegate?.bannerDidLoad(self)
    }

    func adWebViewDidFail(_ view: AdWebView) {
        current = nil
        infoButton.isHidden = true
        delegate?.banner(self, didFailWith: .rendering)
    }

    func adWebViewDidClick(_ view: AdWebView) {
        delegate?.bannerDidClick(self)
    }

    func adWebViewRequestsClose(_ view: AdWebView) {
        fullscreen?.close()
    }

    func adWebViewRequestsExpand(_ view: AdWebView) {
        guard fullscreen == nil, let top = topViewController()?.adPresenter else { return }
        let controller = FullscreenAdController(adView: adView, closeDelay: 0)
        controller.onAppear = { [weak self] in self?.adView.setMRAIDState("expanded") }
        controller.onClose = { [weak self] in
            guard let self = self else { return }
            self.fullscreen = nil
            self.attachAdView()
            self.adView.setMRAIDState("default")
        }
        fullscreen = controller
        top.present(controller, animated: true)
    }
}
