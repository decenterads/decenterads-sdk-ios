# Changelog

## [1.0.1] - 2026-12-18

### Added
- `DecenterAds.isStarted` reports whether the SDK has been initialized.

### Changed
- `start` no longer requires a `serverURL`. It defaults to the DecenterAds server
  (`https://sdk.dcntr-ads.com`); pass one only to point the SDK elsewhere.

## [1.0.0] - 2026-12-01

First public release.

### Added
- Ad formats: banner (320x50, 300x250, 728x90), interstitial, video, rewarded video,
  video ad pods (2-6 videos per break), audio, native.
- HTML and MRAID 2.0 creatives; VAST 2-4 for video.
- SKAdNetwork reporting.
- Remote control from the SSP admin: formats, placements, banner refresh, frequency caps,
  timeouts and debug logs, applied without a new build.
- "Why this ad?" panel and ad reporting on every ad.
- SDK Doctor (`DecenterAds.runDoctor`) and stable numeric error codes (204, 1000-1010), the same
  numbers as on Android.
- Optional `DecenterAdsConsent` product: Google UMP consent form for GDPR and US states.
- `DecenterAds.start` refuses to run in app extensions and App Clips, and over plain http in Release.
