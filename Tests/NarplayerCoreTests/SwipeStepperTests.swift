import XCTest
@testable import NarplayerCore

final class SwipeStepperTests: XCTestCase {
    func testFingersLeftGoNextAndRightGoPrevious() {
        var swipe=SwipeStepper()
        swipe.begin()
        XCTAssertEqual(swipe.step(fingerDX:-20,dy:1),0)
        XCTAssertEqual(swipe.step(fingerDX:-20,dy:0),0)
        XCTAssertEqual(swipe.step(fingerDX:-20,dy:0),1)
        swipe.begin()
        XCTAssertEqual(swipe.step(fingerDX:30,dy:0),0)
        XCTAssertEqual(swipe.step(fingerDX:30,dy:0),-1)
    }

    func testOneSwipeMovesOneItem() {
        var swipe=SwipeStepper()
        swipe.begin()
        XCTAssertEqual(swipe.step(fingerDX:-60,dy:0),1)
        XCTAssertEqual(swipe.step(fingerDX:-200,dy:0),0)
        XCTAssertEqual(swipe.step(fingerDX:300,dy:0),0)
        swipe.begin()
        XCTAssertEqual(swipe.step(fingerDX:-60,dy:0),1)
    }

    func testAnUpAndDownScrollThatDriftsSidewaysIsNotASwipe() {
        var swipe=SwipeStepper()
        swipe.begin()
        XCTAssertEqual(swipe.step(fingerDX:-2,dy:-8),0)
        XCTAssertEqual(swipe.axis,.vertical)
        XCTAssertEqual(swipe.step(fingerDX:-100,dy:-5),0)
    }

    func testTinyMovementDoesNotDecide() {
        var swipe=SwipeStepper()
        swipe.begin()
        XCTAssertEqual(swipe.step(fingerDX:-2,dy:1),0)
        XCTAssertEqual(swipe.axis,.undecided)
    }
}
