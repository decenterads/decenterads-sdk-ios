import SwiftUI
import DecenterAds

/// SSP address. Simulator: 127.0.0.1 works. Real iPhone: the Mac's LAN IP (System Settings > Wi-Fi > Details),
/// the phone and the Mac on the same Wi-Fi.
let sspURL = URL(string: ProcessInfo.processInfo.environment["SSP_URL"] ?? "http://127.0.0.1:8080")!

@main
struct DecenterAdsDemoApp: App {
    init() {
        DecenterAds.debugLogging = true
        DecenterAds.start(appKey: "demo-app-key", serverURL: sspURL)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
