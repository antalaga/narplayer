import SwiftUI
import AppKit
import AVFoundation
import CoreImage
import NarplayerCore

/// How a photo or video is shown: turned, cropped, brighter. The file changes only with Save.
struct Look:Equatable {
    /// What Auto found for this picture: Core Image's own corrections, made into one table of colours.
    /// The screen and a save read the same table, so the saved file looks like the picture in the window.
    struct Auto:Equatable,@unchecked Sendable {
        let id=UUID()
        let filter:CIFilter
        init?(for picture:CIImage) {
            let side=32
            var colours=[Float]();colours.reserveCapacity(side*side*side*4)
            for b in 0..<side { for g in 0..<side { for r in 0..<side { colours+=[Float(r)/Float(side-1),Float(g)/Float(side-1),Float(b)/Float(side-1),1] } } }
            let size=CGSize(width:side*side,height:side),row=side*side*16,space=CGColorSpace(name:CGColorSpace.sRGB)!
            var table=CIImage(bitmapData:colours.withUnsafeBufferPointer { Data(buffer:$0) },bytesPerRow:row,size:size,format:.RGBAf,colorSpace:space)
            for filter in picture.autoAdjustmentFilters(options:[.redEye:false]) { filter.setValue(table,forKey:kCIInputImageKey);table=filter.outputImage ?? table }
            CIContext().render(table,toBitmap:&colours,rowBytes:row,bounds:CGRect(origin:.zero,size:size),format:.RGBAf,colorSpace:space)
            for i in colours.indices { colours[i]=i%4 == 3 ? 1:min(1,max(0,colours[i])) }
            guard let cube=CIFilter(name:"CIColorCube",parameters:["inputCubeDimension":side,"inputCubeData":colours.withUnsafeBufferPointer { Data(buffer:$0) }]) else { return nil }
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
    /// -1 to 1; 0 is the picture as it is.
    var brightness=0.0
    var auto:Auto?

    var sideways:Bool { turns%2 != 0 }
    /// Only the shape: the turns and the crop.
    var shape:Look { Look(turns:turns,tilt:tilt,crop:crop) }
    mutating func rotate(clockwise:Bool) {
        turns=(turns+(clockwise ? 1:3))%4
        crop=crop.map { Crop.turned($0,clockwise:clockwise) }
    }

    var hasColour:Bool { brightness != 0 || auto != nil }
    /// None when nothing changed, so the picture (and HDR) stays untouched.
    var filters:[CIFilter] {
        // Copies: a filter can be in use on screen and in a save at the same time.
        var list=[auto?.filter.copy() as? CIFilter].compactMap { $0 }
        // A gamma curve lifts the dark parts and keeps white and black where they are.
        if brightness != 0,let gamma=CIFilter(name:"CIGammaAdjust",parameters:["inputPower":pow(2,-brightness*1.2)]) { list.append(gamma) }
        return list
    }
    /// Degrees that make a picture straight, or nil.
    static func lean(_ picture:CIImage)->Double? {
        let scale=min(1,640/max(picture.extent.width,picture.extent.height))
        let small=picture.applyingFilter("CILanczosScaleTransform",parameters:[kCIInputScaleKey:scale])
        guard let image=CIContext().createCGImage(small,from:small.extent.integral) else { return nil }
        let w=image.width,h=image.height
        var grey=[UInt8](repeating:0,count:w*h)
        let drawn=grey.withUnsafeMutableBytes { raw -> Bool in
            guard let context=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image,in:CGRect(x:0,y:0,width:w,height:h));return true
        }
        return drawn ? Straighten.angle(grey:grey,width:w,height:h):nil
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
    /// Only the brightness and Auto.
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
    /// Auto on or off. It looks at the photo, or at the frame of the video on screen.
    func toggleAuto() {
        guard canColour else { return }
        if look.auto != nil { look.auto=nil;return }
        study { Look.Auto(for:$0) } then:{ model,found in if let found { model.look.auto=found } }
    }
    /// Straighten on or off: a leaning horizon, wall or printed photo is made level.
    func toggleStraight() {
        guard canZoom else { return }
        if look.tilt != 0 { look.tilt=0;return }
        study { Look.lean($0) } then:{ model,found in if let found { model.look.tilt=found } else { model.showNote("Already straight") } }
    }
    /// Looks at a small copy of the picture on screen, in the background.
    private func study<Found:Sendable>(_ look:@escaping @Sendable (CIImage)->Found?,then done:@escaping @MainActor (PlayerModel,Found?)->Void) {
        guard let url=item?.url else { return }
        let photo=image?.cgImage(forProposedRect:nil,context:nil,hints:nil)
        let asset=player?.currentItem?.asset,time=player?.currentTime() ?? .zero
        Task {
            let found=await Task.detached(priority:.userInitiated) { () -> Found? in
                var picture=photo
                if picture == nil,let asset {
                    let reader=AVAssetImageGenerator(asset:asset);reader.appliesPreferredTrackTransform=true;reader.maximumSize=CGSize(width:1024,height:1024)
                    picture=try? await reader.image(at:time).image
                }
                guard let picture else { return nil }
                let whole=CIImage(cgImage:picture),scale=min(1,1024/max(whole.extent.width,whole.extent.height))
                return look(whole.transformed(by:CGAffineTransform(scaleX:scale,y:scale)))
            }.value
            if item?.url == url { done(self,found) }
        }
    }
}

/// Basic changes to the picture on screen, in a small panel that comes down from the top of the window.
struct AdjustPanel:View {
    @ObservedObject var model:PlayerModel
    let save:()->Void
    var body:some View {
        HStack(spacing:4) {
            HStack(spacing:4) {
                button("rotate.right","Rotate (R)") { model.rotate(clockwise:true) }
                button("level","Straighten",on:model.look.tilt != 0) { model.toggleStraight() }
                Image(systemName:"sun.max").font(.system(size:14,weight:.semibold)).foregroundStyle(.primary.opacity(0.92)).padding(.leading,6).accessibilityHidden(true)
                // Near the middle the slider settles on 0, so it is easy to go back to the picture as it is.
                Slider(value:Binding(get:{ model.look.brightness },set:{ model.look.brightness=abs($0)<0.06 ? 0:$0 }),in:-1...1)
                    .controlSize(.small).padding(.trailing,6).help("Brightness").accessibilityLabel("Brightness").disabled(!model.canColour)
                button("wand.and.stars","Auto adjust",on:model.look.auto != nil) { model.toggleAuto() }.disabled(!model.canColour)
                button("crop",model.cropping ? "Crop now (Return)":"Crop",on:model.cropping || model.look.crop != nil) { model.toggleCrop() }
            }.disabled(!model.canZoom)
            Button { if model.saving == nil { save() } else { model.stopSaving() } } label:{
                Text(verbatim:model.saving.map { "\(Int($0*100)) %" } ?? "Save").font(.system(size:12,weight:.medium).monospacedDigit()).frame(width:42)
            }
                .controlSize(.regular).padding(.horizontal,6)
                .disabled(model.saving == nil && !model.canSave).help(model.saving == nil ? "Save the changed picture (⌘S)":"Click to stop saving")
                .modifier(TrailingButton(symbol:"xmark",help:"Close Adjust") { model.adjustShown=false })
        }.padding(.horizontal,10).padding(.vertical,7).foregroundStyle(.primary)
    }
    private func button(_ symbol:String,_ help:String,on:Bool=false,action:@escaping ()->Void)->some View {
        Button(action:action) { Image(systemName:symbol).font(.system(size:15,weight:.semibold)).frame(width:36,height:32) }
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
