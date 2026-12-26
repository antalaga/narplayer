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
    /// A wall with a ceiling line and two pictures on it, seen by a camera that is turned to the side (yaw), looks up or
    /// down (pitch) and leans (roll clockwise as seen in the picture).
    private func wall(yaw:Double,pitch:Double,roll:Double)->[UInt8] {
        let w=480,h=360,f=430.0,r=Double.pi/180
        // Each shape: left, top, right, bottom on the wall, 3 m away, and its brightness.
        let shapes=[(-9.0,-9.0,9.0,-0.85,150.0),(-1.0,-0.45,-0.35,0.45,60),(0.3,-0.4,0.8,0.35,90)]
        return (0..<h).flatMap { y in (0..<w).map { x in
            var sum=0.0
            for (dx,dy) in [(0.25,0.25),(0.75,0.25),(0.25,0.75),(0.75,0.75)] {
                let u=Double(x)+dx-Double(w)/2,v=Double(y)+dy-Double(h)/2
                var (a,b,c)=(u*cos(roll*r)+v*sin(roll*r),-u*sin(roll*r)+v*cos(roll*r),f)
                (b,c)=(b*cos(pitch*r)+c*sin(pitch*r),-b*sin(pitch*r)+c*cos(pitch*r))
                (a,c)=(a*cos(yaw*r)+c*sin(yaw*r),-a*sin(yaw*r)+c*cos(yaw*r))
                let px=a/c*3,py=b/c*3
                sum+=c>0 ? shapes.last { px>$0.0 && px<$0.2 && py>$0.1 && py<$0.3 }?.4 ?? 215:215
            }
            return UInt8(sum/4)
        } }
    }
    func testAWallSeenFromTheSideIsNotTurned() {
        for (yaw,pitch) in [(18.0,0.0),(-22,0),(15,6),(-15,-6),(0,8)] {
            let found=Straighten.angle(grey:wall(yaw:yaw,pitch:pitch,roll:0),width:480,height:360) ?? 0
            XCTAssertEqual(found,0,accuracy:1.8,"yaw \(yaw) pitch \(pitch)")
        }
    }
    func testTheLeanOfTheCameraIsFoundOnSuchAWall() {
        for (yaw,pitch) in [(0.0,0.0),(18,0),(-18,4)] { for roll in [-5.0,4,7] {
            let found=Straighten.angle(grey:wall(yaw:yaw,pitch:pitch,roll:roll),width:480,height:360) ?? 0
            XCTAssertEqual(found,-roll,accuracy:1.8,"yaw \(yaw) roll \(roll)")
        } }
    }
    func testPeopleCount() {
        // A sloping line near the top, over people who stand straight: the people win.
        let line=Straighten.Clue(kind:.level,lean:4,place:-0.85,spread:0.7)
        XCTAssertEqual(Straighten.angle([line]+Straighten.clues([0.5,-2,1,2,-1])) ?? 0,0,accuracy:1.2)
        // People who all lean with the picture are put upright, also without any lines.
        XCTAssertEqual(Straighten.angle(Straighten.clues([5,8,6,7,4,6])) ?? 0,-6,accuracy:1)
        // One tilted head does not turn a picture.
        XCTAssertNil(Straighten.angle(Straighten.clues([7])))
    }
    func testPeopleWhoLeanDifferentWaysDoNotTurnThePicture() {
        let horizon=Straighten.Clue(kind:.level,lean:3,place:0.1,spread:0.5)
        for group in [[9.0,-8],[10,-6,1],[12,3,-9,-2],[-10,8,11,-7,0]] {
            XCTAssertNil(Straighten.angle(Straighten.clues(group)),"\(group)")
            // The lines still decide.
            XCTAssertEqual(Straighten.angle([horizon]+Straighten.clues(group)) ?? 0,-3,accuracy:0.7,"\(group)")
        }
    }
    func testCover() {
        XCTAssertEqual(Straighten.cover(CGSize(width:200,height:100),degrees:0),1)
        XCTAssertEqual(Straighten.cover(CGSize(width:100,height:100),degrees:45),2.0.squareRoot(),accuracy:1e-9)
    }
}
