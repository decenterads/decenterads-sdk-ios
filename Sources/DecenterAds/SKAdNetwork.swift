import StoreKit
import UIKit

/// `bid.ext.skadn` from the IAB SKAdNetwork extension.
struct SKAdParameters: Decodable {
    struct Fidelity: Decodable {
        let fidelity: Int
        let nonce: String
        let timestamp: String
        let signature: String
    }

    let version: String
    let network: String
    let itunesitem: String
    let sourceapp: String
    let sourceidentifier: String?
    let campaign: String?
    let fidelities: [Fidelity]?
    let nonce: String?
    let timestamp: String?
    let signature: String?

    /// StoreKit-rendered ads attribute with fidelity 1; before 2.2 the values sit at the root.
    var clickSignature: (nonce: String, timestamp: String, signature: String)? {
        if let fidelity = fidelities?.first(where: { $0.fidelity == 1 }) {
            return (fidelity.nonce, fidelity.timestamp, fidelity.signature)
        }
        if let nonce = nonce, let timestamp = timestamp, let signature = signature {
            return (nonce, timestamp, signature)
        }
        return nil
    }

    func storeParameters() -> [String: Any]? {
        guard let click = clickSignature, let item = Int(itunesitem), let source = Int(sourceapp),
              let time = Int64(click.timestamp), let nonce = UUID(uuidString: click.nonce) else { return nil }
        var parameters: [String: Any] = [
            SKStoreProductParameterITunesItemIdentifier: NSNumber(value: item),
            SKStoreProductParameterAdNetworkIdentifier: network,
            SKStoreProductParameterAdNetworkVersion: version,
            SKStoreProductParameterAdNetworkNonce: nonce,
            SKStoreProductParameterAdNetworkTimestamp: NSNumber(value: time),
            SKStoreProductParameterAdNetworkAttributionSignature: click.signature,
            SKStoreProductParameterAdNetworkSourceAppStoreIdentifier: NSNumber(value: source),
        ]
        if #available(iOS 16.1, *), let id = sourceidentifier.flatMap(Int.init) {
            parameters[SKStoreProductParameterAdNetworkSourceIdentifier] = NSNumber(value: id)
        } else if let campaign = campaign.flatMap(Int.init) {
            parameters[SKStoreProductParameterAdNetworkCampaignIdentifier] = NSNumber(value: campaign)
        }
        return parameters
    }
}

enum SKAdNetworkInfo {
    /// `SKAdNetworkItems` of the host app, lowercase as the IAB extension asks.
    static func declaredIds(in info: [String: Any]?) -> [String] {
        let items = info?["SKAdNetworkItems"] as? [[String: Any]] ?? []
        return items.compactMap { ($0["SKAdNetworkIdentifier"] as? String)?.lowercased() }
    }

    /// Versions this OS can attribute.
    static var supportedVersions: [String] {
        var versions = ["2.0"]
        if #available(iOS 14.1, *) { versions.append("2.1") }
        if #available(iOS 14.5, *) { versions.append("2.2") }
        if #available(iOS 14.6, *) { versions.append("3.0") }
        if #available(iOS 16.1, *) { versions.append("4.0") }
        return versions
    }

    @MainActor
    static func current() -> AdRequest.Skadn? {
        let ids = declaredIds(in: Bundle.main.infoDictionary)
        return ids.isEmpty ? nil : .init(versions: supportedVersions, ids: ids)
    }
}

/// Where a click goes: the StoreKit sheet when the buyer signed an install, otherwise the browser.
@MainActor
enum AdClickRouter {
    private final class StoreDelegate: NSObject, SKStoreProductViewControllerDelegate {
        static let shared = StoreDelegate()
        func productViewControllerDidFinish(_ controller: SKStoreProductViewController) {
            controller.presentingViewController?.dismiss(animated: true)
        }
    }

    static func open(_ url: URL?, skadn: SKAdParameters?, from view: UIView?) {
        if let parameters = skadn?.storeParameters(), let top = topViewController(from: view) {
            if let url = url, url.scheme?.hasPrefix("http") == true {
                AdClient.fire([url.absoluteString], label: "click url")
            }
            let store = SKStoreProductViewController()
            store.delegate = StoreDelegate.shared
            store.loadProduct(withParameters: parameters)
            top.present(store, animated: true)
        } else if let url = url {
            UIApplication.shared.open(url)
        }
    }

    private static func topViewController(from view: UIView?) -> UIViewController? {
        let keyWindow = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        var top = (view?.window ?? keyWindow)?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
