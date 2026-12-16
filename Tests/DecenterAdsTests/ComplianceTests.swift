import XCTest
@testable import DecenterAds

/// The App Review rules the SDK enforces on its own.
final class ComplianceTests: XCTestCase {
    private func bundle(named name: String, info: [String: Any]) throws -> Bundle {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: info.merging(["CFBundleIdentifier": "x.y"]) { a, _ in a }, format: .xml, options: 0)
        try data.write(to: dir.appendingPathComponent("Info.plist"))
        return try XCTUnwrap(Bundle(url: dir))
    }

    func testNoAdsInExtensionsOrAppClips() throws {
        XCTAssertNotNil(DecenterAds.hostRefusal(bundle: try bundle(named: "Widget.appex", info: [:])))
        XCTAssertNotNil(DecenterAds.hostRefusal(bundle: try bundle(named: "Clip.app", info: ["NSAppClip": [:]])))
        XCTAssertNil(DecenterAds.hostRefusal(bundle: try bundle(named: "Main.app", info: [:])))
    }

    func testCloseDelayIsCappedAtFiveSeconds() {
        XCTAssertEqual(FullscreenAdController.maxCloseDelay, 5)
        XCTAssertEqual(VideoAdController.maxSkipDelay, 5)
    }

    func testResponseWithWhyThisAdDecodes() throws {
        let json = """
        {"requestId":"r1","ttl":1800,"ad":{"html":"<b>ad</b>","w":320,"h":50,"adomain":["a.example"]},
         "trackers":{"win":[],"billing":[],"impression":["https://s/i"],"click":["https://s/c"]},
         "info":{"requestId":"r1","advertiser":"a.example","creativeId":"c1","test":true,
                 "targeting":[{"id":"app","value":"Demo (1)"},{"id":"advertising_id","value":"no"}]}}
        """
        let response = try JSONDecoder().decode(AdResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.info?.advertiser, "a.example")
        XCTAssertEqual(response.info?.targeting.count, 2)
    }

    func testEveryReportReasonAndTargetingIdHasText() {
        DecenterAdsReportReason.allCases.forEach { XCTAssertNotEqual(SDKText.t("r.\($0.rawValue)"), "r.\($0.rawValue)") }
        ["app", "format", "device", "os", "language", "connection", "ip", "timezone", "precise_location", "advertising_id", "keywords", "privacy"]
            .forEach { XCTAssertNotEqual(SDKText.t("t.\($0)"), "t.\($0)") }
    }

    func testInfoButtonHasA44PointTouchArea() {
        let button = AdInfoButton()
        button.frame = CGRect(x: 0, y: 0, width: 20, height: 20)
        XCTAssertTrue(button.point(inside: CGPoint(x: -10, y: -10), with: nil))
        XCTAssertFalse(button.point(inside: CGPoint(x: -15, y: -15), with: nil))
    }
}
