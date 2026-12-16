# Releasing the iOS SDK (`DecenterAds`)

The version lives in:

- `Sources/DecenterAds/DecenterAds.swift` → `DecenterAds.version`
- `DecenterAds.podspec` → `s.version`
- `README.md` badge and install snippets
- `CHANGELOG.md`

The Git tag must be `v{VERSION}` (the podspec reads `:tag => "v#{s.version}"`).

## Before release

1. Build in Xcode (scheme `DecenterAds`, and the Demo app) on a simulator.
2. Lint the podspec:
   ```bash
   pod spec lint DecenterAds.podspec --allow-warnings
   ```
3. Check the four version locations above match.

## Tag and publish

1. Commit: `release: DecenterAds {VERSION}`.
2. Tag and push:
   ```bash
   git tag v{VERSION}
   git push origin main --tags
   ```
3. Create the GitHub Release from the tag; paste the CHANGELOG entry.
4. CocoaPods trunk (once the tag is pushed):
   ```bash
   pod trunk push DecenterAds.podspec --allow-warnings
   ```
   Swift Package Manager needs no extra step — the tag is the release.
