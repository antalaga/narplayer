import XCTest
@testable import NarplayerCore

final class RhythmTests: XCTestCase {
    /// A quiet hum with a hit every 10 steps: each hit is a beat, and nothing else is.
    func testHitsBecomeBeats() {
        let energy=(0..<100).map { $0%10 == 5 ? Float(0.9):Float(0.1) }
        let rhythm=Rhythm(energy:energy)
        XCTAssertEqual(rhythm.beats,[5,15,25,35,45,55,65,75,85,95])
        XCTAssertEqual(rhythm.energy.max(),1)
        XCTAssertEqual(rhythm.onsets[5],1,accuracy:0.001)
        XCTAssertEqual(rhythm.onsets[6],0)
    }
    func testBeatsBeforeAStep() {
        let rhythm=Rhythm(energy:(0..<100).map { $0%10 == 5 ? Float(0.9):Float(0.1) })
        XCTAssertEqual(rhythm.beats(before:40,span:20),[35,25])
        XCTAssertEqual(rhythm.beats(before:35,span:1),[35])
        XCTAssertEqual(rhythm.beats(before:3,span:50),[])
        XCTAssertEqual(rhythm.beatCount(upTo:4),0)
        XCTAssertEqual(rhythm.beatCount(upTo:15),2)
        XCTAssertEqual(rhythm.beatCount(upTo:500),10)
    }
    /// Travel grows faster in loud parts and ends at the step count.
    func testTravelFollowsEnergy() {
        let rhythm=Rhythm(energy:[Float](repeating:0.1,count:50)+[Float](repeating:1,count:50))
        XCTAssertEqual(rhythm.travel.last!,100,accuracy:0.01)
        XCTAssertGreaterThan(rhythm.travel[99]-rhythm.travel[89],(rhythm.travel[49]-rhythm.travel[39])*5)
    }
    func testSilenceHasNoBeats() {
        XCTAssertEqual(Rhythm(energy:[Float](repeating:0,count:30)).beats,[])
        XCTAssertEqual(Rhythm(energy:[]).beats,[])
    }

    func testQuietPassagesSwellAndDriftLessThanLoudOnes() {
        let quiet=Rhythm(energy:[Float](repeating:0.02,count:100))
        let loud=Rhythm(energy:[Float](repeating:0.32,count:100))
        let calm=quiet.motion(at:2),strong=loud.motion(at:2)
        XCTAssertGreaterThan(strong.level,calm.level*3)
        XCTAssertGreaterThan(strong.drift,calm.drift*3)
        XCTAssertEqual(calm.pulse,0)
        XCTAssertEqual(strong.pulse,0)
    }

    func testBassHitBuildsAndDecaysAtPlaybackTime() {
        let rms=[Float](repeating:0.22,count:100)
        var bass=[Float](repeating:0.01,count:100)
        bass[25]=0.22
        let rhythm=Rhythm(energy:rms,bass:bass,stepSeconds:0.04)
        XCTAssertEqual(rhythm.beats,[25])
        XCTAssertEqual(rhythm.motion(at:0.99).pulse,0)
        XCTAssertEqual(rhythm.motion(at:1).pulse,0)
        let hit=rhythm.motion(at:1.07)
        XCTAssertGreaterThan(hit.pulse,0.5)
        XCTAssertLessThan(rhythm.motion(at:1.38).pulse,hit.pulse)
        XCTAssertEqual(rhythm.motion(at:1.63).pulse,0)
        XCTAssertEqual(rhythm.motion(at:1.07),hit)
    }
}
