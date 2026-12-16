import XCTest
@testable import DecenterAds

final class ErrorCodeTests: XCTestCase {
    func testCodesMatchAndroid() {
        XCTAssertEqual(DecenterAdsError.noFill.code, 204)
        XCTAssertEqual(DecenterAdsError.notStarted.code, 1000)
        XCTAssertEqual(DecenterAdsError.badResponse(500).code, 1001)
        XCTAssertEqual(DecenterAdsError.network(URLError(.timedOut)).code, 1005)
        XCTAssertEqual(DecenterAdsError.notReady.code, 1007)
        XCTAssertEqual(DecenterAdsError.disabled("off").code, 1009)
        XCTAssertEqual(DecenterAdsError.frequencyCapped("cap").code, 1010)
        XCTAssertEqual(DecenterAdsErrorCode.describe(204), "NO_FILL")
        XCTAssertEqual(DecenterAdsErrorCode.describe(42), "UNKNOWN")
        XCTAssertTrue(DecenterAdsError.noFill.description.hasPrefix("[204]"))
    }
}

final class PodTests: XCTestCase {
    private func ad(_ rid: String, price: Double) -> [String: Any] {
        ["requestId": rid, "ttl": 600, "price": price,
         "ad": ["vast": "<VAST version=\"3.0\"/>", "w": 1280, "h": 720, "adomain": ["\(rid).com"]],
         "trackers": ["impression": ["https://ssp/imp?rid=\(rid)"]]]
    }

    func testPodResponseKeepsEveryAdInOrder() throws {
        var root = ad("r", price: 5)
        root["pod"] = [ad("r", price: 5), ad("r-2", price: 4), ad("r-3", price: 3)]
        let response = try JSONDecoder().decode(AdResponse.self, from: JSONSerialization.data(withJSONObject: root))
        XCTAssertEqual(response.requestId, "r")
        XCTAssertEqual(response.pod?.map(\.requestId), ["r", "r-2", "r-3"])
        XCTAssertEqual(response.pod?[1].trackers?.impression, ["https://ssp/imp?rid=r-2"])
        XCTAssertEqual(response.pod?[1].price, 4)
    }

    func testSingleAdHasNoPod() throws {
        let response = try JSONDecoder().decode(AdResponse.self, from: JSONSerialization.data(withJSONObject: ad("r", price: 1)))
        XCTAssertNil(response.pod)
    }

    func testPodLimits() {
        XCTAssertEqual(DecenterAdsVideoPod(maxAds: 10, maxDurationSec: 5), DecenterAdsVideoPod(maxAds: 6, maxDurationSec: 10))
        XCTAssertEqual(DecenterAdsVideoPod().maxAds, 3)
        XCTAssertEqual(DecenterAdsVideoPod().maxDurationSec, 60)
    }

    func testPlacementSendsPodOnlyWhenSet() throws {
        let with = AdRequest.Placement(id: "v", type: "video", w: 0, h: 0, pod: .init(maxAds: 3, maxDurationSec: 45))
        let without = AdRequest.Placement(id: "v", type: "video", w: 0, h: 0)
        let a = try JSONSerialization.jsonObject(with: JSONEncoder().encode(with)) as? [String: Any]
        let b = try JSONSerialization.jsonObject(with: JSONEncoder().encode(without)) as? [String: Any]
        XCTAssertEqual((a?["pod"] as? [String: Int])?["maxAds"], 3)
        XCTAssertNil(b?["pod"])
    }
}

final class DoctorTests: XCTestCase {
    private func input(started: Bool = true, server: String = "https://ssp.decenterads.com", tracking: String? = "https://track.decenterads.com",
                       skan: Int = 3, privacy: PrivacySignals = PrivacySignals(gdpr: nil, consent: nil, usPrivacy: nil, gpp: nil, gppSid: nil, coppa: false),
                       remote: RemoteConfig = RemoteConfig(), serverStatus: Int? = 200, serverError: String? = nil) -> DoctorInput {
        DoctorInput(started: started, refusal: started ? nil : "the server must be https", appKey: started ? "my-app" : nil,
                    serverURL: started ? URL(string: server) : nil, trackingURL: tracking.flatMap(URL.init(string:)),
                    debugBuild: false, trackingUsageDescription: true, trackingStatus: 3, skAdNetworkIds: skan, online: true,
                    privacy: privacy, remote: remote, remoteStatus: 200, serverStatus: started ? serverStatus : nil, serverError: serverError)
    }

    private func status(_ id: String, _ i: DoctorInput) -> DecenterAdsDoctorCheck.Status? {
        Doctor.evaluate(i).first { $0.id == id }?.status
    }

    func testHealthyIntegrationPasses() {
        let report = DecenterAdsDoctorReport(checks: Doctor.evaluate(input()))
        XCTAssertEqual(report.status, .pass, report.description)
        XCTAssertTrue(report.passed)
    }

    func testNotStartedFailsWithTheReason() {
        let report = DecenterAdsDoctorReport(checks: Doctor.evaluate(input(started: false)))
        XCTAssertFalse(report.passed)
        XCTAssertTrue(report.description.contains("https"))
    }

    func testServerRejectionShowsTheReason() {
        XCTAssertEqual(status("server.app", input(serverStatus: 403, serverError: "bundle mismatch")), .fail)
        XCTAssertTrue(DecenterAdsDoctorReport(checks: Doctor.evaluate(input(serverStatus: 403, serverError: "bundle mismatch"))).description.contains("bundle mismatch"))
    }

    func testIOSChecks() {
        XCTAssertEqual(status("skadnetwork", input(skan: 0)), .warn)
        XCTAssertEqual(status("server.tracking", input(tracking: nil)), .warn)
        XCTAssertEqual(status("server.tracking", input(tracking: "https://other.example")), .warn)
        XCTAssertEqual(status("server.https", input(server: "http://10.0.0.1:8080")), .warn)
    }

    func testAdminSwitchesAndPrivacy() {
        var remote = RemoteConfig()
        remote.enabled = false
        remote.testMode = true
        remote.formats = ["video": false]
        XCTAssertEqual(status("remote.enabled", input(remote: remote)), .fail)
        XCTAssertEqual(status("remote.testMode", input(remote: remote)), .warn)
        XCTAssertEqual(status("remote.formats", input(remote: remote)), .info)
        let gdprNoConsent = PrivacySignals(gdpr: 1, consent: nil, usPrivacy: nil, gpp: nil, gppSid: nil, coppa: false)
        XCTAssertEqual(status("privacy", input(privacy: gdprNoConsent)), .warn)
        XCTAssertTrue(DecenterAdsDoctorReport(checks: Doctor.evaluate(input())).json.contains("\"status\" : \"PASS\""))
    }
}
