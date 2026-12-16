# Error codes

`DecenterAdsError.code` is stable and the same as on Android. `DecenterAdsErrorCode.describe(code)` gives the name.

| Code | Name | Case | Meaning |
|---|---|---|---|
| 204 | NO_FILL | `.noFill` | no demand for this request |
| 1000 | NOT_STARTED | `.notStarted` | `start` not called or refused |
| 1001 | HTTP_ERROR | `.badResponse` | server error status |
| 1002 | INVALID_RESPONSE | `.decoding` | response could not be read |
| 1005 | NETWORK_ERROR | `.network` | timeout, no connection |
| 1006 | RENDER_ERROR | `.rendering` | creative or video could not play |
| 1007 | NOT_READY | `.notReady` | `show` without a loaded ad |
| 1008 | EXPIRED | `.expired` | the loaded ad is too old |
| 1009 | DISABLED_REMOTELY | `.disabled` | switched off in the SSP admin, or `childDirected` is on |
| 1010 | FREQUENCY_CAPPED | `.frequencyCapped` | the admin's full-screen cap |
