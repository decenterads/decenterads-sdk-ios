import Foundation

/// Settings from the SSP admin page (`GET /v1/config`): what this app may show and how often.
/// Data only, never code. Every field is optional: what the server leaves out keeps the SDK default.
struct RemoteConfig: Codable, Equatable {
    struct Banner: Codable, Equatable {
        var refreshSec: Int?
    }

    struct Fullscreen: Codable, Equatable {
        var minIntervalSec: Int?
        var maxPerSession: Int?
        var closeDelaySec: Int?
    }

    struct Placement: Codable, Equatable {
        var enabled: Bool?
        var type: String?
        var refreshSec: Int?
    }

    var enabled: Bool?
    var testMode: Bool?
    var logLevel: String?
    var ttlSec: Int?
    var requestTimeoutSec: Double?
    var formats: [String: Bool]?
    var banner: Banner?
    var fullscreen: Fullscreen?
    var placements: [String: Placement]?

    static let minimumTTL: TimeInterval = 60
    static let defaultTTL: TimeInterval = 900

    var ttl: TimeInterval {
        max(TimeInterval(ttlSec ?? Int(Self.defaultTTL)), Self.minimumTTL)
    }

    var debugLogging: Bool {
        logLevel == "debug"
    }

    /// nil: the request may go out. Otherwise why it may not.
    func blockReason(placementId: String, type: String) -> String? {
        if enabled == false { return "ads are switched off for this app" }
        if formats?[type] == false { return "format \(type) is switched off" }
        if placements?[placementId]?.enabled == false { return "placement \(placementId) is switched off" }
        return nil
    }

    /// Refresh set on the server for this banner: the placement's, else the app's. nil: the app decides.
    func bannerRefresh(placementId: String) -> TimeInterval? {
        if let seconds = placements?[placementId]?.refreshSec { return TimeInterval(seconds) }
        if let seconds = banner?.refreshSec { return TimeInterval(seconds) }
        return nil
    }

    var requestTimeout: TimeInterval? {
        guard let seconds = requestTimeoutSec, seconds >= 1 else { return nil }
        return min(seconds, 10)
    }
}

/// Frequency cap for interstitials and non-rewarded video. A session is one launch of the app.
struct FullscreenPacing {
    private(set) var shows = 0
    private(set) var lastShow: Date?

    /// nil: may show now. Otherwise why not.
    func blockReason(now: Date, rules: RemoteConfig.Fullscreen?) -> String? {
        if let max = rules?.maxPerSession, max > 0, shows >= max {
            return "\(max) full-screen ads already shown this session"
        }
        if let interval = rules?.minIntervalSec, interval > 0, let last = lastShow,
           now.timeIntervalSince(last) < TimeInterval(interval) {
            return "less than \(interval) s since the last full-screen ad"
        }
        return nil
    }

    mutating func recordShow(now: Date) {
        shows += 1
        lastShow = now
    }
}

/// Downloads the remote config, keeps the last good copy in the Caches folder and refreshes it
/// after its TTL. If the server cannot be reached, the cached copy (or the defaults) stays in force.
@MainActor
final class RemoteConfigStore {
    static let shared = RemoteConfigStore()

    private struct Cached: Codable {
        let config: RemoteConfig
        let etag: String?
        let fetchedAt: Date
    }

    private(set) var current = RemoteConfig()
    var pacing = FullscreenPacing()
    private var etag: String?
    private var fetchedAt = Date.distantPast
    private var fetching = false
    /// HTTP status of the last config request; 0 = none or no connection. For the Doctor.
    private(set) var lastStatus = 0
    private var appKey: String?
    private var serverURL: URL?

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.httpCookieStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    func start(appKey: String, serverURL: URL) {
        self.appKey = appKey
        self.serverURL = serverURL
        // start() runs during app launch: the cache is read off the main thread
        let url = cacheURL(appKey: appKey)
        DispatchQueue.global(qos: .utility).async {
            let cached = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Cached.self, from: $0) }
            Task { @MainActor in
                let store = RemoteConfigStore.shared
                if let cached = cached, store.fetchedAt == .distantPast {
                    store.apply(cached.config)
                    store.etag = cached.etag
                    store.fetchedAt = cached.fetchedAt
                    DecenterAds.log("remote config from cache, fetched \(cached.fetchedAt)")
                }
                store.fetch()
            }
        }
    }

    /// Called before every ad request: downloads a new copy in the background once the TTL is over.
    func refreshIfStale(now: Date = Date()) {
        if now.timeIntervalSince(fetchedAt) >= current.ttl {
            fetch()
        }
    }

    private func fetch() {
        guard !fetching, let appKey = appKey, let serverURL = serverURL,
              var components = URLComponents(url: serverURL.appendingPathComponent("v1/config"), resolvingAgainstBaseURL: false)
        else { return }
        components.queryItems = [
            URLQueryItem(name: "appKey", value: appKey),
            URLQueryItem(name: "bundle", value: Bundle.main.bundleIdentifier),
            URLQueryItem(name: "sdkVersion", value: DecenterAds.version),
        ]
        guard let url = components.url else { return }
        var request = URLRequest(url: url)
        if let etag = etag {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        fetching = true
        DecenterAds.log("SDK → SSP  config request: GET \(url.absoluteString)")
        Self.session.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let etag = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "ETag")
            Task { @MainActor in
                RemoteConfigStore.shared.finish(status: status, data: data, etag: etag, error: error)
            }
        }.resume()
    }

    private func finish(status: Int, data: Data?, etag newEtag: String?, error: Error?) {
        fetching = false
        lastStatus = status
        let now = Date()
        switch status {
        case 304:
            fetchedAt = now
            writeCache()
            DecenterAds.log("SSP → SDK  config: 304 Not Modified, settings unchanged")
        case 200:
            guard let data = data, let config = try? JSONDecoder().decode(RemoteConfig.self, from: data) else {
                DecenterAds.log("remote config: cannot decode, keeping the current one")
                fetchedAt = now // do not hammer a broken server; try again after the TTL
                return
            }
            apply(config)
            etag = newEtag
            fetchedAt = now
            writeCache()
            DecenterAds.logJSON("SSP → SDK  config: 200 OK, settings from the SSP admin", data)
        default:
            fetchedAt = now.addingTimeInterval(RemoteConfig.minimumTTL - current.ttl)
            DecenterAds.log("remote config not loaded (\(error?.localizedDescription ?? "HTTP \(status)")), keeping the current one")
        }
    }

    private func apply(_ config: RemoteConfig) {
        current = config
        DecenterAds.remoteDebugLogging = config.debugLogging
    }

    private func cacheURL(appKey: String) -> URL? {
        let safeKey = appKey.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "app"
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("DecenterAds", isDirectory: true)
            .appendingPathComponent("config-\(safeKey).json")
    }

    private func writeCache() {
        guard let appKey = appKey, let url = cacheURL(appKey: appKey),
              let data = try? JSONEncoder().encode(Cached(config: current, etag: etag, fetchedAt: fetchedAt))
        else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
