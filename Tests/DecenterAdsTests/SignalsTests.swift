import XCTest
@testable import DecenterAds

final class SignalsTests: XCTestCase {
    func testDeclaredSkadnetIdsAreLowercase() {
        let info: [String: Any] = ["SKAdNetworkItems": [["SKAdNetworkIdentifier": "ABC123.SKAdNetwork"]]]
        XCTAssertEqual(SKAdNetworkInfo.declaredIds(in: info), ["abc123.skadnetwork"])
        XCTAssertEqual(SKAdNetworkInfo.declaredIds(in: nil), [])
    }

    func testVersionsListOldestFirst() {
        XCTAssertEqual(SKAdNetworkInfo.supportedVersions.first, "2.0")
    }

    private func decode(_ json: String) throws -> SKAdParameters {
        try JSONDecoder().decode(SKAdParameters.self, from: Data(json.utf8))
    }

    func testClickUsesFidelityOne() throws {
        let params = try decode("""
        {"version":"4.0","network":"n.skadnetwork","itunesitem":"123","sourceapp":"456","sourceidentifier":"1234",
         "fidelities":[{"fidelity":0,"nonce":"x","timestamp":"1","signature":"view"},
                       {"fidelity":1,"nonce":"473b1a16-b4ef-43ad-9591-fcf3aefa82a7","timestamp":"1594406341","signature":"click"}]}
        """)
        XCTAssertEqual(params.clickSignature?.signature, "click")
        XCTAssertNotNil(params.storeParameters())
    }

    func testRootSignatureBefore22() throws {
        let params = try decode("""
        {"version":"2.0","network":"n","itunesitem":"123","sourceapp":"456","campaign":"7",
         "nonce":"473b1a16-b4ef-43ad-9591-fcf3aefa82a7","timestamp":"1594406341","signature":"root"}
        """)
        XCTAssertEqual(params.clickSignature?.signature, "root")
    }

    func testBadSkadnOpensNoSheet() throws {
        let params = try decode("""
        {"version":"4.0","network":"n","itunesitem":"not-a-number","sourceapp":"456"}
        """)
        XCTAssertNil(params.storeParameters())
    }

    func testPersonalTargetingIsDroppedWithoutConsent() {
        var targeting = DecenterAdsTargeting()
        targeting.appKeywords = ["game"]
        targeting.userKeywords = ["sport"]
        targeting.externalIds = [.init(source: "x.com", id: "1")]
        targeting.location = .init(latitude: 1, longitude: 2)
        let denied = targeting.encoded(allowPersonal: false)
        XCTAssertEqual(denied.appKeywords, "game")
        XCTAssertNil(denied.userKeywords)
        XCTAssertNil(denied.eids)
        XCTAssertNil(denied.location)
        XCTAssertEqual(targeting.encoded(allowPersonal: true).eids?.first?.source, "x.com")
    }

    func testAudioPicksAudioMedia() throws {
        let xml = """
        <VAST version="4.2"><Ad><InLine><Creatives><Creative><Linear><Duration>00:00:10</Duration><MediaFiles>
          <MediaFile delivery="progressive" type="video/mp4" bitrate="500"><![CDATA[https://m/v.mp4]]></MediaFile>
          <MediaFile delivery="progressive" type="audio/mpeg" bitrate="128"><![CDATA[https://m/a.mp3]]></MediaFile>
        </MediaFiles></Linear></Creative></Creatives></InLine></Ad></VAST>
        """
        XCTAssertEqual(try VASTDocument.parse(Data(xml.utf8), audio: true).bestMedia?.absoluteString, "https://m/a.mp3")
        XCTAssertEqual(try VASTDocument.parse(Data(xml.utf8)).bestMedia?.absoluteString, "https://m/v.mp4")
    }
}

final class VisibleClockTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testCountsRealTimeNotTicks() {
        var clock = VisibleClock()
        XCTAssertEqual(clock.tick(now: start), 0)
        XCTAssertEqual(clock.tick(now: start.addingTimeInterval(0.25)), 0.25, accuracy: 0.001)
        XCTAssertEqual(clock.tick(now: start.addingTimeInterval(0.5)), 0.5, accuracy: 0.001)
    }

    func testGapRestarts() {
        var clock = VisibleClock()
        _ = clock.tick(now: start)
        XCTAssertEqual(clock.tick(now: start.addingTimeInterval(60)), 0)
    }

    func testResetRestarts() {
        var clock = VisibleClock()
        _ = clock.tick(now: start)
        clock.reset()
        XCTAssertEqual(clock.tick(now: start.addingTimeInterval(0.25)), 0)
    }
}
