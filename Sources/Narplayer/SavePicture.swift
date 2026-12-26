import AppKit
import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import NarplayerCore

/// Writes a photo or video with its look to a new file. Apple frameworks only.
enum SavePicture {
    struct Failure:LocalizedError { let errorDescription:String? }
    /// The kind of file a save makes: the same as the original where macOS can write it.
    static func type(for item:PlayItem)->UTType {
        if item.kind == .video { return ["mp4","m4v"].contains(item.url.pathExtension.lowercased()) ? .mpeg4Movie:.quickTimeMovie }
        guard let source=CGImageSourceCreateWithURL(item.url as CFURL,nil),let name=CGImageSourceGetType(source) as String?,let type=UTType(name) else { return .jpeg }
        if [UTType.jpeg,.heic,.png,.tiff,.gif].contains(type) { return type }
        let about=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any]
        return about?[kCGImagePropertyHasAlpha] as? Bool == true ? .png:.jpeg
    }

    // MARK: Photos

    static func photo(_ url:URL,look:Look,type:UTType,to target:URL) throws {
        guard let source=CGImageSourceCreateWithURL(url as CFURL,nil) else { throw Failure(errorDescription:"The photo could not be read.") }
        // Only turned: the pixels stay as they are and the file says which side is up. Nothing is lost.
        if look.crop == nil,look.tilt == 0,!look.hasColour,[UTType.jpeg,.heic].contains(type),turn(source,by:look.turns,to:target) { return }
        let count=type == .gif ? CGImageSourceGetCount(source):1
        guard let out=CGImageDestinationCreateWithURL(target as CFURL,type.identifier as CFString,count,nil) else { throw Failure(errorDescription:"This kind of photo cannot be written.") }
        if type == .gif,let all=CGImageSourceCopyProperties(source,nil) as? [CFString:Any],let gif=all[kCGImagePropertyGIFDictionary] {
            CGImageDestinationSetProperties(out,[kCGImagePropertyGIFDictionary:gif] as CFDictionary)
        }
        let context=Colouring.context
        for index in 0..<max(1,count) {
            guard let frame=CGImageSourceCreateImageAtIndex(source,index,nil) else { throw Failure(errorDescription:"The photo could not be read.") }
            var about=CGImageSourceCopyPropertiesAtIndex(source,index,nil) as? [CFString:Any] ?? [:]
            let side=(about[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init) ?? .up
            let picture=look.apply(to:CIImage(cgImage:frame).oriented(side))
            let space=frame.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0:nil } ?? CGColorSpace(name:CGColorSpace.sRGB)!
            let deep=frame.bitsPerComponent>8 && [UTType.png,.tiff,.heic].contains(type)
            guard let made=context.createCGImage(picture,from:picture.extent,format:deep ? .RGBA16:.RGBA8,colorSpace:space) else { throw Failure(errorDescription:"The photo could not be made.") }
            // The date, camera and place stay. The picture is upright now and has its new size.
            about[kCGImagePropertyOrientation]=1
            if var tiff=about[kCGImagePropertyTIFFDictionary] as? [CFString:Any] { tiff[kCGImagePropertyTIFFOrientation]=1;about[kCGImagePropertyTIFFDictionary]=tiff }
            if var exif=about[kCGImagePropertyExifDictionary] as? [CFString:Any] {
                exif[kCGImagePropertyExifPixelXDimension]=made.width;exif[kCGImagePropertyExifPixelYDimension]=made.height;about[kCGImagePropertyExifDictionary]=exif
            }
            about[kCGImagePropertyPixelWidth]=nil;about[kCGImagePropertyPixelHeight]=nil
            about[kCGImageDestinationLossyCompressionQuality]=0.95
            CGImageDestinationAddImage(out,made,about as CFDictionary)
        }
        guard CGImageDestinationFinalize(out) else { throw Failure(errorDescription:"The photo could not be written.") }
    }
    private static func turn(_ source:CGImageSource,by turns:Int,to target:URL)->Bool {
        guard let type=CGImageSourceGetType(source),let out=CGImageDestinationCreateWithURL(target as CFURL,type,1,nil) else { return false }
        let about=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any]
        let clockwise:[Int:Int]=[1:6,6:3,3:8,8:1,2:7,7:4,4:5,5:2]
        var side=about?[kCGImagePropertyOrientation] as? Int ?? 1
        for _ in 0..<turns { side=clockwise[side] ?? 1 }
        return CGImageDestinationCopyImageSource(out,source,[kCGImageDestinationOrientation:side] as CFDictionary,nil)
    }

    // MARK: Videos

    static func video(_ url:URL,look:Look,type:UTType,to target:URL,progress:@escaping @MainActor (Double)->Void) async throws {
        let asset=AVURLAsset(url:url)
        guard let track=try await asset.loadTracks(withMediaType:.video).first else { throw Failure(errorDescription:"The video could not be read.") }
        let (size,transform,formats)=try await track.load(.naturalSize,.preferredTransform,.formatDescriptions)
        let export:AVAssetExportSession?
        if look.crop == nil,look.tilt == 0,!look.hasColour {
            // Only turned: the video is copied as it is, with a new direction. It is quick and nothing is lost.
            let turned=AVMutableComposition(),length=try await asset.load(.duration)
            for part in try await asset.load(.tracks) where part.mediaType == .video || part.mediaType == .audio {
                guard let copy=turned.addMutableTrack(withMediaType:part.mediaType,preferredTrackID:kCMPersistentTrackID_Invalid) else { continue }
                try copy.insertTimeRange(CMTimeRange(start:.zero,duration:length),of:part,at:.zero)
                if part.mediaType == .video {
                    var way=transform.concatenating(CGAffineTransform(rotationAngle:CGFloat(look.turns) * .pi/2))
                    let box=CGRect(origin:.zero,size:size).applying(way)
                    way=way.concatenating(CGAffineTransform(translationX:-box.minX,y:-box.minY))
                    copy.preferredTransform=way
                }
            }
            export=AVAssetExportSession(asset:turned,presetName:AVAssetExportPresetPassthrough)
        } else {
            let hevc=formats.contains { [kCMVideoCodecType_HEVC,kCMVideoCodecType_HEVCWithAlpha,kCMVideoCodecType_DolbyVisionHEVC].contains(CMFormatDescriptionGetMediaSubType($0)) } || max(size.width,size.height)>4096
            let session=AVAssetExportSession(asset:asset,presetName:hevc ? AVAssetExportPresetHEVCHighestQuality:AVAssetExportPresetHighestQuality)
            let upright=CGRect(origin:.zero,size:size).applying(transform).size
            let shown=look.sideways ? CGSize(width:abs(upright.height),height:abs(upright.width)):CGSize(width:abs(upright.width),height:abs(upright.height))
            let part=look.frame(in:CGRect(origin:.zero,size:shown))
            let composition=try await Colouring.composition(asset) { look.apply(to:$0) }
            // Video sizes are even numbers.
            composition.renderSize=CGSize(width:max(2,(part.width/2).rounded(.down)*2),height:max(2,(part.height/2).rounded(.down)*2))
            session?.videoComposition=composition
            export=session
        }
        guard let export else { throw Failure(errorDescription:"This video cannot be written.") }
        export.outputURL=target;export.outputFileType=type == .mpeg4Movie ? .mp4:.mov
        export.metadata=try await asset.load(.metadata)
        let box=Ambient.Box(export)
        let watch=Task { @MainActor in while !Task.isCancelled { progress(Double(box.value.progress));try? await Task.sleep(nanoseconds:200_000_000) } }
        defer { watch.cancel() }
        await withTaskCancellationHandler { await box.value.export() } onCancel:{ box.value.cancelExport() }
        if export.status == .cancelled || Task.isCancelled { throw CancellationError() }
        if export.status != .completed { throw export.error ?? Failure(errorDescription:"The video could not be written.") }
    }
}

extension PlayerModel {
    var canSave:Bool { canZoom && saving == nil && failure == nil && look != Look() }
    /// Asks for a name and a place, then saves. The name is new, so the original stays unless the user picks its name.
    func askToSave(in window:NSWindow) {
        endCrop()
        guard canSave,let item else { return }
        let look=look,type=SavePicture.type(for:item)
        let panel=NSSavePanel();panel.allowedContentTypes=[type];panel.canCreateDirectories=true;panel.isExtensionHidden=false
        panel.directoryURL=item.url.deletingLastPathComponent()
        // The original's own spelling of the ending stays (.JPG, .jpeg, .m4v).
        let ending=UTType(filenameExtension:item.url.pathExtension)?.conforms(to:type) == true ? item.url.pathExtension:type.preferredFilenameExtension ?? ""
        panel.nameFieldStringValue=item.url.deletingPathExtension().lastPathComponent+" edited."+ending
        panel.beginSheetModal(for:window) { [weak self] answer in
            guard answer == .OK,let target=panel.url else { return }
            MainActor.assumeIsolated { self?.save(item,look:look,type:type,to:target) }
        }
    }
    private func save(_ item:PlayItem,look:Look,type:UTType,to target:URL) {
        guard saving == nil else { return }
        saveTask=Task { [weak self] in
            do {
                try await self?.write(item,look:look,type:type,to:target)
                self?.showNote("Saved")
            } catch is CancellationError { self?.showNote("Not saved") }
            catch {
                let alert=NSAlert();alert.alertStyle = .warning
                alert.messageText="“\(target.lastPathComponent)” could not be saved.";alert.informativeText=error.localizedDescription
                alert.runModal()
            }
        }
    }
    func stopSaving() { saveTask?.cancel() }
    /// The file is made in a temporary folder and put in place only when it is complete.
    func write(_ item:PlayItem,look:Look,type:UTType,to target:URL) async throws {
        saving=0
        defer { saving=nil }
        let files=FileManager.default
        let folder=try files.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:target,create:true)
        defer { try? files.removeItem(at:folder) }
        let made=folder.appendingPathComponent(target.lastPathComponent)
        if item.kind == .photo {
            try await Task.detached(priority:.userInitiated) { try SavePicture.photo(item.url,look:look,type:type,to:made) }.value
        } else {
            try await SavePicture.video(item.url,look:look,type:type,to:made) { [weak self] part in if self?.saving != nil { self?.saving=part } }
        }
        try Task.checkCancellation()
        if files.fileExists(atPath:target.path) { _=try files.replaceItemAt(target,withItemAt:made) } else { try files.moveItem(at:made,to:target) }
        saved(target,from:item)
    }
}
