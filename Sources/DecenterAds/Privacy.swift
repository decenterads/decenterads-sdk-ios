import Foundation

/// User privacy choices. The app's CMP writes them to UserDefaults under the standard IAB keys;
/// the SDK only reads them.
struct PrivacySignals: Encodable, Equatable {
    let gdpr: Int?
    let consent: String?
    let usPrivacy: String?
    let gpp: String?
    let gppSid: String?
    let coppa: Bool
    /// IABTCF_PurposeConsents; "1" first = purpose 1 (store/access device data). Not sent to the server.
    var purposeConsents: String? = nil

    private enum CodingKeys: String, CodingKey {
        case gdpr, consent, usPrivacy, gpp, gppSid, coppa
    }

    /// false when IDFA / IDFV must not leave the device.
    var mayUseIdentifiers: Bool {
        if coppa { return false }
        // "reject all" still leaves a TC string: purpose 1 has to be granted
        if gdpr == 1 && ((consent ?? "").isEmpty || purposeConsents?.first != "1") { return false }
        let optOut = usPrivacy.flatMap { $0.count >= 3 ? Array($0)[2] : nil }
        return optOut != "Y" && optOut != "y"
    }

    static func read(from defaults: UserDefaults, childDirected: Bool) -> PrivacySignals {
        let gdpr = defaults.object(forKey: "IABTCF_gdprApplies") as? NSNumber
        func text(_ key: String) -> String? {
            guard let value = defaults.string(forKey: key), !value.isEmpty else { return nil }
            return value
        }
        return PrivacySignals(
            gdpr: gdpr.map { $0.intValue == 1 ? 1 : 0 },
            consent: text("IABTCF_TCString"),
            usPrivacy: text("IABUSPrivacy_String"),
            gpp: text("IABGPP_HDR_GppString"),
            gppSid: text("IABGPP_GppSID"),
            coppa: childDirected,
            purposeConsents: text("IABTCF_PurposeConsents")
        )
    }
}
