import AVFoundation
import UIKit

/// Full-screen VAST player for one video or an ad pod. Skippable ads show Skip at the skip offset (in a pod it moves
/// on to the next video); rewarded video can always be closed after a confirmation and rewards after the last video.
/// A stalled video gets a close button, a video that cannot play is left out.
@MainActor
final class VideoAdController: UIViewController {
    struct Item {
        let ad: VASTAd
        let info: DecenterAdsAdInfo?
        let skadn: SKAdParameters?
        let onImpression: () -> Void
        let onClick: () -> Void
    }

    private static let stallTimeout: TimeInterval = 8

    private let items: [Item]
    private let player: AVQueuePlayer
    private let rewarded: Bool
    private let playerLayer = AVPlayerLayer()
    private let countdown = UILabel()
    private let podLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let muteButton = UIButton(type: .system)
    private let learnMoreButton = UIButton(type: .system)
    private let adLabel = makeAdLabel()
    private let infoButton = AdInfoButton()
    private static let buttonSize: CGFloat = 44
    /// App Review 2.5.18: a close/skip button must be easy to reach, so no video holds the user longer than this
    /// (rewarded video can always be closed, after a confirmation that the reward is lost).
    static let maxSkipDelay: TimeInterval = 5

    private var index = 0
    private var timeObserver: Any?
    private var observers: [NSObjectProtocol] = []
    private var firedEvents = Set<String>()
    private var started = false
    private var allDone = false
    private var clicked = false
    private var stallTimer: Timer?

    var placementId = ""
    var onReward: (() -> Void)?
    var onClose: (() -> Void)?

    private var item: Item { items[index] }
    private var isLast: Bool { index >= items.count - 1 }

    init(items: [Item], player: AVQueuePlayer, rewarded: Bool) {
        self.items = items
        self.player = player
        self.rewarded = rewarded
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }
    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspect
        view.layer.addSublayer(playerLayer)

        style(closeButton, title: "✕")
        closeButton.accessibilityLabel = SDKText.t("close")
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        style(muteButton, title: "🔊")
        muteButton.addTarget(self, action: #selector(muteTapped), for: .touchUpInside)

        countdown.textColor = .white
        countdown.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        countdown.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(countdown)
        podLabel.textColor = .white
        podLabel.font = .systemFont(ofSize: 12)
        podLabel.translatesAutoresizingMaskIntoConstraints = false
        podLabel.isHidden = items.count < 2
        view.addSubview(podLabel)
        view.addSubview(adLabel)
        infoButton.addTarget(self, action: #selector(infoTapped), for: .touchUpInside)
        view.addSubview(infoButton)

        learnMoreButton.setTitle(SDKText.t("learn_more"), for: .normal)
        learnMoreButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        learnMoreButton.tintColor = .white
        learnMoreButton.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        learnMoreButton.layer.cornerRadius = 18
        learnMoreButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        learnMoreButton.translatesAutoresizingMaskIntoConstraints = false
        learnMoreButton.addTarget(self, action: #selector(learnMoreTapped), for: .touchUpInside)
        view.addSubview(learnMoreButton)

        NSLayoutConstraint.activate([
            closeButton.widthAnchor.constraint(equalToConstant: Self.buttonSize),
            closeButton.heightAnchor.constraint(equalToConstant: Self.buttonSize),
            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            closeButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            muteButton.widthAnchor.constraint(equalToConstant: Self.buttonSize),
            muteButton.heightAnchor.constraint(equalToConstant: Self.buttonSize),
            muteButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            muteButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            adLabel.leadingAnchor.constraint(equalTo: muteButton.trailingAnchor, constant: 10),
            adLabel.centerYAnchor.constraint(equalTo: muteButton.centerYAnchor),
            podLabel.leadingAnchor.constraint(equalTo: adLabel.trailingAnchor, constant: 8),
            podLabel.centerYAnchor.constraint(equalTo: muteButton.centerYAnchor),
            infoButton.widthAnchor.constraint(equalToConstant: 22),
            infoButton.heightAnchor.constraint(equalToConstant: 22),
            infoButton.leadingAnchor.constraint(equalTo: podLabel.trailingAnchor, constant: 10),
            infoButton.centerYAnchor.constraint(equalTo: muteButton.centerYAnchor),
            countdown.centerYAnchor.constraint(equalTo: muteButton.centerYAnchor),
            countdown.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -12),
            learnMoreButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            learnMoreButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
        ])
        showItemUI()
        observePlayback()
    }

    /// Buttons and labels for the video at `index`.
    private func showItemUI() {
        if items.count > 1 { podLabel.text = String(format: SDKText.t("pod_counter"), index + 1, items.count) }
        learnMoreButton.isHidden = item.ad.clickThrough == nil
        infoButton.isHidden = item.info == nil
        // skippable: hidden until the skip offset; rewarded: always there, closing asks first
        closeButton.isHidden = !rewarded
        closeButton.setTitle(!rewarded && !isLast ? "»" : "✕", for: .normal)
    }

    private func style(_ button: UIButton, title: String) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        button.layer.cornerRadius = Self.buttonSize / 2
        button.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(button)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        player.play()
        armStallTimer()
    }

    private func armStallTimer() {
        stallTimer?.invalidate()
        stallTimer = Timer.scheduledTimer(withTimeInterval: Self.stallTimeout, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.closeButton.isHidden = false }
        }
    }

    private func observePlayback() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let seconds = time.seconds
            MainActor.assumeIsolated { self?.onProgress(seconds) }
        }
        let center = NotificationCenter.default
        func observe(_ name: Notification.Name, _ action: @escaping @MainActor (VideoAdController, Notification) -> Void) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    if let self = self { action(self, note) }
                }
            })
        }
        // only the item now playing counts: the queue holds the next ones too
        observe(.AVPlayerItemDidPlayToEndTime) { controller, note in
            if (note.object as? AVPlayerItem) === controller.player.currentItem { controller.onVideoEnded() }
        }
        observe(.AVPlayerItemFailedToPlayToEndTime) { controller, note in
            if (note.object as? AVPlayerItem) === controller.player.currentItem { controller.onPlaybackFailed() }
        }
        observe(UIApplication.didEnterBackgroundNotification) { controller, _ in
            controller.track("pause")
            controller.player.pause()
        }
        observe(UIApplication.didBecomeActiveNotification) { controller, _ in
            guard !controller.allDone, controller.isViewLoaded, controller.view.window != nil else { return }
            controller.player.play()
        }
    }

    private func onProgress(_ time: TimeInterval) {
        guard time > 0, !allDone else { return }
        armStallTimer()
        if !started {
            started = true
            AdClient.fire(item.ad.impressions.map(Self.expand), label: "vast impression")
            track("creativeView")
            track("start")
            item.onImpression()
        }
        let duration = effectiveDuration
        if duration > 0 {
            if time >= duration * 0.25 { track("firstQuartile") }
            if time >= duration * 0.5 { track("midpoint") }
            if time >= duration * 0.75 { track("thirdQuartile") }
        }
        if !rewarded {
            // VAST skip offset, but never more than maxSkipDelay; non-skippable video gets the same limit
            let skip = min(item.ad.skipOffset ?? Self.maxSkipDelay, Self.maxSkipDelay)
            let left = Int((skip - time).rounded(.up))
            countdown.text = left > 0 ? String(format: SDKText.t("skip_in"), left) : nil
            if left <= 0 { closeButton.isHidden = false }
        } else {
            // the whole break: what is left of this video plus the ones after it
            let rest = items.dropFirst(index + 1).reduce(0) { $0 + $1.ad.duration }
            let left = Int((duration - time + rest).rounded(.up))
            countdown.text = left > 0 ? "\(left)" : nil
        }
    }

    private var effectiveDuration: TimeInterval {
        let real = player.currentItem?.duration.seconds ?? 0
        return real.isFinite && real > 0 ? real : item.ad.duration
    }

    private func onVideoEnded() {
        track("complete")
        if isLast { onAllEnded() } else { next() }
    }

    /// Moves on to the next video of the pod; it has been buffering in the queue.
    private func next() {
        guard !isLast else { return onAllEnded() }
        index += 1
        firedEvents.removeAll()
        started = false
        clicked = false
        countdown.text = nil
        showItemUI()
        player.advanceToNextItem()
        player.play()
        armStallTimer()
    }

    private func onAllEnded() {
        guard !allDone else { return }
        allDone = true
        countdown.text = nil
        closeButton.setTitle("✕", for: .normal)
        closeButton.isHidden = false
        stallTimer?.invalidate()
        if rewarded { onReward?() }
    }

    private func onPlaybackFailed() {
        VASTLoader.fireErrors(item.ad.errors, code: VASTError.playback.rawValue)
        // a video that cannot play is left out of the break
        if isLast { closeButton.isHidden = false } else { next() }
    }

    private func track(_ event: String) {
        guard firedEvents.insert(event).inserted else { return }
        AdClient.fire(item.ad.tracking[event]?.map(Self.expand), label: "vast \(event)")
    }

    /// Fills the VAST macros that matter to the receivers.
    private static func expand(_ url: String) -> String {
        url.replacingOccurrences(of: "[CACHEBUSTING]", with: String(Int.random(in: 10_000_000...99_999_999)))
            .replacingOccurrences(of: "[TIMESTAMP]", with: ISO8601DateFormatter().string(from: Date()))
    }

    @objc private func muteTapped() {
        player.isMuted.toggle()
        muteButton.setTitle(player.isMuted ? "🔇" : "🔊", for: .normal)
        track(player.isMuted ? "mute" : "unmute")
        firedEvents.remove(player.isMuted ? "unmute" : "mute")
    }

    @objc private func learnMoreTapped() {
        guard let url = item.ad.clickThrough else { return }
        if !clicked {
            clicked = true
            AdClient.fire(item.ad.clickTrackers.map(Self.expand), label: "vast click")
            item.onClick()
        }
        AdClickRouter.open(url, skadn: item.skadn, from: view)
    }

    @objc private func infoTapped() {
        player.pause()
        // a reported video is not shown again: the break moves on, or ends
        AdInfoViewController.present(info: item.info, placementId: placementId, from: self) { [weak self] in
            guard let self = self else { return }
            if self.isLast { self.closeNow() } else { self.next() }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if started, !allDone { player.play() }
    }

    @objc private func closeTapped() {
        if allDone { return closeNow() }
        if !rewarded {
            // skippable: skip this video; the last one closes the break
            track("skip")
            return isLast ? closeNow() : next()
        }
        player.pause()
        let alert = UIAlertController(title: SDKText.t("reward_close_title"), message: SDKText.t("reward_close_text"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: SDKText.t("keep_watching"), style: .cancel) { [weak self] _ in self?.player.play() })
        alert.addAction(UIAlertAction(title: SDKText.t("close_anyway"), style: .destructive) { [weak self] _ in self?.closeNow() })
        present(alert, animated: true)
    }

    private func closeNow() {
        if !allDone { track("skip") }
        player.pause()
        stallTimer?.invalidate()
        guard presentingViewController != nil else { return finish() }
        dismiss(animated: true) { self.finish() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // the app dismissed the screens under the ad
        if isBeingDismissed || presentingViewController == nil {
            player.pause()
            stallTimer?.invalidate()
            finish()
        }
    }

    private var finished = false

    private func finish() {
        guard !finished else { return }
        finished = true
        onClose?()
    }

    func tearDown() {
        if let timeObserver = timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        player.removeAllItems()
    }
}
