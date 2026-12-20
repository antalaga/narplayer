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
        guard bins>0 else { return ([],[]) }
        let wave=try await readWaveform(url,bins:bins,includeBass:false,isCancelled:isCancelled)
        return (wave.peaks,wave.energy)
    }

    /// About 25 steps a second for songs, with a memory limit for longer recordings.
    public static func songAnalysis(_ url:URL,isCancelled:@Sendable ()->Bool={ false }) async throws -> (peaks:[Float],rhythm:Rhythm,classicAudio:ClassicAudio) {
        let wave=try await readWaveform(url,bins:nil,includeBass:true,isCancelled:isCancelled)
        let rhythm=Rhythm(energy:wave.energy,bass:wave.bass,stepSeconds:wave.stepSeconds)
        return (wave.peaks,rhythm,wave.classicAudio)
    }

    private struct Waveform {
        var peaks:[Float]=[]
        var energy:[Float]=[]
        var bass:[Float]=[]
        var stepSeconds=0.04
        var classicAudio=ClassicAudio()
    }

    private static func readWaveform(_ url:URL,bins requestedBins:Int?,includeBass:Bool,isCancelled:@Sendable ()->Bool) async throws -> Waveform {
        let asset=AVURLAsset(url:url)
        guard !isCancelled(),let track=try await asset.loadTracks(withMediaType:.audio).first else { return Waveform() }
        let seconds=try await asset.load(.duration).seconds
        guard seconds.isFinite,seconds>0 else { return Waveform() }
        let bins=requestedBins ?? Int(min(36_000,max(1,(seconds*25).rounded())))
        let rate=includeBass ? ClassicAudioCollector.sampleRate:8000.0
        let reader=try AVAssetReader(asset:asset)
        let output=AVAssetReaderTrackOutput(track:track,outputSettings:[
            AVFormatIDKey:kAudioFormatLinearPCM,AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,
            AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false,AVNumberOfChannelsKey:1,AVSampleRateKey:rate
        ])
        output.alwaysCopiesSampleData=false
        guard reader.canAdd(output) else { return Waveform() }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        let framesPerBin=seconds*rate/Double(bins)
        let classic=includeBass ? ClassicAudioCollector(framesPerStep:framesPerBin,count:bins):nil
        var peaks=[Float](repeating:0,count:bins),squares=[Float](repeating:0,count:bins),counts=[Int](repeating:0,count:bins)
        var bassSquares=[Float](repeating:0,count:includeBass ? bins:0)
        // Two low-pass stages isolate the kick and bass from the rest of the mix.
        let lowPass=Float(1-exp(-2 * .pi*180/rate))
        var low:Float=0, bass:Float=0
        var endFrame=0.0
        while let buffer=output.copyNextSampleBuffer() {
            if isCancelled() { reader.cancelReading();return Waveform() }
            guard let block=CMSampleBufferGetDataBuffer(buffer) else { continue }
            var length=0,pointer:UnsafeMutablePointer<CChar>?
            guard CMBlockBufferGetDataPointer(block,atOffset:0,lengthAtOffsetOut:nil,totalLengthOut:&length,dataPointerOut:&pointer) == kCMBlockBufferNoErr,let pointer else { continue }
            let count=length/MemoryLayout<Float>.size
            let timestamp=CMSampleBufferGetPresentationTimeStamp(buffer).seconds
            let startFrame=timestamp.isFinite ? max(0,(timestamp*rate).rounded()):endFrame
            if startFrame>endFrame+1 { low=0;bass=0 }
            endFrame=startFrame+Double(count)
            pointer.withMemoryRebound(to:Float.self,capacity:count) { samples in
                classic?.append(UnsafeBufferPointer(start:samples,count:count),startingAt:Int(startFrame))
                for i in 0..<count {
                    let frame=startFrame+Double(i)
                    let bin=Int(min(Double(bins-1),frame/framesPerBin))
                    let value=abs(samples[i])
                    if value>peaks[bin] { peaks[bin]=value }
                    squares[bin]+=value*value;counts[bin]+=1
                    if includeBass {
                        low+=(samples[i]-low)*lowPass
                        bass+=(low-bass)*lowPass
                        bassSquares[bin]+=bass*bass
                    }
                }
            }
        }
        if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        func rms(_ values:[Float])->[Float] {
            values.indices.map { counts[$0]>0 ? min(1,(values[$0]/Float(counts[$0])).squareRoot()):0 }
        }
        return Waveform(peaks:peaks.map { min(1,$0) },energy:rms(squares),bass:rms(bassSquares),
                        stepSeconds:seconds/Double(bins),classicAudio:classic?.result() ?? ClassicAudio())
    }
}
