import XCTest
@testable import DecenterAds

final class VASTTests: XCTestCase {
    private let inline = """
    <VAST version="3.0"><Ad><InLine>
      <Impression><![CDATA[https://i/1]]></Impression>
      <Error><![CDATA[https://e/[ERRORCODE]]]></Error>
      <Creatives>
        <Creative><Linear skipoffset="00:00:05">
          <Duration>00:00:30</Duration>
          <TrackingEvents><Tracking event="start"><![CDATA[https://t/start]]></Tracking></TrackingEvents>
          <VideoClicks>
            <ClickThrough><![CDATA[https://click/here]]></ClickThrough>
            <ClickTracking><![CDATA[https://ct/1]]></ClickTracking>
          </VideoClicks>
          <MediaFiles>
            <MediaFile delivery="progressive" type="video/mp4" bitrate="4000"><![CDATA[https://m/high.mp4]]></MediaFile>
            <MediaFile delivery="progressive" type="video/mp4" bitrate="900"><![CDATA[https://m/mid.mp4]]></MediaFile>
            <MediaFile delivery="progressive" type="video/mp4" bitrate="300"><![CDATA[https://m/low.mp4]]></MediaFile>
            <MediaFile delivery="streaming" type="application/x-mpegURL"><![CDATA[https://m/live.m3u8]]></MediaFile>
          </MediaFiles>
        </Linear></Creative>
        <Creative><CompanionAds><Companion>
          <TrackingEvents><Tracking event="creativeView"><![CDATA[https://t/companion]]></Tracking></TrackingEvents>
        </Companion></CompanionAds></Creative>
      </Creatives>
    </InLine></Ad></VAST>
    """

    func testInlineFields() throws {
        let document = try VASTDocument.parse(Data(inline.utf8))
        XCTAssertTrue(document.isInline)
        XCTAssertEqual(document.impressions, ["https://i/1"])
        XCTAssertEqual(document.duration, 30)
        XCTAssertEqual(document.skipOffset, 5)
        XCTAssertEqual(document.clickThrough?.absoluteString, "https://click/here")
        XCTAssertEqual(document.bestMedia?.absoluteString, "https://m/mid.mp4")
        XCTAssertEqual(document.tracking["start"], ["https://t/start"])
        XCTAssertNil(document.tracking["creativeView"], "companion trackers must not fire with the video")
    }

    func testPercentSkipOffset() {
        XCTAssertEqual(VASTDocument.seconds("10%", duration: 30), 3)
        XCTAssertEqual(VASTDocument.seconds("00:01:02.500"), 62.5)
        XCTAssertNil(VASTDocument.seconds("soon"))
    }

    func testMalformedAndEmpty() {
        XCTAssertThrowsError(try VASTDocument.parse(Data("<VAST><oops".utf8)))
        let expectation = expectation(description: "no ad")
        VASTLoader.resolve(xml: Data("<VAST version=\"3.0\"></VAST>".utf8)) { result in
            if case .failure(let error) = result { XCTAssertEqual(error, .noAd) } else { XCTFail("expected no ad") }
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 2)
    }

    func testResolveInline() {
        let expectation = expectation(description: "resolved")
        VASTLoader.resolve(xml: Data(inline.utf8)) { result in
            if case .success(let ad) = result {
                XCTAssertEqual(ad.mediaURL.absoluteString, "https://m/mid.mp4")
                XCTAssertEqual(ad.clickTrackers, ["https://ct/1"])
            } else {
                XCTFail("expected an ad")
            }
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 2)
    }
}
