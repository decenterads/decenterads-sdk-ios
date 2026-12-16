// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DecenterAds",
    platforms: [.iOS(.v14)],
    products: [
        .library(name: "DecenterAds", targets: ["DecenterAds"]),
        // optional: GDPR / US-states consent form via Google UMP; apps that do not add it do not link UMP
        .library(name: "DecenterAdsConsent", targets: ["DecenterAdsConsent"]),
    ],
    dependencies: [
        .package(url: "https://github.com/googleads/swift-package-manager-google-user-messaging-platform.git", from: "3.1.0"),
    ],
    targets: [
        .target(name: "DecenterAds", path: "Sources/DecenterAds", resources: [.process("Resources/PrivacyInfo.xcprivacy")]),
        .target(
            name: "DecenterAdsConsent",
            dependencies: [
                "DecenterAds",
                .product(name: "GoogleUserMessagingPlatform", package: "swift-package-manager-google-user-messaging-platform"),
            ],
            path: "Sources/DecenterAdsConsent"
        ),
        .testTarget(name: "DecenterAdsTests", dependencies: ["DecenterAds"], path: "Tests/DecenterAdsTests"),
    ]
)
