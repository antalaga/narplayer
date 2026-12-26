import AppKit
import AVFoundation
import CoreImage

/// Draws Auto into the picture itself. The screen and a save use the same drawing (`context`), so the
/// saved file looks like the picture in the window. Layer filters are not used: they change colours in another way.
enum Colouring {
    static let context=CIContext(options:[.workingColorSpace:CGColorSpace(name:CGColorSpace.extendedSRGB)!,.workingFormat:CIFormat.RGBAh.rawValue])
    static func photo(_ image:CGImage,look:Look)->CGImage? {
        let space=image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0:nil } ?? CGColorSpace(name:CGColorSpace.sRGB)!
        let picture=look.colour(CIImage(cgImage:image))
        return context.createCGImage(picture,from:picture.extent,format:.RGBA8,colorSpace:space)
    }
    /// A video drawn frame by frame, in the usual video colours (Rec. 709), also when the original is HDR.
    /// On screen it needs the screen's own curve: macOS shows a drawn video with the Rec. 709 curve too dark.
    static func composition(_ asset:AVAsset,onScreen:Bool=false,_ draw:@escaping @Sendable (CIImage)->CIImage) async throws -> AVMutableVideoComposition {
        let made=try await AVMutableVideoComposition.videoComposition(with:asset) { $0.finish(with:draw($0.sourceImage),context:context) }
        made.colorPrimaries=AVVideoColorPrimaries_ITU_R_709_2
        made.colorTransferFunction=onScreen ? kCVImageBufferTransferFunction_sRGB as String:AVVideoTransferFunction_ITU_R_709_2
        made.colorYCbCrMatrix=AVVideoYCbCrMatrix_ITU_R_709_2
        return made
    }
}

/// Gives a playing video its Auto colours. The frames read the newest look, so Auto goes on and off while it plays.
/// A video that was never changed has no composition at all, so it plays (and shows HDR) as it is.
@MainActor final class VideoColouring {
    private final class Newest:@unchecked Sendable {
        private let lock=NSLock()
        private var look=Look()
        var value:Look { get { lock.lock();defer { lock.unlock() };return look } set { lock.lock();look=newValue;lock.unlock() } }
    }
    private let newest=Newest()
    private weak var item:AVPlayerItem?
    private var composition:AVMutableVideoComposition?
    private var making:Task<Void,Never>?
    func show(_ look:Look,on player:AVPlayer?) {
        let item=player?.currentItem
        if item !== self.item { making?.cancel();making=nil;composition=nil;self.item=item }
        newest.value=look
        guard let player,let item else { return }
        if let composition {
            // It stays on until the video changes: a playing video starts again when it is taken off.
            // A paused video draws its frame again only for a new copy.
            if player.rate == 0 { item.videoComposition=composition.copy() as? AVVideoComposition }
            return
        }
        guard look.hasColour else { return }
        guard making == nil else { return }
        let newest=newest,asset=item.asset
        making=Task { [weak self,weak item,weak player] in
            let made=try? await Colouring.composition(asset,onScreen:true) { newest.value.colour($0) }
            // Not before the video can play.
            while !Task.isCancelled,item?.status == .unknown { try? await Task.sleep(nanoseconds:20_000_000) }
            guard !Task.isCancelled,let self,let item,let player,self.item === item else { return }
            self.making=nil
            guard let made,newest.value.hasColour else { return }
            // The video would start again from its beginning, so it waits, goes back to this moment and plays on.
            let time=player.currentTime(),rate=player.rate
            if rate != 0 { player.pause() }
            self.composition=made;item.videoComposition=made
            await player.seek(to:time,toleranceBefore:.zero,toleranceAfter:.zero)
            if rate != 0,player.currentItem === item { player.rate=rate }
        }
    }
}
