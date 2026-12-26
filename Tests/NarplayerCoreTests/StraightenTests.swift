import XCTest
@testable import NarplayerCore

final class StraightenTests:XCTestCase {
    /// A bright field over a dark one, with the line between them leaning clockwise.
    private func horizon(_ degrees:Double)->[UInt8] {
        let slope=tan(degrees * .pi/180)
        return (0..<240).flatMap { y in (0..<320).map { x in
            let d=Double(y)-120-(Double(x)-160)*slope
            return UInt8(125-75*min(1,max(-1,d)))
        } }
    }
    func testAHorizonIsLevelled() {
        for lean in [-9.0,-4,-1.5,1,3.9,8] {
            let found=Straighten.angle(grey:horizon(lean),width:320,height:240)
            XCTAssertNotNil(found,"\(lean)")
            XCTAssertEqual(found ?? 0,-lean,accuracy:0.35)
        }
    }
    func testAStraightOrEmptyPictureStays() {
        XCTAssertNil(Straighten.angle(grey:horizon(0),width:320,height:240))
        XCTAssertNil(Straighten.angle(grey:[UInt8](repeating:90,count:320*240),width:320,height:240))
        var random=SystemRandomNumberGenerator()
        XCTAssertNil(Straighten.angle(grey:(0..<320*240).map { _ in UInt8.random(in:0...255,using:&random) },width:320,height:240))
    }
    func testCover() {
        XCTAssertEqual(Straighten.cover(CGSize(width:200,height:100),degrees:0),1)
        XCTAssertEqual(Straighten.cover(CGSize(width:100,height:100),degrees:45),2.0.squareRoot(),accuracy:1e-9)
    }
}
