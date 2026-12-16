import SwiftUI
import AppTrackingTransparency
import DecenterAds
import DecenterAdsConsent

struct ContentView: View {
    @StateObject private var model = BannerModel()

    var body: some View {
        VStack(spacing: 16) {
            Text("DecenterAds Demo").font(.title2.bold())
            Text(sspURL.absoluteString).font(.footnote).foregroundColor(.secondary)

            BannerContainer(model: model)
                .frame(width: 320, height: 50)
                .background(Color.gray.opacity(0.15))

            HStack {
                Button("Load ad") { model.load() }
                    .buttonStyle(.borderedProminent)
                Button("Interstitial") { model.loadInterstitial() }
                    .buttonStyle(.bordered)
                Button("Ask ATT") {
                    ATTrackingManager.requestTrackingAuthorization { status in
                        Task { @MainActor in model.add("ATT status: \(status.rawValue)") }
                    }
                }
                .buttonStyle(.bordered)
            }

            HStack {
                Button("Video") { model.loadVideo() }.buttonStyle(.bordered)
                Button("Rewarded") { model.loadRewarded() }.buttonStyle(.bordered)
                Button("Native") { model.loadNative() }.buttonStyle(.bordered)
                Button("Audio") { model.loadAudio() }.buttonStyle(.bordered)
            }

            HStack {
                Button("Pod x3") { model.loadPod() }.buttonStyle(.bordered)
                Button("Rewarded pod") { model.loadRewardedPod() }.buttonStyle(.bordered)
                Button("Doctor") { model.runDoctor() }.buttonStyle(.bordered)
                Button("Consent") { model.gatherConsent() }.buttonStyle(.bordered)
            }

            NativeContainer(model: model).frame(height: 96).padding(.horizontal)

            List(model.events.reversed(), id: \.self) { Text($0).font(.footnote.monospaced()) }
        }
        .padding(.top, 24)
        .onAppear {
            model.load()
            switch ProcessInfo.processInfo.environment["DEMO_AUTO"] {
            case "video": model.loadVideo()
            case "rewarded": model.loadRewarded()
            case "native": model.loadNative()
            case "audio": model.loadAudio()
            case "interstitial": model.loadInterstitial()
            case "pod": model.loadPod()
            case "rewarded_pod": model.loadRewardedPod()
            case "doctor": model.runDoctor()
            case "consent": DispatchQueue.main.asyncAfter(deadline: .now() + 1) { model.gatherConsent() }
            case "info": DispatchQueue.main.asyncAfter(deadline: .now() + 4) { model.banner.presentAdInfo() }
            default: break
            }
        }
    }
}

@MainActor
final class BannerModel: ObservableObject, DecenterAdsBannerViewDelegate, DecenterAdsInterstitialDelegate, DecenterAdsVideoAdDelegate, DecenterAdsNativeAdDelegate {
    @Published var events: [String] = []
    let banner = DecenterAdsBannerView(placementId: "home_banner", size: .banner320x50)
    let interstitial = DecenterAdsInterstitial(placementId: "demo_interstitial")
    let video = DecenterAdsVideoAd(placementId: "demo_video")
    let rewarded = DecenterAdsVideoAd(placementId: "demo_rewarded", rewarded: true)
    let native = DecenterAdsNativeAd(placementId: "demo_native")
    let audio = DecenterAdsVideoAd(placementId: "demo_audio", audioOnly: true)
    // an ad break of up to 3 videos, 45 s in all
    let pod: DecenterAdsVideoAd = {
        let ad = DecenterAdsVideoAd(placementId: "demo_video")
        ad.pod = DecenterAdsVideoPod(maxAds: 3, maxDurationSec: 45)
        return ad
    }()
    let rewardedPod: DecenterAdsVideoAd = {
        let ad = DecenterAdsVideoAd(placementId: "demo_rewarded", rewarded: true)
        ad.pod = DecenterAdsVideoPod(maxAds: 2, maxDurationSec: 30)
        return ad
    }()
    let nativeView = NativeAdView()

    init() {
        banner.delegate = self
        interstitial.delegate = self
        video.delegate = self
        rewarded.delegate = self
        audio.delegate = self
        pod.delegate = self
        rewardedPod.delegate = self
        native.delegate = self
    }

    func load() {
        add("loading…")
        banner.load()
    }

    func loadInterstitial() {
        add("interstitial loading…")
        interstitial.load()
    }

    func loadVideo() { add("video loading…"); video.load() }
    func loadRewarded() { add("rewarded loading…"); rewarded.load() }
    func loadNative() { add("native loading…"); native.load() }
    func loadAudio() { add("audio loading…"); audio.load() }
    func loadPod() { add("pod loading…"); pod.load() }
    func loadRewardedPod() { add("rewarded pod loading…"); rewardedPod.load() }

    func runDoctor() {
        DecenterAds.runDoctor { report in
            print("[demo] doctor\n\(report.json)")
            self.add("doctor: \(report.status.rawValue), \(report.checks.count) checks")
        }
    }

    /// The consent form as an EEA user sees it; reset first so it shows every time in the demo.
    func gatherConsent() {
        guard let root = root else { return }
        DecenterAdsConsent.reset()
        DecenterAdsConsent.gather(from: root, options: .init(debugGeography: .eea)) { result in
            print("[demo] consent: \(result)")
            self.add("consent: \(result)")
        }
    }

    private var root: UIViewController? {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.rootViewController
    }

    func videoAd(_ ad: DecenterAdsVideoAd, podAdDidStart index: Int, of count: Int) {
        add("pod video \(index + 1) of \(count) started")
        print("[demo] pod video \(index + 1) of \(count) started")
    }

    func videoAdDidLoad(_ ad: DecenterAdsVideoAd) {
        add(ad.adCount > 1 ? "pod loaded: \(ad.adCount) videos" : "video loaded")
        if let root = root { ad.show(from: root) }
    }
    func videoAd(_ ad: DecenterAdsVideoAd, didFailWith error: DecenterAdsError) { add("video failed: \(error)") }
    func videoAdDidRecordImpression(_ ad: DecenterAdsVideoAd) { add("video impression") }
    func videoAdDidEarnReward(_ ad: DecenterAdsVideoAd) { add("REWARD earned"); print("[demo] REWARD earned (\(ad.adCount) videos)") }
    func videoAdDidDismiss(_ ad: DecenterAdsVideoAd) { add("video closed") }

    func nativeAdDidLoad(_ ad: DecenterAdsNativeAd) {
        add("native loaded")
        if let assets = ad.assets { nativeView.show(assets) }
        ad.register(view: nativeView)
    }
    func nativeAd(_ ad: DecenterAdsNativeAd, didFailWith error: DecenterAdsError) { add("native failed: \(error)") }
    func nativeAdDidRecordImpression(_ ad: DecenterAdsNativeAd) { add("native impression") }
    func nativeAdDidClick(_ ad: DecenterAdsNativeAd) { add("native click") }

    func add(_ event: String) {
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        events.append("\(time)  \(event)")
    }

    func bannerDidLoad(_ banner: DecenterAdsBannerView) { add("loaded") }
    func banner(_ banner: DecenterAdsBannerView, didFailWith error: DecenterAdsError) { add("failed: \(error)") }
    func bannerDidRecordImpression(_ banner: DecenterAdsBannerView) { add("impression") }
    func bannerDidClick(_ banner: DecenterAdsBannerView) { add("click") }

    func interstitialDidLoad(_ interstitial: DecenterAdsInterstitial) {
        add("interstitial loaded")
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        if let root = scene?.windows.first?.rootViewController {
            interstitial.show(from: root)
        }
    }
    func interstitial(_ interstitial: DecenterAdsInterstitial, didFailWith error: DecenterAdsError) { add("interstitial failed: \(error)") }
    func interstitialDidRecordImpression(_ interstitial: DecenterAdsInterstitial) { add("interstitial impression") }
    func interstitialDidDismiss(_ interstitial: DecenterAdsInterstitial) { add("interstitial closed") }
}

struct BannerContainer: UIViewRepresentable {
    let model: BannerModel

    func makeUIView(context: Context) -> DecenterAdsBannerView { model.banner }
    func updateUIView(_ uiView: DecenterAdsBannerView, context: Context) {}
}

/// The app's own layout for a native ad.
final class NativeAdView: UIView {
    private let title = UILabel()
    private let body = UILabel()
    private let badge = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemBackground
        layer.cornerRadius = 12
        title.font = .boldSystemFont(ofSize: 16)
        body.font = .systemFont(ofSize: 13)
        body.numberOfLines = 2
        badge.font = .systemFont(ofSize: 11)
        badge.textColor = .secondaryLabel
        let stack = UIStackView(arrangedSubviews: [badge, title, body])
        stack.axis = .vertical
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ assets: DecenterAdsNativeAssets) {
        badge.text = "Ad · \(assets.sponsoredBy ?? "")"
        title.text = assets.title
        body.text = assets.body
    }
}

struct NativeContainer: UIViewRepresentable {
    let model: BannerModel
    func makeUIView(context: Context) -> NativeAdView { model.nativeView }
    func updateUIView(_ uiView: NativeAdView, context: Context) {}
}
