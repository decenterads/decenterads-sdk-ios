import SwiftUI

/// SwiftUI wrapper around `DecenterAdsBannerView`: loads an ad when it appears.
///
///     DecenterAdsBanner(placementId: "home_banner")
public struct DecenterAdsBanner: UIViewRepresentable {
    private let placementId: String
    private let size: DecenterAdsBannerSize

    public init(placementId: String, size: DecenterAdsBannerSize = .banner320x50) {
        self.placementId = placementId
        self.size = size
    }

    public func makeUIView(context: Context) -> DecenterAdsBannerView {
        let banner = DecenterAdsBannerView(placementId: placementId, size: size)
        banner.load()
        return banner
    }

    public func updateUIView(_ uiView: DecenterAdsBannerView, context: Context) {}
}
