import Foundation
import AppTrackingTransparency

/// One check of the SDK Doctor.
public struct DecenterAdsDoctorCheck: Equatable, Encodable {
    public enum Status: String, Comparable, Encodable {
        case pass = "PASS", info = "INFO", warn = "WARN", fail = "FAIL"

        private var rank: Int { [.pass: 0, .info: 1, .warn: 2, .fail: 3][self] ?? 0 }
        public static func < (a: Status, b: Status) -> Bool { a.rank < b.rank }
    }

    public let id: String
    public let status: Status
    public let title: String
    /// What to do about it; empty when nothing.
    public let fix: String
}

/// What the Doctor found. `passed` is false only when something will stop ads from working.
public struct DecenterAdsDoctorReport: CustomStringConvertible {
    public let checks: [DecenterAdsDoctorCheck]

    public var status: DecenterAdsDoctorCheck.Status { checks.map(\.status).max() ?? .pass }
    public var passed: Bool { status != .fail }

    public var description: String {
        var lines = ["\(DecenterAds.name) SDK \(DecenterAds.version) Doctor: \(status.rawValue)"]
        for check in checks {
            lines.append("[\(check.status.rawValue)] \(check.title)")
            if !check.fix.isEmpty { lines.append("       -> \(check.fix)") }
        }
        return lines.joined(separator: "\n")
    }

    /// The report as JSON, for support.
    public var json: String {
        struct Body: Encodable {
            let sdk: String
            let version: String
            let status: String
            let checks: [DecenterAdsDoctorCheck]
        }
        let body = Body(sdk: DecenterAds.name, version: DecenterAds.version, status: status.rawValue, checks: checks)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(body)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

/// Everything the Doctor looks at, gathered first so the rules can be tested without a device.
struct DoctorInput {
    var started: Bool
    var refusal: String?
    var appKey: String?
    var serverURL: URL?
    var trackingURL: URL?
    var debugBuild: Bool
    var trackingUsageDescription: Bool
    var trackingStatus: Int
    var skAdNetworkIds: Int
    var online: Bool?
    var privacy: PrivacySignals
    var remote: RemoteConfig
    var remoteStatus: Int
    /// GET /v1/config from the Doctor itself: HTTP status, 0 = not reachable, nil = not tried.
    var serverStatus: Int?
    var serverError: String?
}

enum Doctor {
    /// The tracking host listed in the SDK's PrivacyInfo.xcprivacy (NSPrivacyTrackingDomains).
    static let trackingDomain = "track.decenterads.com"

    static func evaluate(_ i: DoctorInput) -> [DecenterAdsDoctorCheck] {
        var out: [DecenterAdsDoctorCheck] = []
        func add(_ id: String, _ status: DecenterAdsDoctorCheck.Status, _ title: String, _ fix: String = "") {
            out.append(DecenterAdsDoctorCheck(id: id, status: status, title: title, fix: fix))
        }

        if i.started {
            add("init", .pass, "SDK started, appKey=\(i.appKey ?? "")")
        } else {
            add("init", .fail, "SDK is not started" + (i.refusal.map { ": \($0)" } ?? ""),
                "call DecenterAds.start(appKey:serverURL:trackingURL:) at launch; Release builds need an https server")
        }

        if let server = i.serverURL {
            if server.scheme == "https" {
                add("server.https", .pass, "server uses https: \(server.absoluteString)")
            } else {
                add("server.https", .warn, "server uses plain http: \(server.absoluteString)", "works in Debug builds only; use https before release")
            }
        }

        if i.started {
            if let tracking = i.trackingURL {
                if tracking.host == trackingDomain {
                    add("server.tracking", .pass, "trackingURL is the privacy-manifest tracking domain (\(trackingDomain))")
                } else {
                    add("server.tracking", .warn, "trackingURL host \(tracking.host ?? "") is not \(trackingDomain) from the privacy manifest",
                        "iOS only lets the IDFA through to domains listed in NSPrivacyTrackingDomains")
                }
            } else {
                add("server.tracking", i.debugBuild ? .info : .warn, "no trackingURL: Release builds never send the IDFA (contextual ads only)",
                    "pass trackingURL: https://\(trackingDomain)")
            }
        }

        if !i.trackingUsageDescription {
            add("att.description", .info, "no NSUserTrackingUsageDescription: the app cannot ask for tracking, so no IDFA",
                "add it to Info.plist and ask with ATTrackingManager when it makes sense for the app")
        } else {
            let names = [0: "not asked yet", 1: "restricted", 2: "denied", 3: "allowed"]
            add("att.status", i.trackingStatus == 3 ? .pass : .info, "App Tracking Transparency: \(names[i.trackingStatus] ?? "unknown")")
        }

        if i.skAdNetworkIds == 0 {
            add("skadnetwork", .warn, "no SKAdNetworkItems in Info.plist: app-install buyers bid less or not at all",
                "add the SKAdNetwork ids of the networks you work with")
        } else {
            add("skadnetwork", .pass, "\(i.skAdNetworkIds) SKAdNetwork ids declared")
        }

        switch i.online {
        case true?: add("network", .pass, "device is online")
        case false?: add("network", .warn, "device is offline", "ads load only with a connection")
        case nil: break
        }

        let p = i.privacy
        if p.coppa {
            add("privacy", .warn, "childDirected = true: no ad requests are sent", "set it only for apps directed at children")
        } else if p.gdpr == 1 && (p.consent ?? "").isEmpty {
            add("privacy", .warn, "GDPR applies but there is no TCF consent string: identifiers are not sent",
                "show the consent form of your CMP before loading ads")
        } else if !p.mayUseIdentifiers {
            add("privacy", .info, "the user declined consent or opted out: identifiers are not sent")
        } else {
            add("privacy", .pass, "privacy signals allow personalised ads" + (p.gdpr == nil ? " (no CMP data found)" : ""))
        }

        let r = i.remote
        if i.remoteStatus == 200 || i.remoteStatus == 304 {
            add("remote.config", .pass, "settings from the SSP admin loaded")
        } else if i.started {
            add("remote.config", .info, "settings from the SSP admin not loaded yet (HTTP \(i.remoteStatus)): SDK defaults apply")
        }
        if r.enabled == false {
            add("remote.enabled", .fail, "ads are switched off for this app in the SSP admin", "switch them on in the admin, no new build needed")
        }
        if r.testMode == true {
            add("remote.testMode", .warn, "test mode is on in the SSP admin: test ads only, no revenue", "switch it off in the admin before going live")
        }
        let formatsOff = (r.formats ?? [:]).filter { !$0.value }.keys.sorted()
        if !formatsOff.isEmpty {
            add("remote.formats", .info, "formats switched off in the admin: \(formatsOff.joined(separator: ", "))")
        }
        let placementsOff = (r.placements ?? [:]).filter { $0.value.enabled == false }.keys.sorted()
        if !placementsOff.isEmpty {
            add("remote.placements", .info, "placements switched off in the admin: \(placementsOff.joined(separator: ", "))")
        }

        switch i.serverStatus {
        case nil: break
        case 200?, 304?: add("server.app", .pass, "the SSP knows this app (appKey and bundle id match)")
        case 403?: add("server.app", .fail, "the SSP rejects this app: \(i.serverError ?? "HTTP 403")",
                       "create the app in the SSP admin with this appKey and bundle id")
        case 0?: add("server.app", .fail, "SSP not reachable: \(i.serverError ?? "no connection")",
                     "check serverURL, DNS and that the device can reach it")
        case let status?: add("server.app", .fail, "SSP answered HTTP \(status)", "check serverURL")
        }
        return out
    }

    @MainActor
    static func run(completion: @escaping @MainActor (DecenterAdsDoctorReport) -> Void) {
        let config = DecenterAds.config
        guard let config = config,
              var components = URLComponents(url: config.serverURL.appendingPathComponent("v1/config"), resolvingAgainstBaseURL: false)
        else {
            completion(DecenterAdsDoctorReport(checks: evaluate(gather(serverStatus: nil, serverError: nil))))
            return
        }
        components.queryItems = [
            URLQueryItem(name: "appKey", value: config.appKey),
            URLQueryItem(name: "bundle", value: Bundle.main.bundleIdentifier),
            URLQueryItem(name: "sdkVersion", value: DecenterAds.version),
        ]
        guard let url = components.url else { return }
        URLSession.shared.dataTask(with: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            var message = error?.localizedDescription
            if status >= 400, let data = data,
               let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let text = body["error"] as? String {
                message = text
            }
            Task { @MainActor in
                completion(DecenterAdsDoctorReport(checks: evaluate(gather(serverStatus: status, serverError: message))))
            }
        }.resume()
    }

    @MainActor
    private static func gather(serverStatus: Int?, serverError: String?) -> DoctorInput {
        let config = DecenterAds.config
        let info = Bundle.main.infoDictionary ?? [:]
        #if DEBUG
        let debug = true
        #else
        let debug = false
        #endif
        return DoctorInput(
            started: config != nil,
            refusal: DecenterAds.refusal,
            appKey: config?.appKey,
            serverURL: config?.serverURL,
            trackingURL: config?.trackingURL,
            debugBuild: debug,
            trackingUsageDescription: info["NSUserTrackingUsageDescription"] != nil,
            trackingStatus: Int(ATTrackingManager.trackingAuthorizationStatus.rawValue),
            skAdNetworkIds: (info["SKAdNetworkItems"] as? [Any])?.count ?? 0,
            online: config == nil ? nil : DeviceInfo.shared.isOnline,
            privacy: PrivacySignals.read(from: .standard, childDirected: DecenterAds.childDirected),
            remote: RemoteConfigStore.shared.current,
            remoteStatus: RemoteConfigStore.shared.lastStatus,
            serverStatus: serverStatus,
            serverError: serverError
        )
    }
}
