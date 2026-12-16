import Foundation
import Network
import UIKit
import WebKit
import AdSupport
import AppTrackingTransparency

/// Collects the device data sent with every ad request.
/// The IP and geo are not collected here: the SSP takes the IP from the connection.
@MainActor
final class DeviceInfo {
    static let shared = DeviceInfo()

    private let pathMonitor = NWPathMonitor()
    private var userAgent: String?
    private var uaWebView: WKWebView?
    private var uaWaiters: [@MainActor () -> Void] = []

    private init() {}

    func prepare() {
        pathMonitor.start(queue: DispatchQueue(label: "ownsdk.network"))
        loadUserAgent()
    }

    /// nil before start(): the path monitor is not running yet.
    var isOnline: Bool? {
        pathMonitor.currentPath.status == .satisfied
    }

    private func connectionType() -> String {
        let path = pathMonitor.currentPath
        if path.status != .satisfied { return "none" }
        if path.usesInterfaceType(.wifi) { return "wifi" }
        if path.usesInterfaceType(.cellular) { return "cellular" }
        if path.usesInterfaceType(.wiredEthernet) { return "ethernet" }
        return "unknown"
    }

    /// The real WebKit user agent - the one the creative will load with.
    private func loadUserAgent() {
        guard userAgent == nil, uaWebView == nil else { return }
        let webView = WKWebView(frame: .zero)
        uaWebView = webView
        webView.evaluateJavaScript("navigator.userAgent") { [weak self] result, _ in
            Task { @MainActor in
                self?.userAgent = result as? String
                self?.uaWebView = nil
                self?.flushUserAgentWaiters()
            }
        }
    }

    /// Runs `action` once the real user agent is known, or after `timeout` if WebKit does not answer.
    /// A request with the fallback UA would not match the UA the creative loads with.
    func whenUserAgentReady(timeout: TimeInterval = 1.5, _ action: @escaping @MainActor () -> Void) {
        guard userAgent == nil else {
            action()
            return
        }
        uaWaiters.append(action)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            self?.flushUserAgentWaiters()
        }
    }

    private func flushUserAgentWaiters() {
        let waiters = uaWaiters
        uaWaiters = []
        waiters.forEach { $0() }
    }

    func snapshot(allowIdentifiers: Bool) -> AdRequest.Device {
        let screen = UIScreen.main
        let idiom = UIDevice.current.userInterfaceIdiom
        let atts = Self.trackingStatus()
        let idfa = allowIdentifiers && atts == 3 ? ASIdentifierManager.shared().advertisingIdentifier.uuidString : nil

        return AdRequest.Device(
            type: idiom == .pad ? "tablet" : "phone",
            model: Self.hardwareModel(),
            osv: UIDevice.current.systemVersion,
            language: Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en",
            country: Locale.current.regionCode,
            utcOffset: TimeZone.current.secondsFromGMT() / 60,
            screenW: Int(screen.bounds.width),
            screenH: Int(screen.bounds.height),
            scale: Double(screen.scale),
            connection: connectionType(),
            ua: userAgent ?? Self.fallbackUserAgent(),
            idfa: idfa,
            atts: atts,
            idfv: allowIdentifiers ? UIDevice.current.identifierForVendor?.uuidString : nil
        )
    }

    /// ATT status as in OpenRTB device.ext.atts: 0 not determined, 1 restricted, 2 denied, 3 authorized.
    /// The SDK never shows the ATT prompt itself - the app decides when to ask.
    static func trackingStatus() -> Int {
        Int(ATTrackingManager.trackingAuthorizationStatus.rawValue)
    }

    /// e.g. "iPhone16,1"; on the simulator - the simulated model.
    static func hardwareModel() -> String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    private static func fallbackUserAgent() -> String {
        let osv = UIDevice.current.systemVersion.replacingOccurrences(of: ".", with: "_")
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(osv) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
    }
}
