import UIKit
import DecenterAds
import UserMessagingPlatform

/// GDPR / US-states consent form via Google UMP. Call `gather(from:)` before the first ad request.
/// The form writes the answer to the standard IAB keys (TCF v2, GPP), which DecenterAds reads by itself.
/// Needs `GADApplicationIdentifier` in Info.plist and a message published in the AdMob console (Privacy & messaging).
@MainActor
public enum DecenterAdsConsent {
    /// Debug only: pretend the device is in this region. Works on test devices and the simulator.
    public enum DebugGeography {
        case disabled, eea, regulatedUSState, other
    }

    public struct Options {
        public var testDeviceIdentifiers: [String]
        public var debugGeography: DebugGeography
        /// The user is under the age of consent: no personalised ads.
        public var underAgeOfConsent: Bool

        public init(testDeviceIdentifiers: [String] = [], debugGeography: DebugGeography = .disabled, underAgeOfConsent: Bool = false) {
            self.testDeviceIdentifiers = testDeviceIdentifiers
            self.debugGeography = debugGeography
            self.underAgeOfConsent = underAgeOfConsent
        }
    }

    public struct Result: CustomStringConvertible {
        /// Ads may be requested: consent given, or not needed in this region.
        public let canRequestAds: Bool
        /// Show a "Privacy settings" item that calls `showPrivacyOptions(from:)` (GDPR requires it).
        public let privacyOptionsRequired: Bool
        /// What went wrong, or nil. On an error the last known answer still applies.
        public let error: String?

        public var description: String {
            "canRequestAds=\(canRequestAds), privacyOptionsRequired=\(privacyOptionsRequired)" + (error.map { ", error=\($0)" } ?? "")
        }
    }

    /// Updates the consent status and shows the form if this user still has to answer it.
    public static func gather(from viewController: UIViewController, options: Options = Options(),
                              completion: @escaping @MainActor (Result) -> Void) {
        let parameters = RequestParameters()
        parameters.isTaggedForUnderAgeOfConsent = options.underAgeOfConsent
        if options.debugGeography != .disabled || !options.testDeviceIdentifiers.isEmpty {
            let debug = DebugSettings()
            debug.testDeviceIdentifiers = options.testDeviceIdentifiers
            switch options.debugGeography {
            case .eea: debug.geography = .EEA
            case .regulatedUSState: debug.geography = .regulatedUSState
            case .other: debug.geography = .other
            case .disabled: break
            }
            parameters.debugSettings = debug
        }
        ConsentInformation.shared.requestConsentInfoUpdate(with: parameters) { error in
            Task { @MainActor in
                if let error = error {
                    return finish(error.localizedDescription, completion)
                }
                ConsentForm.loadAndPresentIfRequired(from: viewController) { formError in
                    Task { @MainActor in finish(formError?.localizedDescription, completion) }
                }
            }
        }
    }

    /// True once the user answered, or when no consent is needed.
    public static var canRequestAds: Bool { ConsentInformation.shared.canRequestAds }

    /// The app must offer a way to change the answer when this is true.
    public static var isPrivacyOptionsRequired: Bool {
        ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }

    /// Opens the form again (the app's "Privacy settings" item).
    public static func showPrivacyOptions(from viewController: UIViewController, completion: @escaping @MainActor (Result) -> Void) {
        ConsentForm.presentPrivacyOptionsForm(from: viewController) { error in
            Task { @MainActor in finish(error?.localizedDescription, completion) }
        }
    }

    /// Testing only: forgets the answer, so the form shows again.
    public static func reset() {
        ConsentInformation.shared.reset()
    }

    private static func finish(_ error: String?, _ completion: @escaping @MainActor (Result) -> Void) {
        let result = Result(canRequestAds: canRequestAds, privacyOptionsRequired: isPrivacyOptionsRequired, error: error)
        if DecenterAds.debugLogging { print("[\(DecenterAds.name)] consent: \(result)") }
        completion(result)
    }
}
