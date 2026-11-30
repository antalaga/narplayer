#!/usr/bin/env swift
// Draws the Narplayer icon and writes Resources/NarplayerIcon.icns and Resources/NarplayerIcon.png.
// Run from the repository root: swift scripts/make-icon.swift
import AppKit

func color(_ hex:UInt32,_ alpha:CGFloat=1)->NSColor {
    NSColor(srgbRed:CGFloat(hex>>16&0xff)/255,green:CGFloat(hex>>8&0xff)/255,blue:CGFloat(hex&0xff)/255,alpha:alpha)
}

/// A night tile with a half pomegranate, Nar's fruit. A play sign is cut into its seeds.
func draw(_ size:CGFloat)->NSBitmapImageRep {
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size),pixelsHigh:Int(size),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
    let s=size/1024
    let context=NSGraphicsContext.current!.cgContext
    func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat)->NSBezierPath { NSBezierPath(ovalIn:NSRect(x:(x-r)*s,y:(y-r)*s,width:2*r*s,height:2*r*s)) }

    // The tile: Apple's icon grid leaves a margin around an 824-point rounded square.
    let tile=NSBezierPath(roundedRect:NSRect(x:100*s,y:100*s,width:824*s,height:824*s),xRadius:185*s,yRadius:185*s)
    context.saveGState()
    context.setShadow(offset:CGSize(width:0,height:-10*s),blur:28*s,color:NSColor.black.withAlphaComponent(0.35).cgColor)
    color(0x1a0b12).setFill();tile.fill()
    context.restoreGState()
    NSGradient(colors:[color(0x3a1424),color(0x1c0a12),color(0x0e0609)],atLocations:[0,0.55,1],colorSpace:.sRGB)!.draw(in:tile,angle:-90)
    context.saveGState();tile.addClip()
    NSGradient(colors:[color(0xe3294a,0.30),color(0xe3294a,0)])!.draw(fromCenter:NSPoint(x:512*s,y:470*s),radius:0,toCenter:NSPoint(x:512*s,y:470*s),radius:460*s,options:[])
    context.restoreGState()

    let cx:CGFloat=512,cy:CGFloat=458,radius:CGFloat=292
    // The crown, behind the fruit.
    let crown=NSBezierPath()
    for (tip,height) in [(CGFloat(392),CGFloat(800)),(436,846),(512,872),(588,846),(632,800)] {
        crown.move(to:NSPoint(x:(tip-60)*s,y:676*s))
        crown.curve(to:NSPoint(x:tip*s,y:height*s),controlPoint1:NSPoint(x:(tip-56)*s,y:(height-70)*s),controlPoint2:NSPoint(x:(tip-12)*s,y:(height-22)*s))
        crown.curve(to:NSPoint(x:(tip+60)*s,y:676*s),controlPoint1:NSPoint(x:(tip+12)*s,y:(height-22)*s),controlPoint2:NSPoint(x:(tip+56)*s,y:(height-70)*s))
        crown.close()
    }
    NSGradient(colors:[color(0xf6a57c),color(0xe8566b)])!.draw(in:crown,angle:-90)

    // The fruit: red skin, cream pith, dark inside.
    context.saveGState()
    context.setShadow(offset:CGSize(width:0,height:-16*s),blur:40*s,color:color(0x000000,0.5).cgColor)
    color(0xd8304f).setFill();circle(cx,cy,radius).fill()
    context.restoreGState()
    NSGradient(colors:[color(0xf2687e),color(0xc81d44)])!.draw(in:circle(cx,cy,radius),angle:-60)
    color(0xfbe8cc).setFill();circle(cx,cy,radius-26).fill()
    let inside=circle(cx,cy,radius-48)
    NSGradient(colors:[color(0x8e1030),color(0x650822)])!.draw(in:inside,angle:-90)

    // The play sign, a little right of the middle so it looks centred.
    let a=NSPoint(x:440*s,y:578*s),b=NSPoint(x:440*s,y:338*s),c=NSPoint(x:646*s,y:458*s)
    let play=roundedTriangle([a,b,c],radius:34*s)
    // Seeds fill the inside, except near the play sign.
    context.saveGState();inside.addClip()
    let seed:CGFloat=21,step:CGFloat=47
    // An even margin around the play sign: the sign's outline, widened.
    let outline=CGMutablePath();outline.move(to:a);outline.addLine(to:b);outline.addLine(to:c);outline.closeSubpath()
    let margin=outline.copy(strokingWithWidth:2*(seed+5)*s,lineCap:.round,lineJoin:.round,miterLimit:1)
    for j in -7...7 {
        let y=cy+CGFloat(j)*step*0.87
        let shift=j%2 == 0 ? 0:step/2
        for k in -7...7 {
            let x=cx+CGFloat(k)*step+shift
            let point=CGPoint(x:x*s,y:y*s)
            guard hypot(x-cx,y-cy)<radius-48-seed*0.6,!outline.contains(point),!margin.contains(point) else { continue }
            NSGradient(colors:[color(0xff4d6a),color(0xd5173f),color(0xa80e31)],atLocations:[0,0.6,1],colorSpace:.sRGB)!.draw(in:circle(x,y,seed),relativeCenterPosition:NSPoint(x:-0.35,y:0.35))
            color(0xffffff,0.55).setFill();circle(x-seed*0.35,y+seed*0.35,seed*0.26).fill()
        }
    }
    context.restoreGState()
    context.saveGState()
    context.setShadow(offset:CGSize(width:0,height:-6*s),blur:16*s,color:color(0x2a0010,0.6).cgColor)
    color(0xfbe8cc).setFill();play.fill()
    context.restoreGState()
    NSGradient(colors:[color(0xfff6e8),color(0xf5d6a8)])!.draw(in:play,angle:-90)
    // A thin edge of light around the tile.
    color(0xffffff,0.08).setStroke();tile.lineWidth=3*s;tile.stroke()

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
