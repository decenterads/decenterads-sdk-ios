import Foundation

/// Entry point. Call `DecenterAds.start(appKey:serverURL:)` once, e.g. in `application(_:didFinishLaunchingWithOptions:)`.
public enum DecenterAds {
    /// Goes to OpenRTB `imp.displaymanager` / `displaymanagerver`.
    public static let name = "decenterads"
    public static let version = "1.0.1"

    /// DecenterAds SSP base URL; `start` uses it when called without a `serverURL`.
    public static let defaultServerURL = URL(string: "https://sdk.dcntr-ads.com")!

    /// Prints requests, responses and tracker calls to the console.
    /// The SSP admin can also switch it on remotely for an app (`logLevel: debug`).
    public static var debugLogging = false
    static var remoteDebugLogging = false

    /// Set before the first ad request if the app is directed at children (COPPA).
    /// Such apps get no ads: the exchange cannot pass the flag on to buyers.
    public static var childDirected = false

    /// Keywords, external IDs and location the app chooses to share.
    public static var targeting = DecenterAdsTargeting()

    static private(set) var config: Config?

    /// Whether `start` has run and was accepted. Ad requests fail with `notStarted` (1000) until this is true.
    public static var isStarted: Bool { config != nil }

    struct Config {
        let appKey: String
        let serverURL: URL
        let trackingURL: URL?
    }

    /// - Parameters:
    ///   - appKey: app key issued by the SSP
    ///   - serverURL: SSP base URL, `defaultServerURL` by default. Must be https; plain http works only in Debug builds.
    ///   - trackingURL: the SSP's tracking hostname, listed in NSPrivacyTrackingDomains. Requests that carry the
    ///     IDFA go only there, so iOS blocks them when the user has not allowed tracking. Without it the SDK
    ///     never sends the IDFA in Release builds (contextual ads only).
    /// - Returns: false when the start was refused (app extension, App Clip, http server in Release). Ads then fail
    ///   with code 1000.
    @MainActor
    @discardableResult
    public static func start(appKey: String, serverURL: URL = defaultServerURL, trackingURL: URL? = nil) -> Bool {
        if let reason = hostRefusal(bundle: .main) {
            print("[DecenterAds] not started: \(reason)")
            refusal = reason
            return false
        }
        guard isAllowed(serverURL), trackingURL.map(isAllowed) ?? true else {
            print("[DecenterAds] refused \(serverURL.absoluteString): the server must be https")
            refusal = "the server must be https (\(serverURL.absoluteString))"
            return false
        }
        refusal = nil
        config = Config(appKey: appKey, serverURL: serverURL, trackingURL: trackingURL)
        DeviceInfo.shared.prepare()
        RemoteConfigStore.shared.start(appKey: appKey, serverURL: serverURL)
        log("started, appKey=\(appKey), server=\(serverURL.absoluteString)")
        #if DEBUG
        // with debug logs on, a debug build prints the Doctor report once at start
        if debugLogging { runDoctor { log($0.description) } }
        #endif
        return true
    }

    /// Why the last start() was refused, for the Doctor.
    static private(set) var refusal: String?

    /// Checks the integration on this device and with the SSP. Sends no personal data. See docs/doctor.md.
    @MainActor
    public static func runDoctor(completion: @escaping @MainActor (DecenterAdsDoctorReport) -> Void) {
        Doctor.run(completion: completion)
    }

    /// App Review 2.5.18 / 2.5.16 / 4.4: no ads in extensions (widgets, keyboards, notifications…) or App Clips.
    static func hostRefusal(bundle: Bundle) -> String? {
        if bundle.bundleURL.pathExtension == "appex" { return "ads are not allowed in app extensions" }
        if bundle.object(forInfoDictionaryKey: "NSAppClip") != nil { return "ads are not allowed in App Clips" }
        return nil
    }

    static func isAllowed(_ url: URL) -> Bool {
        #if DEBUG
        return true
        #else
        return url.scheme == "https"
        #endif
    }

    static var isLogging: Bool { debugLogging || remoteDebugLogging }

    static func log(_ message: @autoclosure () -> String) {
        if isLogging {
            print("[decenterads] \(message())")
        }
    }

    /// A JSON body, indented, with long creative markup shortened so the console stays readable.
    static func logJSON(_ title: @autoclosure () -> String, _ data: Data) {
        guard isLogging else { return }
        // logs switched on from the SSP admin run in release builds: no user data in them
        print("[decenterads] \(title())\n\(LogFormat.pretty(data, hidePersonal: !debugLogging))")
    }
}

/// Numeric codes of `DecenterAdsError.code`, the same on Android. They never change meaning.
public enum DecenterAdsErrorCode {
    public static let noFill = 204
    public static let notStarted = 1000
    public static let httpError = 1001
    public static let invalidResponse = 1002
    public static let networkError = 1005
    public static let renderError = 1006
    public static let notReady = 1007
    public static let expired = 1008
    public static let disabledRemotely = 1009
    public static let frequencyCapped = 1010

    /// Short name for logs: NO_FILL, NETWORK_ERROR, ...
    public static func describe(_ code: Int) -> String {
        switch code {
        case noFill: return "NO_FILL"
        case notStarted: return "NOT_STARTED"
        case httpError: return "HTTP_ERROR"
        case invalidResponse: return "INVALID_RESPONSE"
        case networkError: return "NETWORK_ERROR"
        case renderError: return "RENDER_ERROR"
        case notReady: return "NOT_READY"
        case expired: return "EXPIRED"
        case disabledRemotely: return "DISABLED_REMOTELY"
        case frequencyCapped: return "FREQUENCY_CAPPED"
        default: return "UNKNOWN"
        }
    }
}

public enum DecenterAdsError: Error, CustomStringConvertible {
    case notStarted
    case noFill
    case badResponse(Int)
    case network(Error)
    case decoding(Error)
    case rendering
    case notReady
    case expired
    /// Switched off in the SSP admin: the app, the format or the placement.
    case disabled(String)
    /// Interstitial or video: the frequency cap set in the SSP admin does not allow another one yet.
    case frequencyCapped(String)

    /// Stable numeric code, see `DecenterAdsErrorCode`. 204 = no fill.
    public var code: Int {
        switch self {
        case .notStarted: return DecenterAdsErrorCode.notStarted
        case .noFill: return DecenterAdsErrorCode.noFill
        case .badResponse: return DecenterAdsErrorCode.httpError
        case .network: return DecenterAdsErrorCode.networkError
        case .decoding: return DecenterAdsErrorCode.invalidResponse
        case .rendering: return DecenterAdsErrorCode.renderError
        case .notReady: return DecenterAdsErrorCode.notReady
        case .expired: return DecenterAdsErrorCode.expired
        case .disabled: return DecenterAdsErrorCode.disabledRemotely
        case .frequencyCapped: return DecenterAdsErrorCode.frequencyCapped
        }
    }

    /// English message without the code, safe to log.
    public var message: String {
        switch self {
        case .notStarted: return "DecenterAds.start(appKey:serverURL:) was not called or was refused"
        case .noFill: return "no ad"
        case .badResponse(let status): return "bad server response, HTTP \(status)"
        case .network(let error): return "network error: \(error.localizedDescription)"
        case .decoding(let error): return "cannot decode response: \(error)"
        case .rendering: return "the ad could not be rendered"
        case .notReady: return "no ad loaded"
        case .expired: return "the loaded ad has expired, load a new one"
        case .disabled(let reason): return "not requested: \(reason)"
        case .frequencyCapped(let reason): return "frequency cap: \(reason)"
        }
    }

    public var description: String { "[\(code)] \(message)" }
}
