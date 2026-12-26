import XCTest
import AVFoundation
@testable import NarplayerCore

final class NativeMediaTests:XCTestCase {
    func testKindsComeFromTheFileName() {
        func kind(_ name:String)->PlayItem.Kind? { PlayItem.Kind.detect(URL(fileURLWithPath:"/m/\(name)")) }
        XCTAssertEqual(kind("a.JPG"),.photo)
        XCTAssertEqual(kind("moving.gif"),.photo,"A GIF moves in the photo view.")
        XCTAssertEqual(kind("clip.mp4"),.video)
        XCTAssertEqual(kind("clip.mkv"),.video,"Known media stays in the list; the player says why it cannot play.")
        XCTAssertEqual(kind("song.mp3"),.audio)
        XCTAssertNil(kind("notes.txt"))
        XCTAssertNil(kind("README"))
    }

    /// A loud second, then a quiet one: the peaks follow.
    func testWaveformFollowsTheLoudness() async throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("narplayer-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at:url) }
        let format=AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
        let file=try AVAudioFile(forWriting:url,settings:format.settings)
        let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:88200)!
        buffer.frameLength=88200
        for i in 0..<88200 { buffer.floatChannelData![0][i]=Float(sin(Double(i)*0.05))*(i<44100 ? 0.9:0.1) }
        try file.write(from:buffer)
        let problem=await NativeMedia.problem(url)
        XCTAssertNil(problem)
        let peaks=try await NativeMedia.waveform(url,bins:20).peaks
        XCTAssertEqual(peaks.count,20)
        XCTAssertGreaterThan(peaks[2],0.7)
        XCTAssertLessThan(peaks[17],0.2)
    }

    /// Two short low notes at the same RMS as the high tone around them.
    func testSongAnalysisRetainsBassHitsAtTheirPlaybackTime() async throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("narplayer-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at:url) }
        let rate=44100.0
        let frames=Int(rate*3.13)
        let format=AVAudioFormat(standardFormatWithSampleRate:rate,channels:1)!
        let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(frames))!
        buffer.frameLength=AVAudioFrameCount(frames)
        for i in 0..<frames {
            let time=Double(i)/rate
            let frequency:Double=(0.80..<0.92).contains(time) || (2.40..<2.52).contains(time) ? 80:1200
            buffer.floatChannelData![0][i]=0.30*Float(sin(2 * .pi*frequency*time))
        }
        try AVAudioFile(forWriting:url,settings:format.settings).write(from:buffer)
        let analysis=try await NativeMedia.songAnalysis(url)
        XCTAssertEqual(analysis.peaks.count,78)
        for time in [0.80,2.40] {
            XCTAssertGreaterThan(analysis.rhythm.motion(at:time+0.07).pulse,0.45)
            XCTAssertLessThan(analysis.rhythm.motion(at:time-0.1).pulse,0.01)
        }
    }

    func testClassicDisplaysFollowPCMAtTheRequestedTime() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("narplayer-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let rate = 44_100.0
        let frames = Int(rate * 3)
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        for i in 0..<frames {
            let time = Double(i) / rate
            let frequency = time < 1 ? 125.0 : 3990.0
            buffer.floatChannelData![0][i] = time < 2 ? 0.6 * Float(sin(2 * .pi * frequency * time)) : 0
        }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        let classic = try await NativeMedia.songAnalysis(url).classicAudio
        let bass = classic.spectrum(at: 0.5)
        let treble = classic.spectrum(at: 1.5)
        let bassBand = try XCTUnwrap(bass.indices.max { bass[$0].level < bass[$1].level })
        let trebleBand = try XCTUnwrap(treble.indices.max { treble[$0].level < treble[$1].level })
        XCTAssertLessThan(bassBand, 3)
        XCTAssertGreaterThan(trebleBand, 13)
        XCTAssertGreaterThan(bass[bassBand].level, 0.75)
        XCTAssertGreaterThan(treble[trebleBand].level, 0.75)
        let afterNote = classic.spectrum(at: 2.12)[trebleBand]
        XCTAssertEqual(afterNote.level, 0)
        XCTAssertGreaterThan(afterNote.peak, 0.5)
        XCTAssertEqual(classic.spectrum(at: 2.8)[trebleBand].peak, 0)

        let wave = classic.waveform(at: 0.5)
        XCTAssertGreaterThan(wave.max() ?? 0, 60)
        XCTAssertLessThan(wave.min() ?? 0, -60)
        XCTAssertNotEqual(wave, classic.waveform(at: 1.5))
        XCTAssertTrue(classic.waveform(at: 2.8).allSatisfy { $0 == 0 })
        XCTAssertEqual(classic.waveform(at: 0.5), wave, "Seeking back reproduces a paused frame.")
    }

    func testUnplayableFileGivesAReason() async throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("narplayer-\(UUID().uuidString).mkv")
        defer { try? FileManager.default.removeItem(at:url) }
        try Data(repeating:7,count:2000).write(to:url)
        let problem=await NativeMedia.problem(url)
        XCTAssertEqual(problem,"macOS cannot play this MKV file. Convert it to MP4 or M4A to play it here.")
    }
    func testDamagedFileSaysItIsDamaged() async throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("narplayer-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at:url) }
        try Data(repeating:7,count:2000).write(to:url)
        let problem=await NativeMedia.problem(url)
        XCTAssertEqual(problem,"This file appears to be damaged.")
    }
}
