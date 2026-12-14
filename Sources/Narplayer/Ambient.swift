import SwiftUI
import AppKit
import AVFoundation
import CoreImage

/// Full screen: the room around the picture shows a soft, blurred copy of it, so its colours go on
/// to the edges of the screen. A photo gives one glow. A video's glow follows it, about once a second.
/// With Reduce Transparency on, the room keeps the plain system colour.
struct AmbientBackground:View {
    @ObservedObject var model:PlayerModel
    @State private var glow:CGImage?
    @State private var version=0
    var body:some View {
        // In an overlay, so the filled glow never makes the stage larger.
        Color.clear.overlay {
            ZStack {
                if let glow {
                    Image(decorative:glow,scale:1).resizable().interpolation(.high).aspectRatio(contentMode:.fill)
                        .id(version).transition(.opacity)
                }
                // A little dimmer, so the picture stays in front.
                Color.black.opacity(0.22)
            }
        }
        .clipped()
        .animation(.easeInOut(duration:0.8),value:version)
        .allowsHitTesting(false)
        .task(id:source) { await follow() }
    }

    /// What the glow comes from: the photo on screen or the video player.
    private var source:ObjectIdentifier? {
        switch model.item?.kind {
        case .photo?: model.image.map(ObjectIdentifier.init)
        case .video?: model.player.map(ObjectIdentifier.init)
        default: nil
        }
    }
    private func show(_ picture:CGImage?) { guard let picture else { return };glow=picture;version+=1 }

    private func follow() async {
        if model.item?.kind == .photo,let image=model.image?.cgImage(forProposedRect:nil,context:nil,hints:nil) {
            let source=Ambient.Box(CIImage(cgImage:image))
            show(await Task.detached(priority:.utility) { Ambient.glow(source.value) }.value)
            return
        }
        guard model.item?.kind == .video,let player=model.player,let item=player.currentItem else { return }
        // A first glow at once, from the frame on screen.
        let asset=item.asset,time=player.currentTime()
        let first=await Task.detached(priority:.utility) { () -> CGImage? in
            let generator=AVAssetImageGenerator(asset:asset);generator.appliesPreferredTrackTransform=true
            generator.maximumSize=CGSize(width:256,height:256)
            generator.requestedTimeToleranceBefore = .positiveInfinity;generator.requestedTimeToleranceAfter = .positiveInfinity
            guard let frame=try? await generator.image(at:time).image else { return nil }
            return Ambient.glow(CIImage(cgImage:frame))
        }.value
        guard !Task.isCancelled else { return }
        show(first)
        // Then the frames as they play.
        let output=AVPlayerItemVideoOutput(pixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
        item.add(output)
        defer { item.remove(output) }
        let turn=await Ambient.orientation(of:asset)
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds:1_000_000_000)
            guard !Task.isCancelled,player.rate != 0 else { continue }
            let now=output.itemTime(forHostTime:CACurrentMediaTime())
            guard output.hasNewPixelBuffer(forItemTime:now),let buffer=output.copyPixelBuffer(forItemTime:now,itemTimeForDisplay:nil) else { continue }
            let frame=Ambient.Box(CIImage(cvPixelBuffer:buffer).oriented(turn))
            show(await Task.detached(priority:.utility) { Ambient.glow(frame.value) }.value)
        }
    }
}

enum Ambient {
    /// Lets a Core Image value go to a background task.
    struct Box<Value>:@unchecked Sendable { let value:Value;init(_ value:Value) { self.value=value } }
    private static let context=CIContext()

    /// The picture made very small (48 points on the long side) and soft. On screen it is stretched to fill.
    nonisolated static func glow(_ image:CIImage)->CGImage? {
        let extent=image.extent
        guard extent.width>0,extent.height>0 else { return nil }
        let scale=48/max(extent.width,extent.height)
        let small=image.transformed(by:CGAffineTransform(translationX:-extent.minX,y:-extent.minY))
            .applyingFilter("CILanczosScaleTransform",parameters:[kCIInputScaleKey:scale,kCIInputAspectRatioKey:1])
        let room=CGRect(x:0,y:0,width:(extent.width*scale).rounded(.up),height:(extent.height*scale).rounded(.up))
        let soft=small.clampedToExtent().applyingGaussianBlur(sigma:2.5)
            .applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:1.15])
            .cropped(to:room)
        return context.createCGImage(soft,from:room)
    }

    /// The turn of a video's picture (a phone video filmed upright is stored on its side).
    static func orientation(of asset:AVAsset) async -> CGImagePropertyOrientation {
        guard let track=try? await asset.loadTracks(withMediaType:.video).first,
              let transform=try? await track.load(.preferredTransform) else { return .up }
        switch (transform.a,transform.b,transform.c,transform.d) {
        case (0,1,-1,0): return .right
        case (0,-1,1,0): return .left
        case (-1,0,0,-1): return .down
        default: return .up
        }
    }
}
