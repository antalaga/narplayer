import XCTest
import CoreGraphics
@testable import NarplayerCore

final class CropTests:XCTestCase {
    private let least=CGSize(width:0.1,height:0.1)
    private func same(_ a:CGRect,_ b:CGRect,line:UInt=#line) {
        for (x,y) in [(a.minX,b.minX),(a.minY,b.minY),(a.width,b.width),(a.height,b.height)] { XCTAssertEqual(x,y,accuracy:1e-9,line:line) }
    }
    func testASideMovesAlone() {
        same(Crop.dragged(Crop.whole,.left,by:CGSize(width:0.25,height:0.4),least:least),CGRect(x:0.25,y:0,width:0.75,height:1))
        same(Crop.dragged(Crop.whole,[.right,.bottom],by:CGSize(width:-0.5,height:-0.25),least:least),CGRect(x:0,y:0,width:0.5,height:0.75))
    }
    func testItStaysInThePictureAndKeepsASmallestSize() {
        same(Crop.dragged(Crop.whole,.top,by:CGSize(width:0,height:-3),least:least),Crop.whole)
        same(Crop.dragged(Crop.whole,.left,by:CGSize(width:5,height:0),least:least),CGRect(x:0.9,y:0,width:0.1,height:1))
        same(Crop.dragged(CGRect(x:0.2,y:0.2,width:0.5,height:0.5),[],by:CGSize(width:9,height:-9),least:least),CGRect(x:0.5,y:0,width:0.5,height:0.5))
    }
    func testTurns() {
        let crop=CGRect(x:0.1,y:0.2,width:0.3,height:0.5)
        same(Crop.turned(crop,clockwise:true),CGRect(x:0.3,y:0.1,width:0.5,height:0.3))
        same(Crop.turned(Crop.turned(crop,clockwise:true),clockwise:false),crop)
        same((0..<4).reduce(crop) { c,_ in Crop.turned(c,clockwise:true) },crop)
    }
    func testPlace() {
        // The top right quarter of a 200 × 100 picture fills a 400 × 400 window's width.
        let place=Crop.place(CGSize(width:200,height:100),crop:CGRect(x:0.5,y:0,width:0.5,height:0.5),in:CGRect(x:0,y:0,width:400,height:400))
        same(place.clip,CGRect(x:0,y:100,width:400,height:200))
        same(place.picture,CGRect(x:-400,y:-200,width:800,height:400))
    }
}
