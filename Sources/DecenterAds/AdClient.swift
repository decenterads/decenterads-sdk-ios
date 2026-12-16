import Foundation

// SDK <-> SSP contract. The SSP turns AdRequest into an OpenRTB BidRequest.

struct AdRequest: Encodable {
    struct Sdk: Encodable {
        let name: String
        let version: String
    }

    struct Placement: Encodable {
        struct Pod: Encodable {
            let maxAds: Int
            let maxDurationSec: Int
        }

        let id: String
        let type: String
        let w: Int
        let h: Int
        var pod: Pod? = nil
    }

    struct Device: Encodable {
        let type: String
        let model: String
        let osv: String
        let language: String
        let country: String?
        let utcOffset: Int
        let screenW: Int
        let screenH: Int
        let scale: Double
        let connection: String
        let ua: String
        let idfa: String?
        let atts: Int
        let idfv: String?
    }

    struct Skadn: Encodable {
        let versions: [String]
        let ids: [String]
    }

    struct Targeting: Encodable {
        struct Eid: Encodable {
            let source: String
            let id: String
        }

        struct Location: Encodable {
            let lat: Double
            let lon: Double
            let accuracy: Double?
        }

        let appKeywords: String?
        let userKeywords: String?
        let eids: [Eid]?
        let location: Location?
    }

    let appKey: String
    let bundle: String?
    let appVersion: String?
    let sdk: Sdk
    let placement: Placement
    let device: Device
    let privacy: PrivacySignals
    let targeting: Targeting
    let skadn: Skadn?
}

struct AdResponse: Decodable {
    struct Native: Decodable {
        let title: String
        let imageUrl: String
        let iconUrl: String?
        let body: String?
        let callToAction: String?
        let sponsoredBy: String?
        let privacyUrl: String?
        let link: String
        let linkTrackers: [String]?
        let impressionTrackers: [String]?
    }

    struct Ad: Decodable {
        var html: String? = nil
        var vast: String? = nil
        var native: Native? = nil
        var skadn: SKAdParameters? = nil
        let w: Int
        let h: Int
        let adomain: [String]?
    }

    struct Trackers: Decodable {
        let win: [String]?
        let billing: [String]?
        let impression: [String]?
        let click: [String]?
    }

    let requestId: String
    /// Seconds the ad may wait before it is shown.
    let ttl: Int?
    let ad: Ad
    let trackers: Trackers?
    /// "Why this ad?": the advertiser and the data the buyers got.
    let info: DecenterAdsAdInfo?
    /// Clearing CPM in `currency`, when the SSP reports it.
    var price: Double? = nil
    var currency: String? = nil
    /// Ad pod: every ad of the break in playing order, this one first. nil for a single ad.
    var pod: [AdResponse]? = nil
}

enum AdClient {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.httpCookieStorage = nil
        return URLSession(configuration: config)
    }()
    private static let defaultTimeout: TimeInterval = 3
    private static let trackerTimeout: TimeInterval = 5

    @MainActor
    static func loadAd(placementId: String, type: String, size: DecenterAdsBannerSize = .init(width: 0, height: 0),
                       pod: DecenterAdsVideoPod? = nil,
                       completion: @escaping @MainActor (Result<AdResponse, DecenterAdsError>) -> Void) {
        guard let config = DecenterAds.config else {
            completion(.failure(.notStarted))
            return
        }
        let remote = RemoteConfigStore.shared
        remote.refreshIfStale()
        if let reason = remote.current.blockReason(placementId: placementId, type: type) {
            DecenterAds.log("not requested: \(reason)")
            completion(.failure(.disabled(reason)))
            return
        }
        if DecenterAds.childDirected {
            DecenterAds.log("not requested: child-directed app (COPPA)")
            completion(.failure(.disabled("child-directed app (COPPA)")))
            return
        }
        DeviceInfo.shared.whenUserAgentReady {
            send(config: config, placementId: placementId, type: type, size: size, pod: pod, completion: completion)
        }
    }

    @MainActor
    private static func send(config: DecenterAds.Config, placementId: String, type: String, size: DecenterAdsBannerSize,
                             pod: DecenterAdsVideoPod?, completion: @escaping @MainActor (Result<AdResponse, DecenterAdsError>) -> Void) {
        let privacy = PrivacySignals.read(from: .standard, childDirected: DecenterAds.childDirected)
        // the IDFA travels only to the tracking hostname (NSPrivacyTrackingDomains); without one, never in Release
        let route = identifierRoute(config: config)
        let body = AdRequest(
            appKey: config.appKey,
            bundle: Bundle.main.bundleIdentifier,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
            sdk: .init(name: DecenterAds.name, version: DecenterAds.version),
            placement: .init(id: placementId, type: type, w: size.width, h: size.height,
                             pod: pod.map { .init(maxAds: $0.maxAds, maxDurationSec: $0.maxDurationSec) }),
            device: DeviceInfo.shared.snapshot(allowIdentifiers: privacy.mayUseIdentifiers && route.allowsIDFA),
            privacy: privacy,
            targeting: DecenterAds.targeting.encoded(allowPersonal: privacy.mayUseIdentifiers),
            skadn: SKAdNetworkInfo.current()
        )

        var request = URLRequest(url: route.base.appendingPathComponent("v1/ad"))
        request.httpMethod = "POST"
        request.timeoutInterval = RemoteConfigStore.shared.current.requestTimeout ?? defaultTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            completion(.failure(.decoding(error)))
            return
        }
        if let data = request.httpBody, let url = request.url {
            DecenterAds.logJSON("SDK → SSP  ad request: POST \(url.absoluteString)  [\(placementId) · \(type)]", data)
        }

        let started = Date()
        session.dataTask(with: request) { data, response, error in
            let result: Result<AdResponse, DecenterAdsError>
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            if let error = error {
                DecenterAds.log("SDK → SSP  ad request failed, network error (\(ms) ms): \(error.localizedDescription)")
                result = .failure(.network(error))
            } else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 204 {
                    DecenterAds.log("SSP → SDK  ad response: 204 No Content (\(ms) ms) = no fill for \(placementId), no buyer bid")
                    result = .failure(.noFill)
                } else if status != 200 || data == nil {
                    DecenterAds.log("SSP → SDK  ad response: HTTP \(status) (\(ms) ms)")
                    result = .failure(.badResponse(status))
                } else {
                    do {
                        let decoded = try JSONDecoder().decode(AdResponse.self, from: data!)
                        DecenterAds.logJSON("SSP → SDK  ad response: 200 OK (\(ms) ms): \(LogFormat.summary(decoded))", data!)
                        result = .success(decoded)
                    } catch {
                        DecenterAds.log("SSP → SDK  ad response: 200 OK (\(ms) ms), cannot decode: \(error)")
                        result = .failure(.decoding(error))
                    }
                }
            }
            Task { @MainActor in completion(result) }
        }.resume()
    }

    /// Where an ad request goes and whether it may carry the IDFA.
    @MainActor
    static func identifierRoute(config: DecenterAds.Config) -> (base: URL, allowsIDFA: Bool) {
        if DeviceInfo.trackingStatus() == 3, let tracking = config.trackingURL {
            return (tracking, true)
        }
        #if DEBUG
        // local testing against one server; Release builds never mix the IDFA into the plain hostname
        return (config.serverURL, true)
        #else
        return (config.serverURL, false)
        #endif
    }

    /// POST /v1/report: the user reports an ad from "Why this ad?".
    @MainActor
    static func report(info: DecenterAdsAdInfo, placementId: String, reason: DecenterAdsReportReason,
                       completion: @escaping @MainActor (Bool) -> Void) {
        guard let config = DecenterAds.config else {
            completion(false)
            return
        }
        var request = URLRequest(url: config.serverURL.appendingPathComponent("v1/report"), timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = [
            "appKey": config.appKey, "requestId": info.requestId, "placementId": placementId, "reason": reason.rawValue,
            "creativeId": info.creativeId, "advertiser": info.advertiser,
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        session.dataTask(with: request) { _, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            Task { @MainActor in completion(ok) }
        }.resume()
    }

    /// Fire-and-forget GET for trackers. One retry: these calls are what the impression is paid for.
    static func fire(_ urls: [String]?, label: String) {
        let name = LogFormat.trackerName(label)
        let to = LogFormat.trackerTarget(label)
        for string in urls ?? [] {
            guard let url = URL(string: string) else { continue }
            DecenterAds.log("SDK → \(to)  \(name): GET \(string)")
            send(url, label: "\(to) → SDK  \(name)", retries: 1)
        }
    }

    private static func send(_ url: URL, label: String, retries: Int) {
        session.dataTask(with: URLRequest(url: url, timeoutInterval: trackerTimeout)) { _, response, error in
            guard let error = error else {
                DecenterAds.log("\(label): HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
                return
            }
            DecenterAds.log("\(label) failed: \(error.localizedDescription)")
            if retries > 0 {
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                    send(url, label: label, retries: retries - 1)
                }
            }
        }.resume()
    }
}
