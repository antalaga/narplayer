import XCTest
@testable import NarplayerCore

final class AutoToneTests:XCTestCase {
    /// A well lit scene: all tones from black to white, with some colour.
    private let good:[SIMD3<Float>]=(0..<2000).map { i in
        let t=Float(i)/1999,s=Float(i%7)/7*0.2
        return SIMD3(min(1,t+s*t*(1-t)),t,max(0,t-s*t*(1-t)))
    }
    private func middle(_ tone:AutoTone,_ samples:[SIMD3<Float>])->Double { samples.map { tone.apply(SIMD3<Double>($0)).y }.sorted()[samples.count/2] }
    func testAGoodPictureHardlyChanges() {
        let tone=AutoTone(samples:good)
        for x in [0.0,0.25,0.5,0.75,1] { XCTAssertEqual(tone.apply(SIMD3(repeating:x)).y,x,accuracy:0.05) }
    }
    func testDarkAndFadedPicturesBecomeWellLit() {
        let dark=good.map { $0*0.3 },faded=good.map { $0*0.4+0.3 }
        XCTAssertEqual(middle(AutoTone(samples:dark),dark),0.5,accuracy:0.08)
        XCTAssertEqual(middle(AutoTone(samples:faded),faded),0.5,accuracy:0.08)
        let tone=AutoTone(samples:faded)
        XCTAssertLessThan(tone.apply(SIMD3(repeating:0.3)).y,0.06);XCTAssertGreaterThan(tone.apply(SIMD3(repeating:0.7)).y,0.95)
    }
    func testAColourCastBecomesWeaker() {
        let warm=good.map { $0*SIMD3(1,0.92,0.8) },tone=AutoTone(samples:warm)
        let c=tone.apply(SIMD3(0.5,0.46,0.4));XCTAssertLessThan(c.x-c.z,0.08)
    }
    func testOneFlatColourStays() {
        let tone=AutoTone(samples:[SIMD3<Float>](repeating:SIMD3(0.2,0.3,0.4),count:500))
        XCTAssertEqual(tone,AutoTone())
    }
}
