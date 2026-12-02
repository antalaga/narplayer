import Foundation
import AVFoundation

/// Narplayer plays with macOS alone (AVFoundation). It does not convert files.
public enum NativeMedia {
    /// Nil when macOS can play the file. Otherwise a short reason for the screen.
    public static func problem(_ url:URL) async -> String? {
        await problem(AVURLAsset(url:url))
    }
    /// The same check for an asset the player is about to use, so the file is opened only once.
    public static func problem(_ asset:AVURLAsset) async -> String? {
        let url=asset.url
        do {
            guard try await asset.load(.isPlayable) else {
                // Playable is false for both an unsupported format and a damaged file. The tracks
                // tell them apart: a damaged file cannot list its tracks.
                do {
                    _ = try await asset.load(.tracks)
                    return unsupported(url)
                } catch {
                    return reason(error,url)
                }
            }
            let tracks=try await asset.load(.tracks)
            var hasMedia=false
            for track in tracks where track.mediaType == .video || track.mediaType == .audio {
                hasMedia=true
                guard try await track.load(.isDecodable) else { return unsupported(url) }
            }
            return hasMedia ? nil:"This file has no sound or picture to play."
        } catch {
            return reason(error,url)
        }
    }
    private static func reason(_ error:Error,_ url:URL)->String {
        if let error=error as? AVError {
            switch error.code {
            case .fileFailedToParse: return "This file appears to be damaged."
            case .fileFormatNotRecognized: return unsupported(url)
            default: break
            }
        }
        return FileManager.default.isReadableFile(atPath:url.path) ? "This file could not be read. It may be damaged.":"This file could not be opened."
    }
    static func unsupported(_ url:URL)->String {
        let type=url.pathExtension.uppercased()
        return type.isEmpty ? "macOS cannot play this file.":"macOS cannot play this \(type) file. Convert it to MP4 or M4A to play it here."
    }

    /// Loudness over the whole sound, in `bins` steps from 0 to 1 (the peak of each step).
    /// The sound is read as mono at a low sample rate: enough for a picture, and quick.
    public static func waveformPeaks(_ url:URL,bins:Int,isCancelled:@Sendable ()->Bool={ false }) async throws -> [Float] {
        try await waveform(url,bins:bins,isCancelled:isCancelled).peaks
    }
    /// The peak of each step, and its energy (root mean square). The energy follows the beat much
    /// better than the peak, which stays near the top in loud, compressed music.
    public static func waveform(_ url:URL,bins:Int,isCancelled:@Sendable ()->Bool={ false }) async throws -> (peaks:[Float],energy:[Float]) {
        let asset=AVURLAsset(url:url)
        guard bins>0,let track=try await asset.loadTracks(withMediaType:.audio).first else { return ([],[]) }
        let seconds=try await asset.load(.duration).seconds
        guard seconds.isFinite,seconds>0 else { return ([],[]) }
        let rate=8000.0
        let reader=try AVAssetReader(asset:asset)
        let output=AVAssetReaderTrackOutput(track:track,outputSettings:[
            AVFormatIDKey:kAudioFormatLinearPCM,AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,
            AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false,AVNumberOfChannelsKey:1,AVSampleRateKey:rate
        ])
        output.alwaysCopiesSampleData=false
        guard reader.canAdd(output) else { return ([],[]) }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        let perBin=max(1,Int((seconds*rate/Double(bins)).rounded(.up)))
        var peaks=[Float](repeating:0,count:bins),squares=[Float](repeating:0,count:bins),counts=[Int](repeating:0,count:bins)
        var index=0
        while let buffer=output.copyNextSampleBuffer() {
            if isCancelled() { reader.cancelReading();return ([],[]) }
            guard let block=CMSampleBufferGetDataBuffer(buffer) else { continue }
            var length=0,pointer:UnsafeMutablePointer<CChar>?
            guard CMBlockBufferGetDataPointer(block,atOffset:0,lengthAtOffsetOut:nil,totalLengthOut:&length,dataPointerOut:&pointer) == kCMBlockBufferNoErr,let pointer else { continue }
            let count=length/MemoryLayout<Float>.size
            pointer.withMemoryRebound(to:Float.self,capacity:count) { samples in
                for i in 0..<count {
                    let bin=min(bins-1,index/perBin)
                    let value=abs(samples[i])
                    if value>peaks[bin] { peaks[bin]=value }
                    squares[bin]+=value*value;counts[bin]+=1
                    index+=1
                }
            }
        }
        if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        let energy=(0..<bins).map { counts[$0]>0 ? min(1,(squares[$0]/Float(counts[$0])).squareRoot()):0 }
        return (peaks.map { min(1,$0) },energy)
    }
}
