#!/usr/bin/env swift
// Draws the Narplayer icon and writes Resources/NarplayerIcon.icns and Resources/NarplayerIcon.png.
// Run from the repository root: swift scripts/make-icon.swift
import AppKit

func color(_ hex:UInt32,_ alpha:CGFloat=1)->NSColor {
    NSColor(srgbRed:CGFloat(hex>>16&0xff)/255,green:CGFloat(hex>>8&0xff)/255,blue:CGFloat(hex&0xff)/255,alpha:alpha)
}

/// A night tile with one big pomegranate seed shaped as a play sign.
func draw(_ size:CGFloat)->NSBitmapImageRep {
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size),pixelsHigh:Int(size),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
    let s=size/1024
    let context=NSGraphicsContext.current!.cgContext

    // The tile: Apple's icon grid leaves a margin around an 824-point rounded square.
    let tile=NSRect(x:100*s,y:100*s,width:824*s,height:824*s)
    let tilePath=NSBezierPath(roundedRect:tile,xRadius:185*s,yRadius:185*s)
    context.saveGState()
    context.setShadow(offset:CGSize(width:0,height:-10*s),blur:28*s,color:NSColor.black.withAlphaComponent(0.35).cgColor)
    color(0x1a0b12).setFill();tilePath.fill()
    context.restoreGState()
    NSGradient(colors:[color(0x3a1424),color(0x1c0a12),color(0x0e0609)],atLocations:[0,0.55,1],colorSpace:.sRGB)!.draw(in:tilePath,angle:-90)
    // A soft red glow behind the seed.
    context.saveGState();tilePath.addClip()
    NSGradient(colors:[color(0xe3294a,0.38),color(0xe3294a,0)])!.draw(fromCenter:NSPoint(x:530*s,y:500*s),radius:0,toCenter:NSPoint(x:530*s,y:500*s),radius:430*s,options:[])
    // Small seeds scattered in the dark, like stars.
    for (x,y,r,a) in [(250.0,760.0,16.0,0.55),(310.0,250.0,11.0,0.4),(780.0,790.0,12.0,0.45),(800.0,260.0,18.0,0.5),(205.0,450.0,9.0,0.3)] {
        color(0xe3294a,a).setFill();NSBezierPath(ovalIn:NSRect(x:(x-r)*s,y:(y-r)*s,width:2*r*s,height:2*r*s)).fill()
    }
    context.restoreGState()

    // The seed: a play triangle with round corners.
    let a=NSPoint(x:345*s,y:790*s),b=NSPoint(x:345*s,y:234*s),c=NSPoint(x:830*s,y:512*s)
    let seed=roundedTriangle([a,b,c],radius:115*s)
    context.saveGState()
    context.setShadow(offset:CGSize(width:0,height:-14*s),blur:36*s,color:color(0x5a0012,0.8).cgColor)
    color(0xc8173a).setFill();seed.fill()
    context.restoreGState()
    NSGradient(colors:[color(0xff6b80),color(0xe3294a),color(0x9e0b2c)],atLocations:[0,0.5,1],colorSpace:.sRGB)!.draw(in:seed,angle:-70)
    // The seed's shine: a light curve at the top and a bright dot.
    context.saveGState();seed.addClip()
    let shine=NSBezierPath();shine.move(to:NSPoint(x:390*s,y:735*s))
    shine.curve(to:NSPoint(x:660*s,y:620*s),controlPoint1:NSPoint(x:450*s,y:725*s),controlPoint2:NSPoint(x:590*s,y:675*s))
    shine.lineWidth=26*s;shine.lineCapStyle = .round;color(0xffffff,0.35).setStroke();shine.stroke()
    color(0xffffff,0.85).setFill();NSBezierPath(ovalIn:NSRect(x:400*s,y:640*s,width:50*s,height:50*s)).fill()
    context.restoreGState()
    // A thin edge of light around the tile.
    color(0xffffff,0.08).setStroke();tilePath.lineWidth=3*s;tilePath.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

/// A triangle whose corners are arcs of `radius`.
func roundedTriangle(_ p:[NSPoint],radius:CGFloat)->NSBezierPath {
    let path=NSBezierPath()
    for i in 0..<3 {
        let prev=p[(i+2)%3],cur=p[i],next=p[(i+1)%3]
        let mid=NSPoint(x:(prev.x+cur.x)/2,y:(prev.y+cur.y)/2)
        if i == 0 { path.move(to:mid) }
        path.appendArc(from:cur,to:next,radius:radius)
    }
    path.close();return path
}

let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let iconset=FileManager.default.temporaryDirectory.appendingPathComponent("NarplayerIcon.iconset")
try? FileManager.default.removeItem(at:iconset)
try FileManager.default.createDirectory(at:iconset,withIntermediateDirectories:true)
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let name=scale == 1 ? "icon_\(base)x\(base).png":"icon_\(base)x\(base)@2x.png"
        try draw(CGFloat(base*scale)).representation(using:.png,properties:[:])!.write(to:iconset.appendingPathComponent(name))
    }
}
try draw(1024).representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("Resources/NarplayerIcon.png"))
let task=Process();task.executableURL=URL(fileURLWithPath:"/usr/bin/iconutil")
task.arguments=["-c","icns",iconset.path,"-o",root.appendingPathComponent("Resources/NarplayerIcon.icns").path]
try task.run();task.waitUntilExit()
try? FileManager.default.removeItem(at:iconset)
print(task.terminationStatus == 0 ? "Wrote Resources/NarplayerIcon.icns":"iconutil failed")
