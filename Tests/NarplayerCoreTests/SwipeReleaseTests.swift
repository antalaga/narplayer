import XCTest
@testable import NarplayerCore

final class SwipeReleaseTests:XCTestCase {
    func testALongPullTurnsThePage() {
        XCTAssertEqual(SwipeRelease.step(travel:-200,velocity:0,width:1200),1)
        XCTAssertEqual(SwipeRelease.step(travel:200,velocity:0,width:1200),-1)
    }
    func testAShortSlowPullGoesBack() {
        XCTAssertEqual(SwipeRelease.step(travel:-60,velocity:-50,width:1200),0)
        XCTAssertEqual(SwipeRelease.step(travel:0,velocity:-900,width:1200),0)
    }
    func testAQuickFlickTurnsThePage() {
        XCTAssertEqual(SwipeRelease.step(travel:-40,velocity:-700,width:1200),1)
        XCTAssertEqual(SwipeRelease.step(travel:-5,velocity:-700,width:1200),0,"A touch is not a flick.")
    }
    func testFingersThatTurnBackCancel() {
        XCTAssertEqual(SwipeRelease.step(travel:-300,velocity:500,width:1200),0)
    }
}
