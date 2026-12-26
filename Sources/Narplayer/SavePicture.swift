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

    /// True when the saved file can take the original's place.
    static func keepsKind(_ item:PlayItem,_ type:UTType)->Bool {
        if item.kind == .video { return ["mp4","m4v","mov","qt"].contains(item.url.pathExtension.lowercased()) }
        return CGImageSourceCreateWithURL(item.url as CFURL,nil).flatMap(CGImageSourceGetType).map { $0 as String } == type.identifier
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
    /// Saves the changed picture to its own file, at once. The original goes to the Trash and ⌘Z brings it back.
    func save() {
        endCrop()
        guard canSave,let item else { return }
        let look=look
        saveTask=Task { [weak self] in
            do { try await self?.saveInPlace(item,look:look) }
            catch is CancellationError { self?.showNote("Not saved") }
            catch { Self.sayNotSaved(item.url,error) }
        }
    }
    private static func sayNotSaved(_ url:URL,_ error:Error) {
        let alert=NSAlert();alert.alertStyle = .warning
        alert.messageText="“\(url.lastPathComponent)” could not be saved.";alert.informativeText=error.localizedDescription
        alert.runModal()
    }
    func saveInPlace(_ item:PlayItem,look:Look) async throws {
        let type=SavePicture.type(for:item),url=item.url,files=FileManager.default
        guard SavePicture.keepsKind(item,type) else {
            // macOS cannot write this kind of file (RAW, WebP), so the picture gets a file of its own beside it.
            let base=url.deletingPathExtension(),ending=type == .jpeg ? "jpg":type.preferredFilenameExtension ?? "jpg"
            var target=base.appendingPathExtension(ending),number=2
            while files.fileExists(atPath:target.path) { target=URL(fileURLWithPath:base.path+" \(number)").appendingPathExtension(ending);number+=1 }
            try await write(item,look:look,type:type,to:target)
            if self.item?.url == url { self.look=Look() }
            if self.item?.url == url,let index=navigator.items.firstIndex(where:{ $0.url.standardizedFileURL == target.standardizedFileURL }) { jump(to:index) }
            showNote("Saved as \(target.lastPathComponent)",seconds:1.5);return
        }
        let original=try await write(item,look:look,type:type,to:url)
        guard let original,let undoManager else { showNote("Saved");return }
        undoManager.registerUndo(withTarget:self) { model in
            MainActor.assumeIsolated {
                do { _=try files.replaceItemAt(url,withItemAt:original);model.saved(url,from:item);model.showNote("Original is back") }
                catch { Self.sayNotSaved(url,error) }
            }
        }
        undoManager.setActionName("Save")
        showNote("Saved  ·  ⌘Z to undo",seconds:1.5)
    }
    func stopSaving() { saveTask?.cancel() }
    /// The file is made in a temporary folder and put in place only when it is complete.
    /// Returns where the file it replaced is now, in the Trash.
    @discardableResult func write(_ item:PlayItem,look:Look,type:UTType,to target:URL) async throws -> URL? {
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
        var original:NSURL?
        if files.fileExists(atPath:target.path) {
            let name=target.deletingPathExtension().lastPathComponent+" (original \(UUID().uuidString.prefix(4)))."+target.pathExtension
            let kept=target.deletingLastPathComponent().appendingPathComponent(name)
            _=try files.replaceItemAt(target,withItemAt:made,backupItemName:name,options:.withoutDeletingBackupItem)
            // Some disks have no Trash: there the old file goes, as with any save.
            do { try files.trashItem(at:kept,resultingItemURL:&original) } catch { try? files.removeItem(at:kept) }
        } else { try files.moveItem(at:made,to:target) }
        saved(target,from:item)
        return original as URL?
    }
}
