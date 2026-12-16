import Foundation

/// How debug logs show ads: one summary line, then the JSON with creative markup shortened.
enum LogFormat {
    private static let maxMarkup = 160
    private static let markupKeys: Set<String> = ["html", "vast", "adm"]
    private static let personalKeys: Set<String> = ["idfa", "idfv", "eids", "location", "consent", "gpp", "userKeywords"]

    static func summary(_ r: AdResponse) -> String {
        let format = r.ad.vast != nil ? "VAST video" : (r.ad.native != nil ? "native" : "HTML \(r.ad.w)x\(r.ad.h)")
        let price = r.price.map { String(format: "%@ %.2f CPM", r.currency ?? "USD", $0) } ?? "price not reported"
        let advertiser = r.info?.advertiser.isEmpty == false ? r.info!.advertiser : (r.ad.adomain?.first ?? "?")
        let crid = r.info?.creativeId.isEmpty == false ? r.info!.creativeId : "?"
        return "WIN \(price) · \(format) · advertiser \(advertiser) · crid \(crid) · nurl \(r.trackers?.win?.count ?? 0), burl \(r.trackers?.billing?.count ?? 0)"
    }

    static func trackerName(_ label: String) -> String {
        switch label {
        case "win": return "nurl (win notice)"
        case "billing": return "burl (billing notice)"
        case "impression": return "impression tracker"
        case "click": return "click tracker"
        default: return label
        }
    }

    /// Who gets the tracker: the DSP's own URLs (nurl, burl, VAST events) or the SSP's.
    static func trackerTarget(_ label: String) -> String {
        label == "impression" || label == "click" ? "SSP" : "DSP"
    }

    /// hidePersonal: identifiers, location and consent strings become "***".
    static func pretty(_ data: Data, hidePersonal: Bool = false) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let out = try? JSONSerialization.data(withJSONObject: shorten(object, hidePersonal: hidePersonal),
                                                    options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return hidePersonal ? "(not shown)" : String(decoding: data, as: UTF8.self) }
        return String(decoding: out, as: UTF8.self)
    }

    private static func shorten(_ value: Any, hidePersonal: Bool) -> Any {
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (key, v) in dict {
                if hidePersonal, personalKeys.contains(key) {
                    out[key] = "***"
                } else if markupKeys.contains(key), let s = v as? String, s.count > maxMarkup {
                    out[key] = "\(s.prefix(maxMarkup))… (\(s.count) chars)"
                } else {
                    out[key] = shorten(v, hidePersonal: hidePersonal)
                }
            }
            return out
        }
        if let array = value as? [Any] { return array.map { shorten($0, hidePersonal: hidePersonal) } }
        return value
    }
}
