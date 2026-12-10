import XCTest
@testable import NarplayerCore

final class VolumeGateTests: XCTestCase {
    func testStopsAtFullThenTwoMorePushesGoPast() {
        var gate=VolumeGate()
        var volume:Float=0.9
        // One long swipe: it stops at 100 % and the rest of the swipe does nothing.
        volume=gate.next(from:volume,step:0.05,time:0.00);XCTAssertEqual(volume,0.95,accuracy:0.0001)
        volume=gate.next(from:volume,step:0.1,time:0.02);XCTAssertEqual(volume,1)
        volume=gate.next(from:volume,step:0.1,time:0.04);XCTAssertEqual(volume,1)
        // First push after a pause: still 100 %.
        volume=gate.next(from:volume,step:0.1,time:0.6);XCTAssertEqual(volume,1)
        volume=gate.next(from:volume,step:0.1,time:0.62);XCTAssertEqual(volume,1)
        // Second push: past 100 %, then free up to 200 %.
        volume=gate.next(from:volume,step:0.1,time:1.2);XCTAssertEqual(volume,1.1,accuracy:0.0001)
        volume=gate.next(from:volume,step:0.1,time:1.22);XCTAssertEqual(volume,1.2,accuracy:0.0001)
        for t in 0..<20 { volume=gate.next(from:volume,step:0.1,time:2+Double(t)) }
        XCTAssertEqual(volume,VolumeGate.maximum)
    }

    func testPushesFarApartDoNotCount() {
        var gate=VolumeGate()
        var volume:Float=1
        volume=gate.next(from:volume,step:0.1,time:0);XCTAssertEqual(volume,1)
        volume=gate.next(from:volume,step:0.1,time:10);XCTAssertEqual(volume,1)
        volume=gate.next(from:volume,step:0.1,time:11);XCTAssertEqual(volume,1.1,accuracy:0.0001)
    }

    func testGoingDownIsFreeAndStartsTheCountAgain() {
        var gate=VolumeGate()
        var volume:Float=1.5
        volume=gate.next(from:volume,step:-0.6,time:0);XCTAssertEqual(volume,0.9,accuracy:0.0001)
        volume=gate.next(from:volume,step:-2,time:0.1);XCTAssertEqual(volume,0)
        volume=gate.next(from:1,step:-0.1,time:0.2);XCTAssertEqual(volume,0.9,accuracy:0.0001)
    }

    func testLimiterLeavesQuietSoundAloneAndRoundsOffPeaks() {
        XCTAssertEqual(SoftLimiter.limit(0.5),0.5)
        XCTAssertEqual(SoftLimiter.limit(-0.8),-0.8)
        for x:Float in [0.9,1.5,3,10] {
            let y=SoftLimiter.limit(x)
            XCTAssertLessThanOrEqual(y,1);XCTAssertGreaterThan(y,0.8)
            XCTAssertEqual(SoftLimiter.limit(-x),-y)
        }
        XCTAssertLessThan(SoftLimiter.limit(1.2),SoftLimiter.limit(1.5))
    }
}
