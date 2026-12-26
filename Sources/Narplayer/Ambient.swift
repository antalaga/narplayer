import SwiftUI
import AppKit
import AVFoundation
import CoreImage

/// Full screen: light around the picture, as a TV with ambient light gives the wall behind it.
/// Each side goes on with the true colours along that edge of the picture for a short way, then they fade
/// into a light, see-through tint of the same colours. A photo shows with its glow at once, with no fade.
/// A video's glow follows it, about once a second, and changes only when the picture does. With Reduce Transparency on, the room keeps the plain system colour.
struct AmbientBackground:View {
    @ObservedObject var model:PlayerModel
    /// A video's glow. A photo's glow is ready with the photo (see `Ambient.photoGlow`), so it shows at once.
    @State private var videoGlow:CGImage?
    /// A video's new glow, fading in over the old one. The old one stays fully there under it,
    /// so the room never shows through while they change.
    @State private var nextGlow:CGImage?
    @State private var fade=0.0
    @State private var stage=CGSize.zero
    var body:some View {
        // In an overlay, so the glow never makes the stage larger.
        Color.clear.overlay {
            ZStack {
                Ambient.room
                if model.item?.kind == .photo {
                    if let picture=model.image,let glow=Ambient.photoGlow(picture,stage:stage,look:place) {
                        Image(decorative:glow,scale:1).resizable().interpolation(.high)
                    }
                } else if let videoGlow {
                    Image(decorative:videoGlow,scale:1).resizable().interpolation(.high)
                    if let nextGlow { Image(decorative:nextGlow,scale:1).resizable().interpolation(.high).opacity(fade) }
                }
            }
        }
        .background(GeometryReader { proxy in Color.clear.onAppear { stage=proxy.size }.onChange(of:proxy.size) { stage=$0 } })
        .clipped()
        .allowsHitTesting(false)
        .task(id:Key(source:source,stage:stage,look:place)) { await follow() }
    }
    /// A new glow for a new video, and for a new stage size: the glow is drawn for the picture's place on it.
    private struct Key:Equatable { let source:ObjectIdentifier?;let stage:CGSize;let look:Look }
    /// How the picture lies on the stage. The glow follows a turn, but not the brightness.
    private var place:Look { Look(turns:model.look.turns,flip:model.look.flip) }

    private var source:ObjectIdentifier? { model.item?.kind == .video ? model.player.map(ObjectIdentifier.init):nil }
    private func show(_ picture:CGImage?,first:Bool=false) {
        guard let picture else { return }
        if PlayerProbe.active { PlayerProbe.videoGlows+=1 }
        var quiet=Transaction();quiet.disablesAnimations=true
        if first { withTransaction(quiet) { videoGlow=picture;nextGlow=nil;fade=0 };return }
        // The glow on top is the one on screen: it goes under, and the new one starts see-through on top.
        withTransaction(quiet) { if let nextGlow { videoGlow=nextGlow };nextGlow=picture;fade=0 }
        DispatchQueue.main.async { withAnimation(.easeInOut(duration:0.8)) { fade=1 } }
    }

    private func follow() async {
        let stage=stage,look=place
        guard stage.width>0,stage.height>0 else { return }
        guard model.item?.kind == .video,let player=model.player,let item=player.currentItem else { return }
        // The glow reads its own small stills from the file. It never attaches anything to the playing item:
        // a frame reader on the item changes how an HDR video shows on screen (it looks washed out).
        let reader=Ambient.Box(Ambient.stillReader(for:item.asset))
        // The glow for the frame at a time, or nil when it is nearly the same as the glow on screen.
        func glow(at time:CMTime,unlike shown:CGImage?) async -> CGImage? {
            let shown=Ambient.Box(shown)
            return await Task.detached(priority:.utility) { () -> CGImage? in
                guard let frame=try? await reader.value.image(at:time).image,
                      let glow=Ambient.glow(look.apply(to:CIImage(cgImage:frame)),stage:stage) else { return nil }
                if let old=shown.value,Ambient.nearlySame(old,glow) { return nil }
                return glow
            }.value
        }
        // A first glow at once, from the frame on screen.
        var shown=await glow(at:player.currentTime(),unlike:nil)
        show(shown,first:true)
        // Then about once a second while it plays, only when the picture changes.
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds:1_000_000_000)
            guard !Task.isCancelled,player.rate != 0 else { continue }
            guard let picture=await glow(at:player.currentTime(),unlike:shown),!Task.isCancelled else { continue }
            shown=picture;show(picture)
        }
    }
}

enum Ambient {
    /// True when two glows of the same size differ by less than the eye can tell on a wall of light:
    /// about 2 % on average, and no part by more than about 6 %.
    nonisolated static func nearlySame(_ a:CGImage,_ b:CGImage)->Bool {
        guard a.width == b.width,a.height == b.height,let x=pixels(a),let y=pixels(b) else { return false }
        // Compared in blocks of 8 × 8 pixels, so a small part that changes still counts.
        let w=a.width,h=a.height,block=8
        var total=0.0,count=0.0,most=0.0
        for by in stride(from:0,to:h,by:block) { for bx in stride(from:0,to:w,by:block) {
            var sum=0.0,n=0.0
            for py in by..<min(h,by+block) { for px in bx..<min(w,bx+block) {
                let i=(py*w+px)*4
                for c in 0..<3 { sum+=abs(Double(x[i+c])-Double(y[i+c])) };n+=3
            } }
            let mean=sum/n/255;total+=mean;count+=1;most=max(most,mean)
        } }
        return total/count<0.02 && most<0.06
    }
    /// The pixels of an image as 8-bit RGBA.
    nonisolated private static func pixels(_ image:CGImage)->[UInt8]? {
        var data=[UInt8](repeating:0,count:image.width*image.height*4)
        let made=data.withUnsafeMutableBytes { raw -> Bool in
            guard let context=CGContext(data:raw.baseAddress,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:image.width*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height));return true
        }
        return made ? data:nil
    }
    /// Small stills of a video for its glow, from the nearest key frame, so it costs little.
    static func stillReader(for asset:AVAsset)->AVAssetImageGenerator {
        let generator=AVAssetImageGenerator(asset:asset);generator.appliesPreferredTrackTransform=true
        generator.maximumSize=CGSize(width:256,height:256)
        generator.requestedTimeToleranceBefore = .positiveInfinity;generator.requestedTimeToleranceAfter = .positiveInfinity
        return generator
    }
    /// Lets a Core Image value go to a background task.
    struct Box<Value>:@unchecked Sendable { let value:Value;init(_ value:Value) { self.value=value } }
    private static let context=CIContext(options:[.workingColorSpace:CGColorSpace(name:CGColorSpace.sRGB)!])

    /// Photo glows already drawn, by picture and stage size. Narplayer draws them in the background
    /// when it decodes a photo, so a new photo shows with its glow at once.
    private final class PhotoGlow { let stage:CGSize;let look:Look;let image:CGImage;init(stage:CGSize,look:Look,image:CGImage) { self.stage=stage;self.look=look;self.image=image } }
    private static let lock=NSLock()
    nonisolated(unsafe) private static let photos=NSMapTable<NSImage,PhotoGlow>.weakToStrongObjects()
    private static func size(_ stage:CGSize)->CGSize { CGSize(width:stage.width.rounded(),height:stage.height.rounded()) }

    /// The glow of a photo on a stage of this size: from the cache, or drawn now.
    nonisolated static func photoGlow(_ picture:NSImage,stage:CGSize,look:Look=Look())->CGImage? {
        let stage=size(stage)
        guard stage.width>0,stage.height>0 else { return nil }
        lock.lock();let known=photos.object(forKey:picture);lock.unlock()
        if let known,known.stage == stage,known.look == look { return known.image }
        guard let image=picture.cgImage(forProposedRect:nil,context:nil,hints:nil),let glow=glow(look.apply(to:CIImage(cgImage:image)),stage:stage) else { return nil }
        lock.lock();photos.setObject(PhotoGlow(stage:stage,look:look,image:glow),forKey:picture);lock.unlock()
        return glow
    }
    /// A larger copy of the same photo (loaded after a zoom) keeps the glow of the copy before it.
    nonisolated static func shareGlow(from old:NSImage?,to new:NSImage) {
        guard let old else { return }
        lock.lock();if let known=photos.object(forKey:old) { photos.setObject(known,forKey:new) };lock.unlock()
    }

    /// The light tone far from the picture: a soft, warm white.
    static let light=SIMD3<Float>(0.97,0.96,0.94)
    static var room:Color { Color(.sRGB,red:Double(light.x),green:Double(light.y),blue:Double(light.z)) }

    /// The whole stage, drawn small (192 pixels on the long side) and stretched to fill it on screen.
    /// Next to the picture each side goes on with the true colours of its edge: a black edge stays black.
    /// Further out the colours fade into a light, see-through tint, like light on a wall.
    nonisolated static func glow(_ image:CIImage,stage:CGSize)->CGImage? {
        let extent=image.extent
        guard extent.width>0,extent.height>0,stage.width>0,stage.height>0 else { return nil }
        let long:CGFloat=192,unit=long/max(stage.width,stage.height)
        let W=Int((stage.width*unit).rounded(.up)),H=Int((stage.height*unit).rounded(.up))
        let fit=min(CGFloat(W)/extent.width,CGFloat(H)/extent.height)
        let w=max(1,Int((extent.width*fit).rounded())),h=max(1,Int((extent.height*fit).rounded()))
        let x0=(W-w)/2,y0=(H-h)/2
        // The picture at its size on the small stage.
        let small=image.clampedToExtent().transformed(by:CGAffineTransform(translationX:-extent.minX,y:-extent.minY))
            .applyingFilter("CILanczosScaleTransform",parameters:[kCIInputScaleKey:CGFloat(h)/extent.height,kCIInputAspectRatioKey:(CGFloat(w)/extent.width)/(CGFloat(h)/extent.height)])
        var pixels=[Float](repeating:0,count:w*h*4)
        context.render(small,toBitmap:&pixels,rowBytes:w*16,bounds:CGRect(x:0,y:0,width:w,height:h),format:.RGBAf,colorSpace:CGColorSpace(name:CGColorSpace.sRGB))
        func at(_ x:Int,_ y:Int)->SIMD3<Float> { let i=(y*w+x)*4;return SIMD3(pixels[i],pixels[i+1],pixels[i+2]) }
        // The light of each side: the colours of a thin strip along that edge, softened along it.
        let depth=max(1,min(w,h)/14)
        func strip(_ count:Int,_ sample:(Int,Int)->SIMD3<Float>)->[SIMD3<Float>] {
            let raw=(0..<count).map { i in (0..<depth).reduce(SIMD3<Float>(repeating:0)) { $0+sample(i,$1) }/Float(depth) }
            let r=max(1,count/12)
            return (0..<count).map { i in
                let lo=max(0,i-r),hi=min(count-1,i+r)
                return (lo...hi).reduce(SIMD3<Float>(repeating:0)) { $0+raw[$1] }/Float(hi-lo+1)
            }
        }
        let left=strip(h) { y,d in at(d,y) },right=strip(h) { y,d in at(w-1-d,y) }
        let low=strip(w) { x,d in at(x,d) },high=strip(w) { x,d in at(x,h-1-d) }
        // The colour of each point around the picture.
        let reach=Float(long)*0.045
        var out=[Float](repeating:1,count:W*H*4)
        for Y in 0..<H { for X in 0..<W {
            let dx=X<x0 ? Float(x0-X):X>=x0+w ? Float(X-(x0+w-1)):0
            let dy=Y<y0 ? Float(y0-Y):Y>=y0+h ? Float(Y-(y0+h-1)):0
            let px=min(w-1,max(0,X-x0)),py=min(h-1,max(0,Y-y0))
            var colour=SIMD3<Float>(repeating:0)
            if dx>0 || dy>0 {
                var sum=SIMD3<Float>(repeating:0),weight:Float=0
                if dx>0 { let c=X<x0 ? left[py]:right[py];sum+=c*dx;weight+=dx }
                if dy>0 { let c=Y<y0 ? low[px]:high[px];sum+=c*dy;weight+=dy }
                colour=sum/weight
            } else {
                // Under the picture: the light of the nearest edge, so the softening never spreads the picture itself.
                let sides=[(px,left[py]),(w-1-px,right[py]),(py,low[px]),(h-1-py,high[px])]
                colour=sides.min { $0.0<$1.0 }!.1
            }
            let d=(dx*dx+dy*dy).squareRoot()
            // Strong at the edge, then a long soft fall into the room.
            // At the picture: its true edge colour, so a black edge goes on black.
            // Further out: a light, see-through tint of that colour.
            let fade=1-exp(-d/reach)
            let c=colour+(pale(colour)-colour)*fade
            let i=(Y*W+X)*4
            out[i]=min(1,c.x);out[i+1]=min(1,c.y);out[i+2]=min(1,c.z);out[i+3]=1
        } }
        let data=out.withUnsafeBufferPointer { Data(buffer:$0) }
        let lit=CIImage(bitmapData:data,bytesPerRow:W*16,size:CGSize(width:W,height:H),format:.RGBAf,colorSpace:CGColorSpace(name:CGColorSpace.sRGB))
        let room=CGRect(x:0,y:0,width:W,height:H)
        let soft=lit.clampedToExtent().applyingGaussianBlur(sigma:Double(long)*0.018).cropped(to:room)
        return context.createCGImage(soft,from:room,format:.RGBA8,colorSpace:CGColorSpace(name:CGColorSpace.sRGB))
    }

    /// Far from the picture: a pale, see-through tint of the edge colour on the soft white.
    /// The tint keeps the colour's hue, brighter and a little more saturated, so even a dark edge ends light.
    nonisolated static func pale(_ c:SIMD3<Float>)->SIMD3<Float> {
        let top=max(c.x,c.y,c.z),bottom=min(c.x,c.y,c.z)
        guard top>0.02 else { return light }
        let saturation=min(1,(top-bottom)/top*1.3)
        // The hue at full brightness, with the saturation above.
        let hue=(c-SIMD3(repeating:bottom))/max(0.0001,top-bottom)
        let tint=SIMD3<Float>(repeating:1)-(SIMD3<Float>(repeating:1)-hue)*saturation
        return light*(1-0.3)+tint*light*0.3
    }
}
