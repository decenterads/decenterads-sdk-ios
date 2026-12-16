import XCTest
@testable import DecenterAds

final class RemoteConfigTests: XCTestCase {
    private func decode(_ json: String) throws -> RemoteConfig {
        try JSONDecoder().decode(RemoteConfig.self, from: Data(json.utf8))
    }

    func testServerResponseDecodes() throws {
        let config = try decode("""
        {"enabled":true,"testMode":false,"logLevel":"debug","ttlSec":300,"requestTimeoutSec":2,
         "formats":{"banner":true,"video":false},"banner":{"refreshSec":45},
         "fullscreen":{"minIntervalSec":60,"maxPerSession":3,"closeDelaySec":5},
         "placements":{"home":{"enabled":true,"type":"banner","refreshSec":90},"off":{"enabled":false}},
         "somethingNew":{"the":"sdk ignores it"}}
        """)
        XCTAssertTrue(config.debugLogging)
        XCTAssertEqual(config.ttl, 300)
        XCTAssertEqual(config.requestTimeout, 2)
        XCTAssertEqual(config.fullscreen?.maxPerSession, 3)
    }

    func testEmptyConfigAllowsEverything() throws {
        let config = try decode("{}")
        XCTAssertNil(config.blockReason(placementId: "any", type: "banner"))
        XCTAssertNil(config.bannerRefresh(placementId: "any"))
        XCTAssertEqual(config.ttl, RemoteConfig.defaultTTL)
        XCTAssertNil(config.requestTimeout)
    }

    func testSwitchesBlockRequests() throws {
        let config = try decode("""
        {"formats":{"video":false},"placements":{"off":{"enabled":false}}}
        """)
        XCTAssertNotNil(config.blockReason(placementId: "v", type: "video"))
        XCTAssertNotNil(config.blockReason(placementId: "off", type: "banner"))
        XCTAssertNil(config.blockReason(placementId: "on", type: "banner"))
        XCTAssertNotNil(try decode(#"{"enabled":false}"#).blockReason(placementId: "on", type: "banner"))
    }

    func testPlacementRefreshWinsOverAppRefresh() throws {
        let config = try decode("""
        {"banner":{"refreshSec":45},"placements":{"home":{"refreshSec":90},"still":{"refreshSec":0}}}
        """)
        XCTAssertEqual(config.bannerRefresh(placementId: "home"), 90)
        XCTAssertEqual(config.bannerRefresh(placementId: "other"), 45)
        XCTAssertEqual(config.bannerRefresh(placementId: "still"), 0)
    }

    func testTTLHasAFloor() throws {
        XCTAssertEqual(try decode(#"{"ttlSec":1}"#).ttl, RemoteConfig.minimumTTL)
    }

    func testPacingCapsPerSessionAndInterval() {
        var pacing = FullscreenPacing()
        let rules = RemoteConfig.Fullscreen(minIntervalSec: 60, maxPerSession: 2, closeDelaySec: nil)
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertNil(pacing.blockReason(now: start, rules: rules))
        pacing.recordShow(now: start)
        XCTAssertNotNil(pacing.blockReason(now: start.addingTimeInterval(30), rules: rules))
        XCTAssertNil(pacing.blockReason(now: start.addingTimeInterval(61), rules: rules))
        pacing.recordShow(now: start.addingTimeInterval(61))
        XCTAssertNotNil(pacing.blockReason(now: start.addingTimeInterval(10_000), rules: rules))
        XCTAssertNil(pacing.blockReason(now: start.addingTimeInterval(10_000), rules: nil))
    }
}
