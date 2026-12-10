import AVFoundation
import MediaToolbox
import NarplayerCore

/// Sound louder than 100 %. A player's own volume stops at 100 %; past it, the sound runs through an
/// audio tap that multiplies the samples, with a soft limit so peaks round off instead of crackling.
/// The tap is added only when the volume first goes past 100 %, and at 100 % or less it changes nothing,
/// so normal playback is exactly as before.
final class VolumeBoost:@unchecked Sendable {
    /// The gain, 1 or more. Written on the main thread and read on the audio thread; a 32-bit store is atomic.
    private let storage=UnsafeMutablePointer<Float32>.allocate(capacity:1)
    /// False when a track's samples are not 32-bit float; that track then plays without the boost.
    fileprivate var floatSamples=true
    /// Sample frames that went through the tap (for the self-test).
    private(set) var frames=0
    var gain:Float {
        get { storage.pointee }
        set { storage.pointee=max(1,newValue) }
    }
    init() { storage.initialize(to:1) }
    deinit { storage.deallocate() }

    /// An audio mix that runs each audio track through the boost. Nil when a tap cannot be made.
    func audioMix(for tracks:[AVAssetTrack])->AVAudioMix? {
        var inputs:[AVAudioMixInputParameters]=[]
        for track in tracks {
            let info=Unmanaged.passRetained(self).toOpaque()
            var callbacks=MTAudioProcessingTapCallbacks(
                version:kMTAudioProcessingTapCallbacksVersion_0,clientInfo:info,
                init:{ _,clientInfo,storage in storage.pointee=clientInfo },
                finalize:{ tap in Unmanaged<VolumeBoost>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
                prepare:{ tap,_,format in
                    let box=Unmanaged<VolumeBoost>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                    let asbd=format.pointee
                    box.floatSamples=asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0 && asbd.mBitsPerChannel == 32
                },
                unprepare:nil,
                process:{ tap,count,_,buffers,framesOut,flagsOut in
                    guard MTAudioProcessingTapGetSourceAudio(tap,count,buffers,flagsOut,nil,framesOut) == noErr else { return }
                    let box=Unmanaged<VolumeBoost>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                    box.frames+=Int(framesOut.pointee)
                    let gain=box.gain
                    guard gain>1.0001,box.floatSamples else { return }
                    for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                        guard let data=buffer.mData else { continue }
                        let samples=data.assumingMemoryBound(to:Float32.self)
                        for i in 0..<Int(buffer.mDataByteSize)/MemoryLayout<Float32>.size { samples[i]=SoftLimiter.limit(samples[i]*gain) }
                    }
                })
            var tap:MTAudioProcessingTap?
            guard MTAudioProcessingTapCreate(kCFAllocatorDefault,&callbacks,kMTAudioProcessingTapCreationFlag_PostEffects,&tap) == noErr,let tap else {
                Unmanaged<VolumeBoost>.fromOpaque(info).release();continue
            }
            let input=AVMutableAudioMixInputParameters(track:track);input.audioTapProcessor=tap
            inputs.append(input)
        }
        guard !inputs.isEmpty else { return nil }
        let mix=AVMutableAudioMix();mix.inputParameters=inputs
        return mix
    }
}
