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
        let peaks=try await NativeMedia.waveformPeaks(url,bins:20)
        XCTAssertEqual(peaks.count,20)
        XCTAssertGreaterThan(peaks[2],0.7)
        XCTAssertLessThan(peaks[17],0.2)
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
