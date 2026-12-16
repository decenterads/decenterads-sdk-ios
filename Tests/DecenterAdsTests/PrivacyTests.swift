import XCTest
@testable import DecenterAds

final class PrivacyTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "ownsdk.tests")
        defaults.removePersistentDomain(forName: "ownsdk.tests")
    }

    func testNoSignalsAllowsIdentifiers() {
        let signals = PrivacySignals.read(from: defaults, childDirected: false)
        XCTAssertNil(signals.gdpr)
        XCTAssertTrue(signals.mayUseIdentifiers)
    }

    func testGdprWithoutConsentBlocksIdentifiers() {
        defaults.set(1, forKey: "IABTCF_gdprApplies")
        XCTAssertFalse(PrivacySignals.read(from: defaults, childDirected: false).mayUseIdentifiers)
        defaults.set("TCSTRING", forKey: "IABTCF_TCString")
        let signals = PrivacySignals.read(from: defaults, childDirected: false)
        XCTAssertEqual(signals.gdpr, 1)
        XCTAssertEqual(signals.consent, "TCSTRING")
        XCTAssertFalse(signals.mayUseIdentifiers, "a TC string alone is not consent")
        defaults.set("1111111111", forKey: "IABTCF_PurposeConsents")
        XCTAssertTrue(PrivacySignals.read(from: defaults, childDirected: false).mayUseIdentifiers)
        defaults.set("0000000000", forKey: "IABTCF_PurposeConsents")
        XCTAssertFalse(PrivacySignals.read(from: defaults, childDirected: false).mayUseIdentifiers, "reject all")
    }

    func testUsPrivacyOptOutBlocksIdentifiers() {
        defaults.set("1YYN", forKey: "IABUSPrivacy_String")
        XCTAssertFalse(PrivacySignals.read(from: defaults, childDirected: false).mayUseIdentifiers)
        defaults.set("1YNN", forKey: "IABUSPrivacy_String")
        XCTAssertTrue(PrivacySignals.read(from: defaults, childDirected: false).mayUseIdentifiers)
    }

    func testChildDirectedBlocksIdentifiers() {
        let signals = PrivacySignals.read(from: defaults, childDirected: true)
        XCTAssertTrue(signals.coppa)
        XCTAssertFalse(signals.mayUseIdentifiers)
    }
}

final class AdPageTests: XCTestCase {
    private func ad(_ html: String) -> AdResponse.Ad {
        AdResponse.Ad(html: html, w: 320, h: 50, adomain: nil)
    }

    @MainActor
    func testFullPageIsKept() {
        let html = "<!DOCTYPE html><HTML><body>x</body></HTML>"
        XCTAssertEqual(AdWebView.page(for: ad(html)), html)
    }

    @MainActor
    func testFragmentIsWrapped() {
        let page = AdWebView.page(for: ad("<script>x</script>"))
        XCTAssertTrue(page.contains("<script>x</script>"))
        XCTAssertTrue(page.contains("width=320"))
    }

    func testMraidPlacementIsInjected() {
        XCTAssertTrue(MRAID.script(placementType: "interstitial").contains("placement = 'interstitial'"))
        XCTAssertTrue(MRAID.script(placementType: "inline").contains("messageHandlers.ownsdk"))
    }
}
