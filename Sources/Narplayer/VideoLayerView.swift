import SwiftUI
import AppKit
import AVFoundation

/// The video picture as a plain player layer. A layer keeps playing under any layout.
struct VideoLayerView:NSViewRepresentable {
    let player:AVPlayer
    var rotation=0
    var flip=false
    var onTime:(Double)->Void = {_ in}
    var onPlayback:(Bool)->Void = {_ in}
    /// The player's zoom and pan (the editors leave it at none).
    var zoom=ZoomTransform()
    /// Turned, mirrored or brighter, as chosen in Adjust.
    var look=Look()
    /// A still of the first frame, shown until the video has a frame of its own (when the window opens).
    var poster:NSImage?=nil
    final class LayerView:NSView {
        let playerLayer=AVPlayerLayer()
        var zoom=ZoomTransform() { didSet { if oldValue != zoom { zoom.apply(to:layer,bounds:bounds) } } }
        var rotation=0 { didSet { if oldValue != rotation { needsLayout=true } } }
        var flip=false { didSet { if oldValue != flip { needsLayout=true } } }
        var look=Look() {
            didSet {
                guard oldValue != look else { return }
                // This view mirrors first and then turns; a look turns first.
                rotation=(look.flip ? -look.turns:look.turns)*90;flip=look.flip
                let filters=look.filters
                if !filters.isEmpty { layerUsesCoreImageFilters=true }
                contentFilters=filters
            }
        }
        private var readyWatch:NSKeyValueObservation?
        /// The still lies under the player layer, which covers it with the same picture once it can.
        func showPoster(_ image:NSImage?) {
            // The still lies flat, so it is not shown for a turned video.
            guard let image,look.turns == 0,!look.flip,!playerLayer.isReadyForDisplay,let still=image.cgImage(forProposedRect:nil,context:nil,hints:nil) else { return }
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
            playerLayer.videoGravity = .resizeAspect;layer?.addSublayer(playerLayer)
        }
        required init?(coder:NSCoder) { fatalError() }
        override func hitTest(_ point:NSPoint)->NSView? { nil }
        override func layout() {
            super.layout()
            CATransaction.begin();CATransaction.setDisableActions(true)
            let turned=(rotation%180+180)%180 != 0
            playerLayer.bounds=turned ? CGRect(x:0,y:0,width:bounds.height,height:bounds.width):bounds
            playerLayer.position=CGPoint(x:bounds.midX,y:bounds.midY)
            // Flip first, then turn clockwise, as the export does.
            var transform=CATransform3DMakeRotation(-CGFloat(rotation) * .pi/180,0,0,1)
            if flip { transform=CATransform3DScale(transform,-1,1,1) }
            playerLayer.transform=transform
            CATransaction.commit()
            if zoom.scale != 1 || zoom.offset != .zero { var still=zoom;still.animated=false;still.apply(to:layer,bounds:bounds) }
        }
    }
    func makeCoordinator()->PlaybackObserver { PlaybackObserver() }
    func makeNSView(context:Context)->LayerView {
        let view=LayerView();view.setAccessibilityElement(false)
        view.playerLayer.player=player;view.rotation=rotation;view.flip=flip;view.look=look;view.showPoster(poster)
        context.coordinator.observe(player,onTime:onTime,onPlayback:onPlayback);return view
    }
    func updateNSView(_ view:LayerView,context:Context) {
        if view.playerLayer.player !== player { view.playerLayer.player=player }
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
