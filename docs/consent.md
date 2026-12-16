# Consent form

`DecenterAdsConsent` (same package, separate product) shows Google's UMP consent form for GDPR and US-state laws. The
answer is written to the IAB keys (TCF v2, GPP) and DecenterAds reads it by itself. Apps with their own CMP do not need it.

SPM: add the `DecenterAdsConsent` product. CocoaPods: `pod 'DecenterAds/Consent'`.

Info.plist needs `GADApplicationIdentifier` (your AdMob app id), and the message must be published in the AdMob console
(Privacy & messaging).

```swift
import DecenterAdsConsent

DecenterAdsConsent.gather(from: viewController) { result in
    if result.canRequestAds { loadAds() }
    showPrivacyMenuItem(result.privacyOptionsRequired)
}

// "Privacy settings" menu item
DecenterAdsConsent.showPrivacyOptions(from: viewController) { _ in }
```

Testing: `DecenterAdsConsent.gather(from: vc, options: .init(debugGeography: .eea)) { _ in }`; the simulator is a test
device, a real one needs its id from the console in `testDeviceIdentifiers`.
