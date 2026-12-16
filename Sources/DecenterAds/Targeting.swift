import Foundation

/// Optional data the app already owns. The SDK never asks the user for anything itself, and drops
/// everything personal here when the user's privacy choices forbid it.
public struct DecenterAdsTargeting {
    public struct ExternalId {
        /// Canonical domain of the ID provider, e.g. "liveramp.com".
        public let source: String
        public let id: String
        public init(source: String, id: String) {
            self.source = source
            self.id = id
        }
    }

    public struct Location {
        public let latitude: Double
        public let longitude: Double
        public let accuracy: Double?
        public init(latitude: Double, longitude: Double, accuracy: Double? = nil) {
            self.latitude = latitude
            self.longitude = longitude
            self.accuracy = accuracy
        }
    }

    public var appKeywords: [String] = []
    public var userKeywords: [String] = []
    public var externalIds: [ExternalId] = []
    /// Only a location the app already has with the user's permission.
    public var location: Location?

    public init() {}

    func encoded(allowPersonal: Bool) -> AdRequest.Targeting {
        AdRequest.Targeting(
            appKeywords: appKeywords.isEmpty ? nil : appKeywords.joined(separator: ","),
            userKeywords: allowPersonal && !userKeywords.isEmpty ? userKeywords.joined(separator: ",") : nil,
            eids: allowPersonal && !externalIds.isEmpty ? externalIds.map { .init(source: $0.source, id: $0.id) } : nil,
            location: allowPersonal ? location.map { .init(lat: $0.latitude, lon: $0.longitude, accuracy: $0.accuracy) } : nil
        )
    }
}
