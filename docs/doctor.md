# SDK Doctor

```swift
DecenterAds.runDoctor { report in
    print(report)          // human-readable
    send(report.json)      // for support
}
```

With `DecenterAds.debugLogging = true` a Debug build prints the report once at start. The Doctor sends one config request
(app key, bundle id, SDK version), no personal data.

| Id | Flags |
|---|---|
| `init` | `start` not called or refused (extension, App Clip, http in Release) |
| `server.https` | plain http server (Debug only) |
| `server.tracking` | no trackingURL (no IDFA in Release) or a host other than the privacy-manifest tracking domain |
| `att.description`, `att.status` | no NSUserTrackingUsageDescription; the current ATT status |
| `skadnetwork` | no SKAdNetworkItems in Info.plist |
| `network` | device offline |
| `privacy` | childDirected; GDPR without consent; declined consent |
| `remote.*` | admin settings not loaded, ads off, test mode, formats or placements off |
| `server.app` | SSP unreachable, unknown app key, bundle id mismatch |

`report.passed` is false only on FAIL.
