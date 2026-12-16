# Video ad pods

An ad break of 2-6 videos in one request. Each video is sold and counted separately; the user sees "Ad 2 of 3".

```swift
let adBreak = DecenterAdsVideoAd(placementId: "mid_roll")        // or rewarded: true
adBreak.pod = DecenterAdsVideoPod(maxAds: 3, maxDurationSec: 60)
adBreak.delegate = self
adBreak.load()
// videoAdDidLoad: adBreak.adCount videos are ready
adBreak.show(from: viewController)
```

| Delegate call | When |
|---|---|
| `videoAd(_:podAdDidStart:of:)` | a video of the break started (index from 0) |
| `videoAdDidRecordImpression` | once per video |
| `videoAdDidEarnReward` | rewarded: after the last video |
| `videoAdDidDismiss` | the break closed |

Skippable pods: after the skip offset (at most 5 s) the button moves on to the next video; on the last one it closes.
Rewarded pods: the close button is always there, closing asks first and gives no reward. A video that cannot play is
left out. The SSP fills the break from all partners (OpenRTB 2.6 pod, or one imp per slot for older versions) and
never puts the same advertiser in twice.
