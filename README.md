# DecenterAds iOS SDK

![Platform](https://img.shields.io/badge/platform-iOS%2014%2B-lightgrey)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![SPM](https://img.shields.io/badge/SwiftPM-compatible-brightgreen)
![CocoaPods](https://img.shields.io/badge/CocoaPods-~%3E%201.0.1-brightgreen)
![License](https://img.shields.io/badge/license-MIT-blue)

Ad SDK for iOS. Banners (with refresh), interstitials, video, rewarded video, video ad
pods, audio and native ads; HTML and MRAID 2.0 creatives. Ads come from the DecenterAds
SSP, which runs an OpenRTB auction. The Swift module is `DecenterAds`.

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Quick start](#quick-start)
- [Ad formats](#ad-formats)
  - [Banner](#banner)
  - [Interstitial](#interstitial)
  - [Video and rewarded](#video-and-rewarded)
  - [Audio](#audio)
  - [Native](#native)
- [Targeting](#targeting)
- [SKAdNetwork](#skadnetwork)
- [Consent (GDPR / US states)](#consent-gdpr--us-states)
- [Remote control from the SSP](#remote-control-from-the-ssp)
- [Privacy](#privacy)
- [Error codes](#error-codes)
- [SDK Doctor](#sdk-doctor)
- [Demo app](#demo-app)
- [Troubleshooting](#troubleshooting)
- [Support](#support)
- [License](#license)
- [Changelog](#changelog)

## Features

- Formats: banner (320x50, 300x250, 728x90), interstitial, video, rewarded video, video
  ad pods, audio, native.
- HTML and MRAID 2.0 creatives; VAST 2-4 for video (inline and wrappers, progressive mp4).
- SKAdNetwork attribution.
- Remote control from the SSP admin: formats, placements, refresh and caps without a new build.
- "Why this ad?" panel and ad reporting on every ad.
- SDK Doctor: on-device integration self-check.
- Stable numeric error codes, the same on iOS and Android.
- Optional consent module (Google UMP) for GDPR and US state signals.
- No third-party dependencies in the core library.

## Requirements

- iOS 14.0+
- Xcode 15.0+
- Swift 5.9+
- Swift Package Manager or CocoaPods 1.10+

## Installation

### Swift Package Manager (recommended)

Xcode: File → Add Package Dependencies → `https://github.com/decenterads/decenterads-sdk-ios.git`,
then add the `DecenterAds` product (and `DecenterAdsConsent` if you need the consent form).

Or in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/decenterads/decenterads-sdk-ios.git", from: "1.0.1")
]
```

### CocoaPods

```ruby
platform :ios, '14.0'
use_frameworks!

target 'YourApp' do
  pod 'DecenterAds', '~> 1.0.1'
  pod 'DecenterAds/Consent' # optional, Google UMP consent form
end
```

Run `pod install`.

## Quick start

Call `start` once, e.g. in `application(_:didFinishLaunchingWithOptions:)`. The `appKey`
is issued by DecenterAds. The SDK talks to the DecenterAds server by default; pass a
`serverURL` only to point it elsewhere (https in Release builds).

```swift
import DecenterAds

DecenterAds.debugLogging = true // console logs while integrating
DecenterAds.start(appKey: "your-app-key")
```

`start` returns `false` and logs the reason when it refuses to run (app extension, App Clip,
or a plain-http server in a Release build); ads then fail with code `1000`.

## Ad formats

### Banner

SwiftUI:

```swift
DecenterAdsBanner(placementId: "home_banner").frame(width: 320, height: 50)
```

UIKit:

```swift
let banner = DecenterAdsBannerView(placementId: "home_banner", size: .banner320x50)
banner.delegate = self          // DecenterAdsBannerViewDelegate
banner.refreshInterval = 30     // seconds of visible time; 0 turns refresh off
view.addSubview(banner)
banner.load()
```

Sizes: `.banner320x50`, `.mrec300x250`, `.leaderboard728x90`.

### Interstitial

```swift
let interstitial = DecenterAdsInterstitial(placementId: "game_end")
interstitial.delegate = self
interstitial.load()
// after interstitialDidLoad, at a natural pause:
if interstitial.isReady { interstitial.show(from: viewController) }
```

### Video and rewarded

```swift
let ad = DecenterAdsVideoAd(placementId: "level_end", rewarded: true)
ad.delegate = self
ad.load()
// after videoAdDidLoad:
if ad.isReady { ad.show(from: viewController) }
// videoAdDidEarnReward fires only when the video played to the end
```

Video ad pods (2-6 videos in one break) via `ad.pod = DecenterAdsVideoPod(maxAds: 3, maxDurationSec: 60)`.
See [docs/pods.md](docs/pods.md).

### Audio

```swift
let ad = DecenterAdsVideoAd(placementId: "break", audioOnly: true)
```

Same calls as video; audio creatives from VAST or DAAST.

### Native

```swift
let ad = DecenterAdsNativeAd(placementId: "feed")
ad.delegate = self
ad.load()
// in nativeAdDidLoad: fill your view from ad.assets, mark it as an ad, then:
ad.register(view: myView)
```

## Targeting

```swift
DecenterAds.targeting.appKeywords = ["party game"]
DecenterAds.targeting.externalIds = [.init(source: "provider.com", id: "...")]
```

Personal values are dropped when the user's privacy choices forbid them.

## SKAdNetwork

List your networks in `SKAdNetworkItems` in `Info.plist`. The SDK reports them; a signed
bid opens the StoreKit sheet on click (fidelity 1). `storeurl` in the SSP needs the numeric
App Store id.

## Consent (GDPR / US states)

The optional `DecenterAdsConsent` product wraps Google's UMP form. The core SDK also reads the
IAB keys the app's CMP writes to `UserDefaults` (`IABTCF_*`, `IABUSPrivacy_String`,
`IABGPP_*`). See [docs/consent.md](docs/consent.md).

## Remote control from the SSP

`start` downloads `GET /v1/config` and caches it (15 min TTL). Per app on the SSP `/admin`
page you can, without a new build:

| Setting | Effect |
|---|---|
| Ads / a format / a placement off | no request; `didFailWith: .disabled(reason)` |
| Banner refresh | overrides `refreshInterval`; 0 = no refresh |
| Full-screen cap (interval, per launch) | `isReady` false, `show` fails with `.frequencyCapped` |
| Close-button delay, request timeout | applied to full-screen ads and ad requests |
| Debug logs | turns `[decenterads]` logs on without a build |

Only data is downloaded, never code.

## Privacy

- Impression: 1 continuous second at ≥50% on screen, once per ad. Interstitial: on appear.
- IDFA goes only to the tracking host in `NSPrivacyTrackingDomains` and only when ATT is
  authorized; Release builds never send it otherwise.
- With GDPR and no consent, or a US opt-out, IDFA and IDFV are not sent.
  `DecenterAds.childDirected = true` means no ads (COPPA).
- `PrivacyInfo.xcprivacy` ships with the SDK; App Store Connect privacy labels are the app's job.

## Error codes

Numeric `DecenterAdsError.code`, identical on Android (see [docs/errors.md](docs/errors.md)):
`204` no fill, `1000` not started, `1001` http, `1002` invalid response, `1005` network,
`1006` render, `1007` not ready, `1008` expired, `1009` disabled remotely, `1010` frequency capped.

## SDK Doctor

```swift
DecenterAds.runDoctor { report in print(report) }
```

Checks start, https, the tracking domain, ATT, SKAdNetwork ids, network, consent, the admin
switches and whether the SSP knows the app. Text and JSON report. See [docs/doctor.md](docs/doctor.md).

## Demo app

`Demo/DecenterAdsDemo.xcodeproj` — pick a simulator and Run. The banner loads on start; "Load ad"
reloads. Set `appKey` and `serverURL` in `Demo/DecenterAdsDemo/DecenterAdsDemoApp.swift` to your own.

## Troubleshooting

- **Ad not loading** — check `DecenterAds.start` returned `true`, the `appKey` exists in the SSP
  admin, the placement is on, and the network is reachable. Turn on `DecenterAds.debugLogging` or
  run the SDK Doctor.
- **No IDFA in requests** — expected without ATT authorization, or on a Release build without
  a `trackingURL`. This is contextual-ads-only, not a bug.
- **Full-screen `show` does nothing** — `isReady` is false (not loaded yet, expired, or
  frequency-capped by the admin).
- **http server refused in Release** — Release builds require https; use a Debug build for a
  local server.

## Support

Bugs and feature requests: GitHub Issues. Integration questions: support@decenterads.com.

## License

MIT — see [LICENSE](LICENSE).

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
