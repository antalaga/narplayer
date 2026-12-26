import SwiftUI
import AppKit
import AVFoundation
import NarplayerCore

/// The video picture as a plain player layer. A layer keeps playing under any layout.
struct VideoLayerView:NSViewRepresentable {
    let player:AVPlayer
    var rotation=0
    var flip=false
    var onTime:(Double)->Void = {_ in}
    var onPlayback:(Bool)->Void = {_ in}
    /// The player's zoom and pan (the editors leave it at none).
    var zoom=ZoomTransform()
    /// Turned, cropped or corrected, as chosen in Adjust.
    var look=Look()
    /// A still of the first frame, shown until the video has a frame of its own (when the window opens).
    var poster:NSImage?=nil
    final class LayerView:NSView {
        let playerLayer=AVPlayerLayer()
        /// Cuts the picture to the crop.
        private let clip=CALayer()
        private var sizeWatch:NSKeyValueObservation?
        /// A crop needs the shape of the video, which is known only after it starts to load.
        func watchSize(_ player:AVPlayer) {
            sizeWatch=player.observe(\.currentItem?.presentationSize) { [weak self] _,_ in DispatchQueue.main.async { if let look=self?.look,look.crop != nil || look.tilt != 0 { self?.needsLayout=true } } }
        }
        var zoom=ZoomTransform() { didSet { if oldValue != zoom { zoom.apply(to:layer,bounds:bounds) } } }
        var rotation=0 { didSet { if oldValue != rotation { needsLayout=true } } }
        var flip=false { didSet { if oldValue != flip { needsLayout=true } } }
        var look=Look() {
            didSet {
                guard oldValue != look else { return }
                rotation=look.turns*90
                if oldValue.shape != look.shape { needsLayout=true }
            }
        }
        private var readyWatch:NSKeyValueObservation?
        /// The still lies under the player layer, which covers it with the same picture once it can.
        func showPoster(_ image:NSImage?) {
            // The still lies flat, so it is not shown for a turned or cropped video.
            guard let image,look.shape == Look(),!playerLayer.isReadyForDisplay,let still=image.cgImage(forProposedRect:nil,context:nil,hints:nil) else { return }
            layer?.contentsGravity = .resizeAspect;layer?.contents=still
            readyWatch=playerLayer.observe(\.isReadyForDisplay,options:[.new]) { [weak self] layer,_ in
                guard layer.isReadyForDisplay else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    // A moment later, so the first video frame is on screen before the still goes.
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.1) { self.layer?.contents=nil;self.readyWatch=nil }
                }
            }
        }
        override init(frame:NSRect) {
            super.init(frame:frame)
            wantsLayer=true;layer=CALayer();layer?.masksToBounds=true
            playerLayer.videoGravity = .resizeAspect;clip.masksToBounds=true;clip.addSublayer(playerLayer);layer?.addSublayer(clip)
        }
        required init?(coder:NSCoder) { fatalError() }
        override func hitTest(_ point:NSPoint)->NSView? { nil }
        override func layout() {
            super.layout()
            CATransaction.begin();CATransaction.setDisableActions(true)
            let turned=(rotation%180+180)%180 != 0
            var room=bounds,window=bounds
            if look.crop != nil || look.tilt != 0,let size=playerLayer.player?.currentItem?.presentationSize,size.width>0,size.height>0 {
                (window,room)=Crop.place(turned ? CGSize(width:size.height,height:size.width):size,crop:look.crop ?? Crop.whole,in:bounds)
                let grow=Straighten.cover(room.size,degrees:look.tilt);room=room.insetBy(dx:room.width*(1-grow)/2,dy:room.height*(1-grow)/2)
            }
            clip.frame=window
            playerLayer.bounds=CGRect(x:0,y:0,width:turned ? room.height:room.width,height:turned ? room.width:room.height)
            playerLayer.position=CGPoint(x:room.midX,y:room.midY)
            // Flip first, then turn clockwise, as the export does.
            var transform=CATransform3DMakeRotation(-(CGFloat(rotation)+look.tilt) * .pi/180,0,0,1)
            if flip { transform=CATransform3DScale(transform,-1,1,1) }
            playerLayer.transform=transform
            CATransaction.commit()
            if zoom.scale != 1 || zoom.offset != .zero { var still=zoom;still.animated=false;still.apply(to:layer,bounds:bounds) }
        }
    }
    func makeCoordinator()->PlaybackObserver { PlaybackObserver() }
    func makeNSView(context:Context)->LayerView {
        let view=LayerView();view.setAccessibilityElement(false)
        view.playerLayer.player=player;view.watchSize(player);view.rotation=rotation;view.flip=flip;view.look=look;view.showPoster(poster)
        context.coordinator.observe(player,onTime:onTime,onPlayback:onPlayback);return view
    }
    func updateNSView(_ view:LayerView,context:Context) {
        if view.playerLayer.player !== player { view.playerLayer.player=player;view.watchSize(player) }
        if look == Look(),view.look == look { view.rotation=rotation;view.flip=flip }
        view.look=look;view.zoom=zoom
        if view.layer?.contents == nil { view.showPoster(poster) }
        context.coordinator.observe(player,onTime:onTime,onPlayback:onPlayback)
    }
    static func dismantleNSView(_ view:LayerView,coordinator:PlaybackObserver) { coordinator.stopObserving();view.playerLayer.player=nil }
}

/// Reports the play time (30 times a second) and whether the player is playing.
final class PlaybackObserver {
    var player:AVPlayer?
    var token:Any?
    var rateObserver:NSKeyValueObservation?
    var onPlayback:(Bool)->Void = {_ in}
    var onTime:(Double)->Void = {_ in}
    func observe(_ player:AVPlayer,onTime:@escaping(Double)->Void,onPlayback:@escaping(Bool)->Void) {
        self.onPlayback=onPlayback
        if self.player !== player {
            stopObserving();self.player=player
            token=player.addPeriodicTimeObserver(forInterval:CMTime(seconds:1/30,preferredTimescale:600),queue:.main) { [weak self,weak player] time in guard let player,self?.player === player else { return };self?.onTime(time.seconds) }
            rateObserver=player.observe(\.rate,options:[.initial,.new]) { [weak self] player,_ in
                DispatchQueue.main.async { [weak self] in guard self?.player === player else { return };self?.onPlayback(player.rate != 0) }
            }
        }
        self.onTime=onTime;self.onPlayback=onPlayback
    }
    func stopObserving() {
        if let token { player?.removeTimeObserver(token) }
        rateObserver=nil;token=nil;player=nil;onTime={_ in};onPlayback={_ in}
    }
    deinit { stopObserving() }
}
