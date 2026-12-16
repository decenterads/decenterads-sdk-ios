import AVFoundation
import UIKit

@MainActor
public protocol DecenterAdsVideoAdDelegate: AnyObject {
    func videoAdDidLoad(_ ad: DecenterAdsVideoAd)
    func videoAd(_ ad: DecenterAdsVideoAd, didFailWith error: DecenterAdsError)
    /// Once per video; in an ad pod, once for every video of the break.
    func videoAdDidRecordImpression(_ ad: DecenterAdsVideoAd)
    func videoAdDidClick(_ ad: DecenterAdsVideoAd)
    /// Ad pod only: video `index` (from 0) of `count` started.
    func videoAd(_ ad: DecenterAdsVideoAd, podAdDidStart index: Int, of count: Int)
    /// Rewarded only: the video (in a pod, the whole break) played to the end, give the reward.
    func videoAdDidEarnReward(_ ad: DecenterAdsVideoAd)
    func videoAdDidDismiss(_ ad: DecenterAdsVideoAd)
}

public extension DecenterAdsVideoAdDelegate {
    func videoAdDidRecordImpression(_ ad: DecenterAdsVideoAd) {}
    func videoAdDidClick(_ ad: DecenterAdsVideoAd) {}
    func videoAd(_ ad: DecenterAdsVideoAd, podAdDidStart index: Int, of count: Int) {}
    func videoAdDidEarnReward(_ ad: DecenterAdsVideoAd) {}
    func videoAdDidDismiss(_ ad: DecenterAdsVideoAd) {}
}

/// An ad break of several videos in a row (OpenRTB 2.6 ad pod). The SSP fills up to `maxAds` slots within
/// `maxDurationSec` seconds, never with the same advertiser twice. Values are kept within 2-6 ads, 10-180 s.
public struct DecenterAdsVideoPod: Equatable {
    public let maxAds: Int
    public let maxDurationSec: Int

    public init(maxAds: Int = 3, maxDurationSec: Int = 60) {
        self.maxAds = min(max(maxAds, 2), 6)
        self.maxDurationSec = min(max(maxDurationSec, 10), 180)
    }
}

/// Full-screen video from VAST 2-4, skippable or rewarded; with `audioOnly`, an audio ad; with `pod`, an ad
/// break of several videos. `load()`, wait for `videoAdDidLoad`, then `show(from:)`. One ad (or break) is shown once.
@MainActor
public final class DecenterAdsVideoAd {
    private static let loadTimeout: TimeInterval = 10
    private static let defaultTTL = 1800

    public weak var delegate: DecenterAdsVideoAdDelegate?
    public let placementId: String
    public let isRewarded: Bool
    public let isAudioOnly: Bool
    /// Ask for an ad break instead of a single video. Set before `load()`; not used for audio.
    public var pod: DecenterAdsVideoPod?

    private struct Item {
        let response: AdResponse
        let vast: VASTAd
    }

    private var items: [Item] = []
    private var player: AVQueuePlayer?
    private var statusObservation: NSKeyValueObservation?
    private var loadTimer: Timer?
    private var controller: VideoAdController?
    private var expiresAt = Date.distantPast
    private var ready = false
    private var isLoading = false

    public init(placementId: String, rewarded: Bool = false, audioOnly: Bool = false) {
        self.placementId = placementId
        isRewarded = rewarded
        isAudioOnly = audioOnly
    }

    private var placementType: String {
        if isAudioOnly { return "audio" }
        return isRewarded ? "rewarded" : "video"
    }

    /// Loaded, not expired, and for non-rewarded video the admin's frequency cap allows a show now.
    public var isReady: Bool {
        ready && controller == nil && Date() < expiresAt && capReason() == nil
    }

    /// Number of videos loaded: 1, or the videos of the pod that can really play.
    public var adCount: Int { items.count }

    /// Rewarded video is asked for by the user, so only the other kinds are capped.
    private func capReason() -> String? {
        guard !isRewarded else { return nil }
        return RemoteConfigStore.shared.pacing.blockReason(now: Date(), rules: RemoteConfigStore.shared.current.fullscreen)
    }

    public func load() {
        guard !isLoading, controller == nil else { return }
        if ready, Date() < expiresAt {
            // already loaded: keep it, and tell the caller again
            DispatchQueue.main.async { [weak self] in
                if let self = self { self.delegate?.videoAdDidLoad(self) }
            }
            return
        }
        isLoading = true
        ready = false
        AdClient.loadAd(placementId: placementId, type: placementType, pod: isAudioOnly ? nil : pod) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let response):
                let entries = (response.pod ?? [response]).filter { $0.ad.vast != nil }
                guard !entries.isEmpty else {
                    self.fail(.badResponse(200))
                    return
                }
                let ttl = entries.map { $0.ttl ?? Self.defaultTTL }.min() ?? Self.defaultTTL
                self.expiresAt = Date().addingTimeInterval(TimeInterval(ttl))
                self.resolve(entries, resolved: [])
            case .failure(let error):
                self.fail(error)
            }
        }
    }

    /// Resolves the VAST of every video in turn; one that cannot be resolved is left out of the break.
    private func resolve(_ entries: [AdResponse], resolved: [Item]) {
        guard let next = entries.first else {
            if resolved.isEmpty {
                fail(.rendering)
            } else {
                prepare(resolved)
            }
            return
        }
        guard let xml = next.ad.vast?.data(using: .utf8) else {
            resolve(Array(entries.dropFirst()), resolved: resolved)
            return
        }
        VASTLoader.resolve(xml: xml, audio: isAudioOnly) { result in
            Task { @MainActor [weak self] in
                guard let self = self, self.isLoading else { return }
                switch result {
                case .success(let vast):
                    self.resolve(Array(entries.dropFirst()), resolved: resolved + [Item(response: next, vast: vast)])
                case .failure:
                    DecenterAds.log("video \(next.requestId) left out: VAST could not be resolved")
                    self.resolve(Array(entries.dropFirst()), resolved: resolved)
                }
            }
        }
    }

    /// Reports the ad as loaded only once the player can really start the first video.
    private func prepare(_ loaded: [Item]) {
        items = loaded
        if loaded.count > 1 {
            DecenterAds.log("ad pod: \(loaded.count) videos, \(Int(loaded.reduce(0) { $0 + $1.vast.duration })) s")
        }
        // a queue: the next video buffers while the current one plays
        let player = AVQueuePlayer(items: loaded.map { AVPlayerItem(url: $0.vast.mediaURL) })
        player.actionAtItemEnd = .pause
        self.player = player
        guard let first = player.items().first else { return fail(.rendering) }
        statusObservation = first.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            let status = item.status
            Task { @MainActor in self?.onStatus(status) }
        }
        loadTimer = Timer.scheduledTimer(withTimeInterval: Self.loadTimeout, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.onStatus(.failed) }
        }
    }

    private func onStatus(_ status: AVPlayerItem.Status) {
        guard isLoading, status != .unknown else { return }
        loadTimer?.invalidate()
        statusObservation = nil
        if status == .readyToPlay {
            isLoading = false
            ready = true
            delegate?.videoAdDidLoad(self)
        } else {
            if let first = items.first {
                VASTLoader.fireErrors(first.vast.errors, code: VASTError.playback.rawValue)
            }
            fail(.rendering)
        }
    }

    private func fail(_ error: DecenterAdsError) {
        DecenterAds.log("video failed: \(error)")
        isLoading = false
        reset()
        delegate?.videoAd(self, didFailWith: error)
    }

    public func show(from viewController: UIViewController) {
        guard ready, let player = player, !items.isEmpty, controller == nil else {
            delegate?.videoAd(self, didFailWith: .notReady)
            return
        }
        guard Date() < expiresAt else {
            reset()
            delegate?.videoAd(self, didFailWith: .expired)
            return
        }
        guard let presenter = viewController.adPresenter else {
            DecenterAds.log("video not shown: the view controller is not on screen")
            delegate?.videoAd(self, didFailWith: .notReady)
            return
        }
        if let reason = capReason() {
            DecenterAds.log("video not shown: \(reason)")
            delegate?.videoAd(self, didFailWith: .frequencyCapped(reason))
            return
        }
        if !isRewarded {
            RemoteConfigStore.shared.pacing.recordShow(now: Date())
        }
        let count = items.count
        let playable = items.enumerated().map { index, item -> VideoAdController.Item in
            let response = item.response
            return VideoAdController.Item(
                ad: item.vast, info: response.info, skadn: response.ad.skadn,
                onImpression: { [weak self] in
                    AdClient.fire(response.trackers?.win, label: "win")
                    AdClient.fire(response.trackers?.billing, label: "billing")
                    AdClient.fire(response.trackers?.impression, label: "impression")
                    guard let self = self else { return }
                    if count > 1 { self.delegate?.videoAd(self, podAdDidStart: index, of: count) }
                    self.delegate?.videoAdDidRecordImpression(self)
                },
                onClick: { [weak self] in
                    AdClient.fire(response.trackers?.click, label: "click")
                    if let self = self { self.delegate?.videoAdDidClick(self) }
                }
            )
        }
        let controller = VideoAdController(items: playable, player: player, rewarded: isRewarded)
        controller.placementId = placementId
        controller.onReward = { [weak self] in
            if let self = self { self.delegate?.videoAdDidEarnReward(self) }
        }
        controller.onClose = { [weak self, weak controller] in
            controller?.tearDown()
            guard let self = self else { return }
            self.reset()
            self.delegate?.videoAdDidDismiss(self)
        }
        self.controller = controller
        presenter.present(controller, animated: true)
    }

    private func reset() {
        loadTimer?.invalidate()
        statusObservation = nil
        player = nil
        items = []
        controller = nil
        ready = false
    }
}
