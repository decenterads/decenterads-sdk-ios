import Foundation

/// What the player needs: the media of the inline ad plus the trackers of every wrapper on the way to it.
struct VASTAd: Equatable {
    var mediaURL: URL
    var duration: TimeInterval
    var skipOffset: TimeInterval?
    var clickThrough: URL?
    var clickTrackers: [String]
    var impressions: [String]
    var errors: [String]
    var tracking: [String: [String]]
}

enum VASTError: Int, Error {
    case malformed = 100
    case wrapperLimit = 302
    case noAd = 303
    case noMedia = 403
    case playback = 405
}

/// One VAST document, inline or wrapper.
struct VASTDocument {
    struct Media {
        let url: URL
        let bitrate: Int
    }

    static let videoTypes: Set<String> = ["video/mp4"]
    static let audioTypes: Set<String> = ["audio/mp4", "audio/mpeg", "audio/aac", "audio/x-m4a"]

    var wrapperURI: URL?
    var isInline = false
    var impressions: [String] = []
    var errors: [String] = []
    var tracking: [String: [String]] = [:]
    var clickTrackers: [String] = []
    var clickThrough: URL?
    var media: [Media] = []
    var duration: TimeInterval = 0
    var skipOffset: TimeInterval?

    static func parse(_ xml: Data, audio: Bool = false) throws -> VASTDocument {
        let delegate = VASTParserDelegate(mimeTypes: audio ? audioTypes : videoTypes)
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        guard parser.parse() else { throw VASTError.malformed }
        return delegate.document
    }

    /// The file closest to 1500 kbps from below: sharp enough, and it starts fast on mobile networks.
    var bestMedia: URL? {
        let target = 1500
        return media.min { a, b in
            let aOver = a.bitrate > target, bOver = b.bitrate > target
            if aOver != bOver { return bOver }
            return abs(a.bitrate - target) < abs(b.bitrate - target)
        }?.url
    }

    /// "00:00:05", "00:00:05.500" or a percentage of the duration.
    static func seconds(_ text: String, duration: TimeInterval = 0) -> TimeInterval? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasSuffix("%"), let percent = Double(value.dropLast()) {
            return duration * percent / 100
        }
        let parts = value.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 3 else { return nil }
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }
}

private final class VASTParserDelegate: NSObject, XMLParserDelegate {
    var document = VASTDocument()
    private let mimeTypes: Set<String>
    private var path: [String] = []
    private var text = ""
    private var attributes: [String: String] = [:]
    private var rawSkipOffset: String?

    init(mimeTypes: Set<String>) {
        self.mimeTypes = mimeTypes
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        path.append(name)
        text = ""
        self.attributes = attributes
        if name == "InLine" { document.isInline = true }
        if name == "Linear" { rawSkipOffset = attributes["skipoffset"] }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        text += String(decoding: data, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // companions and overlays have trackers of their own that must not fire with the video
        let inLinear = path.contains("Linear")
        if !value.isEmpty {
            switch name {
            case "Impression": document.impressions.append(value)
            case "Error": document.errors.append(value)
            case "VASTAdTagURI": document.wrapperURI = URL(string: value)
            case "Tracking" where inLinear:
                if let event = attributes["event"] {
                    document.tracking[event, default: []].append(value)
                }
            case "ClickThrough" where inLinear: document.clickThrough = URL(string: value)
            case "ClickTracking" where inLinear: document.clickTrackers.append(value)
            case "Duration" where inLinear: document.duration = VASTDocument.seconds(value) ?? 0
            case "MediaFile" where inLinear:
                let playable = mimeTypes.contains(attributes["type"] ?? "") && attributes["delivery"] != "streaming"
                if playable, let url = URL(string: value), url.scheme == "https" || url.scheme == "http" {
                    document.media.append(.init(url: url, bitrate: Int(attributes["bitrate"] ?? "") ?? 0))
                }
            default: break
            }
        }
        if name == "VAST", let raw = rawSkipOffset {
            document.skipOffset = VASTDocument.seconds(raw, duration: document.duration)
        }
        path.removeLast()
        text = ""
    }
}

enum VASTLoader {
    static let maxWrappers = 5

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        return URLSession(configuration: config)
    }()

    /// Follows wrappers to the inline ad. The completion runs on an arbitrary queue.
    static func resolve(xml: Data, audio: Bool = false, depth: Int = 0, collected: VASTDocument = VASTDocument(),
                        completion: @escaping @Sendable (Result<VASTAd, VASTError>) -> Void) {
        let document: VASTDocument
        do {
            document = try VASTDocument.parse(xml, audio: audio)
        } catch {
            completion(.failure(.malformed))
            return
        }
        let merged = merge(collected, document)

        if document.isInline {
            guard let media = document.bestMedia else {
                fireErrors(merged.errors, code: VASTError.noMedia.rawValue)
                completion(.failure(.noMedia))
                return
            }
            completion(.success(VASTAd(mediaURL: media, duration: document.duration, skipOffset: document.skipOffset,
                                       clickThrough: document.clickThrough, clickTrackers: merged.clickTrackers,
                                       impressions: merged.impressions, errors: merged.errors, tracking: merged.tracking)))
            return
        }
        guard let next = document.wrapperURI else {
            fireErrors(merged.errors, code: VASTError.noAd.rawValue)
            completion(.failure(.noAd))
            return
        }
        guard depth < maxWrappers else {
            fireErrors(merged.errors, code: VASTError.wrapperLimit.rawValue)
            completion(.failure(.wrapperLimit))
            return
        }
        session.dataTask(with: next) { data, _, _ in
            guard let data = data else {
                fireErrors(merged.errors, code: VASTError.noAd.rawValue)
                completion(.failure(.noAd))
                return
            }
            resolve(xml: data, audio: audio, depth: depth + 1, collected: merged, completion: completion)
        }.resume()
    }

    private static func merge(_ a: VASTDocument, _ b: VASTDocument) -> VASTDocument {
        var merged = a
        merged.impressions += b.impressions
        merged.errors += b.errors
        merged.clickTrackers += b.clickTrackers
        merged.tracking.merge(b.tracking) { $0 + $1 }
        return merged
    }

    static func fireErrors(_ urls: [String], code: Int) {
        AdClient.fire(urls.map { $0.replacingOccurrences(of: "[ERRORCODE]", with: String(code)) }, label: "vast error")
    }
}
