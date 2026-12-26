import SwiftUI
import AppKit
import AVFoundation
import CoreImage
import Vision
import NarplayerCore

/// How a photo or video is shown: turned, cropped, corrected. The file changes only with Save.
struct Look:Equatable {
    /// What Auto found for this picture (see AutoTone), made into one table of colours for Core Image.
    struct Auto:Equatable,@unchecked Sendable {
        let id=UUID()
        let filter:CIFilter
        /// `pictures` are small copies: the photo, or a few moments of the video, so one correction fits all of it.
        init?(for pictures:[CGImage]) {
            let space=CGColorSpace(name:CGColorSpace.sRGB)!
            var samples:[SIMD3<Float>]=[]
            for picture in pictures {
                let scale=min(1,256/CGFloat(max(picture.width,picture.height)))
                let w=max(1,Int(CGFloat(picture.width)*scale)),h=max(1,Int(CGFloat(picture.height)*scale))
                var bytes=[UInt8](repeating:0,count:w*h*4)
                bytes.withUnsafeMutableBytes { raw in
                    guard let context=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                    context.interpolationQuality = .medium;context.draw(picture,in:CGRect(x:0,y:0,width:w,height:h))
                }
                // See-through parts have no colour of their own.
                for i in stride(from:0,to:bytes.count,by:4) where bytes[i+3]>250 { samples.append(SIMD3(Float(bytes[i]),Float(bytes[i+1]),Float(bytes[i+2]))/255) }
            }
            guard !samples.isEmpty else { return nil }
            let tone=AutoTone(samples:samples),side=48
            var table=[Float]();table.reserveCapacity(side*side*side*4)
            for b in 0..<side { for g in 0..<side { for r in 0..<side {
                let c=tone.apply(SIMD3(Double(r),Double(g),Double(b))/Double(side-1))
                table+=[Float(c.x),Float(c.y),Float(c.z),1]
            } } }
            guard let cube=CIFilter(name:"CIColorCube",parameters:["inputCubeDimension":side,"inputCubeData":table.withUnsafeBufferPointer { Data(buffer:$0) }]) else { return nil }
            filter=cube
        }
        static func ==(a:Auto,b:Auto)->Bool { a.id == b.id }
    }
    /// Quarter turns clockwise, 0 to 3.
    var turns=0
    /// A small turn on top, in degrees clockwise (see Straighten). The picture grows a little to fill its frame.
    var tilt=0.0
    /// The part of the turned picture that stays (see Crop). Nil is the whole picture.
    var crop:CGRect?
    var auto:Auto?

    var sideways:Bool { turns%2 != 0 }
    /// Only the shape: the turns and the crop.
    var shape:Look { Look(turns:turns,tilt:tilt,crop:crop) }
    mutating func rotate(clockwise:Bool) {
        turns=(turns+(clockwise ? 1:3))%4
        crop=crop.map { Crop.turned($0,clockwise:clockwise) }
    }

    var hasColour:Bool { auto != nil }
    /// None when nothing changed, so the picture (and HDR) stays untouched.
    var filters:[CIFilter] {
        // Copies: a filter can be in use on screen and in a save at the same time.
        [auto?.filter.copy() as? CIFilter].compactMap { $0 }
    }
    /// Degrees that make a picture straight, or nil.
    static func lean(_ whole:CGImage)->Double? {
        let picture=CIImage(cgImage:whole)
        let scale=min(1,640/max(picture.extent.width,picture.extent.height))
        let small=picture.applyingFilter("CILanczosScaleTransform",parameters:[kCIInputScaleKey:scale])
        guard let image=Colouring.context.createCGImage(small,from:small.extent.integral) else { return nil }
        let w=image.width,h=image.height
        var grey=[UInt8](repeating:0,count:w*h)
        let drawn=grey.withUnsafeMutableBytes { raw -> Bool in
            guard let context=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image,in:CGRect(x:0,y:0,width:w,height:h));return true
        }
        return drawn ? Straighten.angle(grey:grey,width:w,height:h,people:people(whole)):nil
    }
    /// How far each person in a picture leans, in degrees clockwise: the line between the eyes, and the body from hips to neck.
    static func people(_ picture:CGImage)->[Double] {
        let faces=VNDetectFaceLandmarksRequest(),bodies=VNDetectHumanBodyPoseRequest()
        try? VNImageRequestHandler(cgImage:picture).perform([faces,bodies])
        let size=CGSize(width:picture.width,height:picture.height)
        func middle(_ part:VNFaceLandmarkRegion2D?)->CGPoint? {
            guard let points=part?.pointsInImage(imageSize:size),!points.isEmpty else { return nil }
            return CGPoint(x:points.map(\.x).reduce(0,+)/CGFloat(points.count),y:points.map(\.y).reduce(0,+)/CGFloat(points.count))
        }
        var leans=(faces.results ?? []).compactMap { face -> Double? in
            // Very small faces are too rough to measure.
            guard face.confidence>0.5,let a=middle(face.landmarks?.leftEye),let b=middle(face.landmarks?.rightEye),hypot(b.x-a.x,b.y-a.y)>12 else { return nil }
            let (left,right)=a.x<b.x ? (a,b):(b,a)
            return Double(atan2(left.y-right.y,right.x-left.x))*180/Double.pi
        }
        for body in bodies.results ?? [] {
            guard let neck=try? body.recognizedPoint(.neck),let hips=try? body.recognizedPoint(.root),neck.confidence>0.4,hips.confidence>0.4 else { continue }
            leans.append(atan2((neck.x-hips.x)*size.width,(neck.y-hips.y)*size.height)*180 / .pi)
        }
        return leans
    }
    /// The picture with this look, with its corner at 0,0.
    func apply(to image:CIImage)->CIImage {
        var result=colour(image)
        switch turns { case 1:result=result.oriented(.right);case 2:result=result.oriented(.down);case 3:result=result.oriented(.left);default:break }
        if tilt != 0 {
            let box=result.extent,grow=Straighten.cover(box.size,degrees:tilt)
            result=result.transformed(by:CGAffineTransform(translationX:-box.midX,y:-box.midY).concatenating(CGAffineTransform(rotationAngle:-tilt * .pi/180))
                .concatenating(CGAffineTransform(scaleX:grow,y:grow)).concatenating(CGAffineTransform(translationX:box.midX,y:box.midY))).cropped(to:box)
        }
        if crop != nil { result=result.cropped(to:frame(in:result.extent)) }
        return result.transformed(by:CGAffineTransform(translationX:-result.extent.minX,y:-result.extent.minY))
    }
    /// Only the colours of Auto.
    func colour(_ image:CIImage)->CIImage {
        var result=image
        for filter in filters { filter.setValue(result,forKey:kCIInputImageKey);result=filter.outputImage ?? result }
        return result.cropped(to:image.extent)
    }
    /// The crop in whole pixels of a turned picture.
    func frame(in extent:CGRect)->CGRect {
        guard let crop else { return extent }
        let x=(crop.minX*extent.width).rounded(),y=((1-crop.maxY)*extent.height).rounded()
        return CGRect(x:extent.minX+x,y:extent.minY+y,width:max(1,(crop.width*extent.width).rounded()),height:max(1,(crop.height*extent.height).rounded())).intersection(extent)
    }
}

extension PlayerModel {
    /// The look on screen. While the crop is being set, the whole picture shows.
    /// A GIF moves, so its colours stay as they are.
    var canColour:Bool { canZoom && item?.url.pathExtension.lowercased() != "gif" }
    var shownLook:Look { var shown=look;if cropping { shown.crop=nil };return shown }
    /// The size of the picture as it is turned now, or nil while it loads.
    var pictureSize:CGSize? {
        let size=item?.kind == .photo ? image?.size:player?.currentItem?.presentationSize
        guard let size,size.width>0,size.height>0 else { return nil }
        return look.sideways ? CGSize(width:size.height,height:size.width):size
    }
    /// Auto on or off: light, contrast and colour in one click. It looks at the photo, or at moments all through the video.
    func toggleAuto() {
        guard canColour else { return }
        if look.auto != nil { look.auto=nil;return }
        study(moments:8) { Look.Auto(for:$0) } then:{ model,found in if let found { model.look.auto=found } }
    }
    /// Straighten on or off: the picture stands level, judged by its lines and its people.
    func toggleStraight() {
        guard canZoom else { return }
        if look.tilt != 0 { look.tilt=0;return }
        let turned=Look(turns:look.turns)
        study { (pictures:[CGImage])->Double? in
            // As it is turned now, so the people stand on their feet.
            guard let picture=pictures.first else { return nil }
            let upright=turned.apply(to:CIImage(cgImage:picture))
            return (turned.turns == 0 ? picture:Colouring.context.createCGImage(upright,from:upright.extent)).flatMap(Look.lean)
        } then:{ model,found in if let found { model.look.tilt=found } else { model.showNote("Already straight") } }
    }
    /// Looks at the photo, or at frames of the video, in the background: the frame on screen, or some moments from start to end.
    private func study<Found:Sendable>(moments:Int=1,_ look:@escaping @Sendable ([CGImage])->Found?,then done:@escaping @MainActor (PlayerModel,Found?)->Void) {
        guard let url=item?.url else { return }
        let photo=image?.cgImage(forProposedRect:nil,context:nil,hints:nil)
        let asset=player?.currentItem?.asset,now=player?.currentTime() ?? .zero,length=duration
        Task {
            let found=await Task.detached(priority:.userInitiated) { () -> Found? in
                if let photo { return look([photo]) }
                guard let asset else { return nil }
                let reader=AVAssetImageGenerator(asset:asset);reader.appliesPreferredTrackTransform=true;reader.maximumSize=CGSize(width:moments>1 ? 256:1024,height:moments>1 ? 256:1024)
                var pictures:[CGImage]=[]
                for i in 0..<moments {
                    let time=moments>1 && length>0 ? CMTime(seconds:length*(Double(i)+0.5)/Double(moments),preferredTimescale:600):now
                    if let picture=try? await reader.image(at:time).image { pictures.append(picture) }
                }
                return pictures.isEmpty ? nil:look(pictures)
            }.value
            if item?.url == url { done(self,found) }
        }
    }
}

/// Basic changes to the picture on screen, in a small panel that comes down from the top of the window.
struct AdjustPanel:View {
    @ObservedObject var model:PlayerModel
    @AppStorage(PanelSize.key) private var size=PanelSize.medium
    private var u:CGFloat { size.scale }
    var body:some View {
        HStack(spacing:4) {
            HStack(spacing:4) {
                button("rotate.right","Rotate (R)") { model.rotate(clockwise:true) }
                button("level","Straighten",on:model.look.tilt != 0) { model.toggleStraight() }
                button("wand.and.stars","Auto adjust: light, contrast and colour",on:model.look.auto != nil) { model.toggleAuto() }.disabled(!model.canColour)
                button("crop",model.cropping ? "Crop now (Return)":"Crop",on:model.cropping || model.look.crop != nil) { model.toggleCrop() }
            }.disabled(!model.canZoom)
            Button { if model.saving == nil { model.save() } else { model.stopSaving() } } label:{
                Text(verbatim:model.saving.map { "\(Int($0*100)) %" } ?? "Save").font(.system(size:12*u,weight:.medium).monospacedDigit()).frame(width:42*u)
            }
                .controlSize(size == .large ? .large:.regular).padding(.horizontal,6)
                .disabled(model.saving == nil && !model.canSave).help(model.saving == nil ? "Save (⌘S)":"Click to stop saving")
            HeaderButton(symbol:"xmark",help:"Close Adjust") { model.adjustShown=false }
        }.padding(.horizontal,10*u).padding(.vertical,7*u).foregroundStyle(.primary)
    }
    private func button(_ symbol:String,_ help:String,on:Bool=false,action:@escaping ()->Void)->some View {
        Button(action:action) { Image(systemName:symbol).font(.system(size:15*u,weight:.semibold)).frame(width:36*u,height:32*u) }
            .buttonStyle(PlayerButtonStyle(on:on)).help(help).accessibilityLabel(help).accessibilityAddTraits(on ? .isSelected:[])
    }
}

/// The crop frame over the picture: pull a side or a corner in, or move the whole frame.
struct CropEditor:View {
    @ObservedObject var model:PlayerModel
    /// The room around the picture while the crop is set, so no side lies under a panel or the window's edge.
    static let room=EdgeInsets(top:72,leading:44,bottom:116,trailing:44)
    @State private var start:CGRect?
    private static let grips:[Crop.Sides]=[[],.left,.right,.top,.bottom,[.left,.top],[.right,.top],[.left,.bottom],[.right,.bottom]]
    var body:some View {
        GeometryReader { proxy in
            if let size=model.pictureSize {
                let picture=Crop.fit(size,in:CGRect(origin:.zero,size:proxy.size)),crop=model.look.crop ?? Crop.whole
                let box=CGRect(x:picture.minX+crop.minX*picture.width,y:picture.minY+crop.minY*picture.height,width:crop.width*picture.width,height:crop.height*picture.height)
                ZStack(alignment:.topLeading) {
                    Path { $0.addRect(picture);$0.addRect(box) }.fill(.black.opacity(0.55),style:FillStyle(eoFill:true))
                    Path(box).stroke(.white.opacity(0.9),lineWidth:1)
                    marks(box).stroke(.white,style:StrokeStyle(lineWidth:4,lineCap:.round,lineJoin:.round)).shadow(color:.black.opacity(0.4),radius:2)
                    ForEach(Self.grips,id:\.self) { grip($0,box:box,picture:picture) }
                }
            }
        }
    }
    /// Short thick lines at the corners and in the middle of each side.
    private func marks(_ box:CGRect)->Path {
        let long=min(20,min(box.width,box.height)/4)
        return Path { path in
            for (x,sx) in [(box.minX,1.0),(box.maxX,-1.0)] { for (y,sy) in [(box.minY,1.0),(box.maxY,-1.0)] {
                path.move(to:CGPoint(x:x+sx*long,y:y));path.addLine(to:CGPoint(x:x,y:y));path.addLine(to:CGPoint(x:x,y:y+sy*long))
            } }
            for x in [box.minX,box.maxX] { path.move(to:CGPoint(x:x,y:box.midY-long/2));path.addLine(to:CGPoint(x:x,y:box.midY+long/2)) }
            for y in [box.minY,box.maxY] { path.move(to:CGPoint(x:box.midX-long/2,y:y));path.addLine(to:CGPoint(x:box.midX+long/2,y:y)) }
        }
    }
    private func grip(_ sides:Crop.Sides,box:CGRect,picture:CGRect)->some View {
        let reach:CGFloat=28
        let across=sides.contains(.left) || sides.contains(.right),down=sides.contains(.top) || sides.contains(.bottom)
        let x=sides.contains(.left) ? box.minX:sides.contains(.right) ? box.maxX:box.midX
        let y=sides.contains(.top) ? box.minY:sides.contains(.bottom) ? box.maxY:box.midY
        return Color.clear.contentShape(Rectangle())
            .frame(width:across ? reach:max(1,box.width-(sides.isEmpty ? 0:reach)),height:down ? reach:max(1,box.height-(sides.isEmpty ? 0:reach)))
            .onHover { inside in
                if inside { (sides.isEmpty ? NSCursor.openHand:across && down ? .crosshair:across ? .resizeLeftRight:.resizeUpDown).push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance:1,coordinateSpace:.global).onChanged { drag in
                let from=start ?? model.look.crop ?? Crop.whole
                start=from
                let next=Crop.dragged(from,sides,by:CGSize(width:drag.translation.width/picture.width,height:drag.translation.height/picture.height),
                                      least:CGSize(width:min(1,48/picture.width),height:min(1,48/picture.height)))
                model.look.crop=next == Crop.whole ? nil:next
            }.onEnded { _ in start=nil })
            .position(x:x,y:y)
    }
}
