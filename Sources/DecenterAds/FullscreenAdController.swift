import UIKit

/// Shows an ad over the whole screen: interstitials and expanded MRAID banners.
/// The close button is always ours, so a creative cannot trap the user. App Review 2.5.18: the ad is labelled
/// "Ad", the close button is 44×44 pt and visible from the start (as a countdown until it can be used),
/// and "Why this ad?" is one tap away.
@MainActor
final class FullscreenAdController: UIViewController {
    /// The admin cannot delay the close button longer than this.
    static let maxCloseDelay: TimeInterval = 5
    private static let buttonSize: CGFloat = 44

    private let adView: AdWebView
    private let closeDelay: TimeInterval
    /// Fixed-size creative, centered and scaled to the screen. nil: the ad fills the screen (expanded MRAID).
    private let creativeSize: CGSize?
    private let closeButton = UIButton(type: .system)
    private let adLabel = makeAdLabel()
    private let infoButton = AdInfoButton()
    private var countdownTimer: Timer?
    private var remaining = 0
    var adInfo: DecenterAdsAdInfo?
    var placementId = ""
    var onAppear: (() -> Void)?
    var onClose: (() -> Void)?
    /// Called after the user reported the ad from "Why this ad?".
    var onReported: (() -> Void)?

    init(adView: AdWebView, closeDelay: TimeInterval, creativeSize: CGSize? = nil) {
        self.adView = adView
        self.closeDelay = min(max(closeDelay, 0), Self.maxCloseDelay)
        self.creativeSize = creativeSize
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        adView.removeFromSuperview()
        adView.autoresizingMask = []
        adView.translatesAutoresizingMaskIntoConstraints = true
        view.addSubview(adView)

        closeButton.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 17, weight: .bold)
        closeButton.tintColor = .white
        closeButton.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        closeButton.layer.cornerRadius = Self.buttonSize / 2
        closeButton.layer.borderWidth = 1
        closeButton.layer.borderColor = UIColor.white.withAlphaComponent(0.5).cgColor
        closeButton.accessibilityLabel = SDKText.t("close")
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        view.addSubview(closeButton)

        view.addSubview(adLabel)
        infoButton.addTarget(self, action: #selector(infoTapped), for: .touchUpInside)
        view.addSubview(infoButton)
        infoButton.isHidden = adInfo == nil

        NSLayoutConstraint.activate([
            closeButton.widthAnchor.constraint(equalToConstant: Self.buttonSize),
            closeButton.heightAnchor.constraint(equalToConstant: Self.buttonSize),
            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            closeButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            adLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            adLabel.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            infoButton.widthAnchor.constraint(equalToConstant: 22),
            infoButton.heightAnchor.constraint(equalToConstant: 22),
            infoButton.leadingAnchor.constraint(equalTo: adLabel.trailingAnchor, constant: 12),
            infoButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
        ])
        infoButton.layer.cornerRadius = 11
        remaining = Int(closeDelay.rounded(.up))
        updateCloseButton()
    }

    private func updateCloseButton() {
        let ready = remaining <= 0
        closeButton.setTitle(ready ? "✕" : "\(remaining)", for: .normal)
        closeButton.isEnabled = ready
        closeButton.accessibilityValue = ready ? nil : "\(remaining)"
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = creativeSize ?? view.bounds.size
        let scale = creativeSize == nil ? 1 : min(view.bounds.width / size.width, view.bounds.height / size.height)
        adView.bounds = CGRect(origin: .zero, size: size)
        adView.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        adView.transform = CGAffineTransform(scaleX: scale, y: scale)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onAppear?()
        onAppear = nil
        guard remaining > 0, countdownTimer == nil else { return }
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self = self else { return timer.invalidate() }
                self.remaining -= 1
                self.updateCloseButton()
                if self.remaining <= 0 {
                    timer.invalidate()
                    self.countdownTimer = nil
                }
            }
        }
    }

    @objc private func closeTapped() {
        close()
    }

    @objc private func infoTapped() {
        AdInfoViewController.present(info: adInfo, placementId: placementId, from: self) { [weak self] in
            self?.close()
            self?.onReported?()
        }
    }

    /// Also called for mraid.close().
    func close() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        guard presentingViewController != nil else { return finish() }
        dismiss(animated: true) { self.finish() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // the app dismissed the screens under the ad
        if isBeingDismissed || presentingViewController == nil {
            countdownTimer?.invalidate()
            countdownTimer = nil
            finish()
        }
    }

    private var finished = false

    private func finish() {
        guard !finished else { return }
        finished = true
        onClose?()
    }
}

extension UIViewController {
    /// The controller that can present right now: the top of what is shown from this one. nil when it is off screen.
    var adPresenter: UIViewController? {
        guard viewIfLoaded?.window != nil else { return nil }
        var top = self
        while let next = top.presentedViewController, !next.isBeingDismissed {
            top = next
        }
        return top
    }
}
