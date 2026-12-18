import AppKit
import AVFoundation
import ImageIO
import NarplayerCore

/// What a new window shows the moment it opens, as in Quick Look: the photo (or the first frame of
/// the video) grows from the pointer into the window's place, and the window has the picture's shape.
/// The work starts as soon as the file arrives, so it runs while the list is built and the window is made.
@MainActor final class Opening {
    let url:URL
    let kind:PlayItem.Kind
    /// Share track loading between window sizing, the poster and playback.
    let asset:AVURLAsset?
    /// The window's frame, shaped like the picture. Known after `placed()`.
    private(set) var frame:NSRect?
    /// The photo, decoded in the background for the window's size. The model takes this work over.
    private(set) var picture:Task<PictureBox,Never>?
    private(set) var maxPixel=0
    /// The first frame of a video. It shows in the window until the video has a frame of its own.
    private(set) var poster:NSImage?
    private var shaping:Task<Void,Never>?
    /// The video's first frame, made at once beside the shape (it takes the longest).
    private var stillWork:Task<CGImage?,Never>?
    private var zoom:ZoomIn?
    private weak var window:PlayerWindow?
    /// No picture can be made (a damaged file): the window shows at once, without the zoom.
    private var noPicture=false
    private var shown=false
    private var ended=false

    /// Nil for songs and other files without a picture.
    init?(_ url:URL,place:@escaping @MainActor (CGSize?)->NSRect) {
        guard let kind=PlayItem.Kind.detect(url),kind != .audio else { return nil }
        self.url=url;self.kind=kind
        let asset=kind == .video ? AVURLAsset(url:url):nil
        self.asset=asset
        if let asset {
            let screen=NSScreen.main
            let longest=min(2560,max(screen?.frame.width ?? 1920,screen?.frame.height ?? 1080)*(screen?.backingScaleFactor ?? 2))
            stillWork=Task.detached(priority:.userInitiated) { await Self.firstFrame(asset,longest:longest) }
        }
        let shaping=Task { [weak self] in
            guard let self else { return }
            let size=await Self.shape(url,kind:kind,asset:asset)
            self.frame=place(size)
            if kind == .photo,let frame=self.frame,!self.ended {
                let pixel=PlayerModel.pictureBasePixel(stage:CGRect(origin:.zero,size:frame.size))
                self.maxPixel=pixel
                self.picture=Task.detached(priority:.userInitiated) { PictureBox(image:PlayerModel.picture(url,maxPixel:pixel)) }
            }
        }
        self.shaping=shaping
        Task { [weak self] in
            await shaping.value
            await self?.prepare()
        }
    }
    private var photoHeadStart:Task<Void,Never>?
    func placed() async -> NSRect? {
        await shaping?.value
        // Building the first SwiftUI view occupies the main thread. Let a quick photo start
        // animating before that work. Slow images get a window after at most 40 ms extra.
        if kind == .photo,zoom == nil,!noPicture,!ended {
            let delay=Task<Void,Never> { try? await Task.sleep(nanoseconds:40_000_000) }
            photoHeadStart=delay
            await delay.value
            photoHeadStart=nil
        }
        return frame
    }

    private func prepare() async {
        guard let frame,!ended else { return }
        let url=self.url
        switch kind {
        case .photo:
            guard let task=picture else { give();return }
            // The small picture saved inside the file is ready at once; the zoom starts with it,
            // and the sharp picture takes its place while the zoom runs.
            let thumbnail=await Task.detached(priority:.userInitiated) { Self.embeddedThumbnail(url,shape:frame.size) }.value
            if let thumbnail { begin(thumbnail) }
            let full=await task.value
            if let image=full.image?.cgImage(forProposedRect:nil,context:nil,hints:nil) {
                if let zoom { zoom.update(image) } else { begin(image) }
            } else if zoom == nil { give() }
        case .video:
            if let image=await stillWork?.value {
                poster=NSImage(cgImage:image,size:.zero)
                window?.model.showPoster(poster,for:url)
                begin(image)
            } else { give() }
        case .audio:
            give()
        }
    }

    /// The window is made (still clear). It shows when the zoom ends, or at once if there is no picture.
    func attach(_ window:PlayerWindow) {
        self.window=window;window.opening=self
        if let poster { window.model.showPoster(poster,for:url) }
        if noPicture { reveal();return }
        window.alphaValue=0
        // Never keep the window hidden for long, even when the picture is slow.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds:1_200_000_000)
            self?.reveal()
        }
        if zoom?.finished == true { revealWhenReady() }
    }
    /// The file did not open in a window (nothing to play there): take the zoom away.
    func cancel() { photoHeadStart?.cancel();ended=true;zoom?.end();zoom=nil }

    private func begin(_ image:CGImage) {
        guard zoom == nil,!shown,!ended,!noPicture,let frame else { return }
        OpenTiming.mark("zoom")
        NSApp.activate(ignoringOtherApps:true)
        let zoom=ZoomIn(image:image,to:frame)
        self.zoom=zoom
        zoom.onFinish={ [weak self] in
            guard let self else { return }
            if self.window != nil { self.revealWhenReady();return }
            // A very large or slow folder: the list is not ready yet. The picture does not wait on
            // the screen for long; the window then shows as soon as it is made.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds:2_000_000_000)
                guard let self,self.window == nil,!self.shown else { return }
                self.zoom?.end();self.zoom=nil;self.noPicture=true
            }
        }
        zoom.run()
        photoHeadStart?.cancel()
    }
    private func give() {
        photoHeadStart?.cancel()
        noPicture=true
        if window != nil { reveal() }
    }
    /// After the zoom, the window comes in its place once it draws the picture itself.
    private func revealWhenReady() {
        guard let window,!shown else { return }
        Task { [weak self] in
            for _ in 0..<60 {
                if window.model.image != nil || window.model.failure != nil || self?.kind == .video { break }
                try? await Task.sleep(nanoseconds:10_000_000)
            }
            // One more frame, so the window has drawn the picture before it shows.
            try? await Task.sleep(nanoseconds:16_000_000)
            self?.reveal()
        }
    }
    private func reveal() {
        guard !shown else { return }
        shown=true
        if let window { window.displayIfNeeded();window.alphaValue=1;window.opening=nil }
        OpenTiming.mark("shown")
        let zoom=self.zoom;self.zoom=nil
        DispatchQueue.main.asyncAfter(deadline:.now()+0.04) { zoom?.end() }
    }

    // MARK: Reading the file

    /// The picture's size in pixels, turned as it shows. Only the header is read, so this is quick.
    private nonisolated static func shape(_ url:URL,kind:PlayItem.Kind,asset:AVURLAsset?) async -> CGSize? {
        switch kind {
        case .photo:
            return await Task.detached(priority:.userInitiated) { () -> CGSize? in
                guard let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
                      let properties=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
                      let width=properties[kCGImagePropertyPixelWidth] as? Double,let height=properties[kCGImagePropertyPixelHeight] as? Double,width>0,height>0 else { return nil }
                // Orientations 5 to 8 turn the picture on its side.
                let orientation=properties[kCGImagePropertyOrientation] as? Int ?? 1
                return orientation >= 5 ? CGSize(width:height,height:width):CGSize(width:width,height:height)
            }.value
        case .video:
            guard let asset,let track=try? await asset.loadTracks(withMediaType:.video).first,
                  let loaded=try? await track.load(.naturalSize,.preferredTransform) else { return nil }
            let shown=loaded.0.applying(loaded.1)
            let result=CGSize(width:abs(shown.width),height:abs(shown.height))
            return result.width>0 && result.height>0 ? result:nil
        case .audio:
            return nil
        }
    }
    /// The small picture that cameras save inside the file. Nil when there is none, or when its shape
    /// is not the photo's (some cameras add black bars).
    private nonisolated static func embeddedThumbnail(_ url:URL,shape:CGSize)->CGImage? {
        guard ["jpg","jpeg","heic","heif","tif","tiff","dng"].contains(url.pathExtension.lowercased()),
              let source=CGImageSourceCreateWithURL(url as CFURL,nil) else { return nil }
        // Without "from image" options, only a saved thumbnail comes back: nothing is decoded.
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:1024]
        guard let image=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),image.width>0,image.height>0,shape.width>0,shape.height>0 else { return nil }
        let ratio=(Double(image.width)/Double(image.height))/(shape.width/shape.height)
        return abs(ratio-1)<0.03 ? image:nil
    }
    /// The first frame of a video, turned as it plays.
    private nonisolated static func firstFrame(_ asset:AVURLAsset,longest:CGFloat) async -> CGImage? {
        let generator=AVAssetImageGenerator(asset:asset)
        generator.appliesPreferredTrackTransform=true
        generator.maximumSize=CGSize(width:longest,height:longest)
        // The nearest key frame is enough, and much quicker to make.
        generator.requestedTimeToleranceBefore = .positiveInfinity;generator.requestedTimeToleranceAfter = .positiveInfinity
        return try? await generator.image(at:.zero).image
    }

    /// The window's size for a picture: the picture's shape, as large as fits in 1280 × 900 points
    /// and on the screen, plus the strip of `top` points above it. Songs and unknown files get the standard 1100 × 760.
    static func size(for pixels:CGSize?,in visible:NSRect,minimum:NSSize,top:CGFloat=0)->NSSize {
        let room=NSSize(width:min(visible.width,1280),height:min(visible.height,900)-top)
        guard let pixels,pixels.width>0,pixels.height>0 else {
            return NSSize(width:min(1100,visible.width),height:min(760,visible.height))
        }
        let scale=min(room.width/pixels.width,room.height/pixels.height)
        let size=NSSize(width:(pixels.width*scale).rounded(),height:(pixels.height*scale).rounded()+top)
        return NSSize(width:min(visible.width,max(minimum.width,size.width)),height:min(visible.height,max(minimum.height,size.height)))
    }
}

/// The opening zoom: the picture in a clear window above the others grows from the pointer to the
/// window's place. The real window shows when it ends. With Reduce Motion it only fades in.
@MainActor final class ZoomIn {
    private let panel:NSWindow
    private let holder=CALayer()
    private let picture=CALayer()
    private let start:CGRect
    private let target:CGRect
    /// The part of the height that the picture has; the strip above it has the rest.
    private let below:CGFloat
    private(set) var finished=false
    var onFinish:()->Void={}
    private static func room(in size:CGSize,below:CGFloat)->CGRect { CGRect(x:0,y:0,width:size.width,height:size.height*below) }
    nonisolated static let duration=0.20

    init(image:CGImage,to frame:NSRect) {
        let screen=NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main
        let pointer=NSEvent.mouseLocation
        var from=frame
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            // About the size of a Finder icon, where the pointer is (that is where the file was opened).
            let scale=72/max(frame.width,frame.height)
            let size=NSSize(width:frame.width*scale,height:frame.height*scale)
            let centre=screen?.frame.contains(pointer) == true ? pointer:NSPoint(x:frame.midX,y:frame.midY)
            from=NSRect(x:centre.x-size.width/2,y:centre.y-size.height/2,width:size.width,height:size.height)
        }
        // Room around the picture for its shadow.
        let area=frame.union(from).insetBy(dx:-48,dy:-48)
        panel=NSWindow(contentRect:area,styleMask:.borderless,backing:.buffered,defer:false)
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false;panel.ignoresMouseEvents=true
        panel.level = .floating;panel.isReleasedWhenClosed=false;panel.animationBehavior = .none
        panel.collectionBehavior=[.transient,.ignoresCycle,.fullScreenAuxiliary,.canJoinAllSpaces]
        let view=NSView(frame:NSRect(origin:.zero,size:area.size));view.wantsLayer=true
        panel.contentView=view
        start=from.offsetBy(dx:-area.minX,dy:-area.minY)
        target=frame.offsetBy(dx:-area.minX,dy:-area.minY)
        let radius:CGFloat=ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 ? 16:10
        let backing=screen?.backingScaleFactor ?? 2
        CATransaction.begin();CATransaction.setDisableActions(true)
        holder.frame=start;holder.backgroundColor=PlayerWindow.stageColour().cgColor;holder.cornerRadius=radius
        holder.shadowColor=NSColor.black.cgColor;holder.shadowOpacity=0.4;holder.shadowRadius=18;holder.shadowOffset=CGSize(width:0,height:-8)
        holder.opacity=0
        // The picture sits under the strip, as in the window.
        below=frame.height>0 ? max(0,1-PlayerWindow.stripHeight/frame.height):1
        picture.frame=Self.room(in:start.size,below:below);picture.contents=image;picture.contentsGravity = .resizeAspect
        picture.cornerRadius=radius;picture.masksToBounds=true;picture.contentsScale=backing
        // Only the lower corners are round: the upper ones meet the strip.
        if below<1 { picture.maskedCorners=[.layerMinXMinYCorner,.layerMaxXMinYCorner] }
        holder.addSublayer(picture);view.layer?.addSublayer(holder)
        CATransaction.commit()
    }

    func run() {
        panel.orderFrontRegardless()
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self,!self.finished else { return }
                self.finished=true;self.onFinish()
            }
        }
        let timing=CAMediaTimingFunction(controlPoints:0.2,0.85,0.25,1)
        func animate(_ layer:CALayer,_ key:String,from:Any,to:Any,duration:Double=Self.duration) {
            let animation=CABasicAnimation(keyPath:key);animation.fromValue=from;animation.toValue=to
            animation.duration=duration;animation.timingFunction=timing
            layer.add(animation,forKey:key)
        }
        let inner=CGRect(origin:.zero,size:target.size)
        animate(holder,"bounds",from:NSValue(rect:CGRect(origin:.zero,size:start.size)),to:NSValue(rect:inner))
        animate(holder,"position",from:NSValue(point:CGPoint(x:start.midX,y:start.midY)),to:NSValue(point:CGPoint(x:target.midX,y:target.midY)))
        let from=Self.room(in:start.size,below:below),to=Self.room(in:target.size,below:below)
        animate(picture,"bounds",from:NSValue(rect:CGRect(origin:.zero,size:from.size)),to:NSValue(rect:CGRect(origin:.zero,size:to.size)))
        animate(picture,"position",from:NSValue(point:CGPoint(x:from.midX,y:from.midY)),to:NSValue(point:CGPoint(x:to.midX,y:to.midY)))
        animate(holder,"opacity",from:0,to:1,duration:Self.duration*0.45)
        CATransaction.setDisableActions(true)
        holder.frame=target;picture.frame=to;holder.opacity=1
        CATransaction.commit()
    }
    /// The sharp picture takes the place of the small one, with a short cross-fade.
    func update(_ image:CGImage) {
        CATransaction.begin();CATransaction.setAnimationDuration(0.12)
        picture.contents=image
        CATransaction.commit()
    }
    func end() {
        panel.orderOut(nil);panel.close()
    }
}
