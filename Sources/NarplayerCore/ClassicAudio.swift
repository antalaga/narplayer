import Accelerate
import Foundation

/// Short PCM snapshots and logarithmic frequency bands indexed by playback time.
public struct ClassicAudio: Sendable {
    public struct Band: Sendable, Equatable {
        public let level: Double
        public let peak: Double
    }

    static let bandEdges = [32, 94, 156, 219, 282, 375, 469, 594, 750, 938, 1188, 1500,
                            1875, 2344, 2938, 3625, 4438, 5406, 6500, 7500]
    public static let bandCount = bandEdges.count - 1
    static let traceCount = 128

    private let stepSeconds: Double
    private let levels: [UInt8]
    private let traces: [Int8]
    private var frameCount: Int { levels.count / Self.bandCount }

    public init() { self.init(stepSeconds: 0.04, levels: [], traces: []) }

    fileprivate init(stepSeconds: Double, levels: [UInt8], traces: [Int8]) {
        self.stepSeconds = stepSeconds
        self.levels = levels
        self.traces = traces
    }

    public func spectrum(at seconds: Double) -> [Band] {
        guard frameCount > 0, seconds.isFinite else {
            return Array(repeating: Band(level: 0, peak: 0), count: Self.bandCount)
        }
        let frame = position(at: seconds)
        let lower = Int(frame)
        let upper = min(lower + 1, frameCount - 1)
        let fraction = frame - Double(lower)
        let oldest = Int(max(0, frame - 0.55 / stepSeconds))
        return (0..<Self.bandCount).map { band in
            let first = Double(levels[lower * Self.bandCount + band]) / 255
            let second = Double(levels[upper * Self.bandCount + band]) / 255
            let level = first + (second - first) * fraction
            var peak = level
            for previous in oldest...lower {
                let age = (frame - Double(previous)) * stepSeconds
                let previousLevel = Double(levels[previous * Self.bandCount + band]) / 255
                peak = max(peak, previousLevel - max(0, age - 0.10) * 2.25)
            }
            return Band(level: level, peak: peak)
        }
    }

    public func waveform(at seconds: Double) -> ArraySlice<Int8> {
        guard frameCount > 0, seconds.isFinite else { return [] }
        // Blending unrelated sections of PCM would cancel or double the trace.
        let start = Int(position(at: seconds).rounded()) * Self.traceCount
        return traces[start..<(start + Self.traceCount)]
    }

    private func position(at seconds: Double) -> Double {
        min(Double(frameCount - 1), max(0, seconds / stepSeconds - 0.5))
    }
}

/// Builds the classic displays during the same, bounded pass as the song's rhythm analysis.
final class ClassicAudioCollector {
    static let sampleRate = 16_000.0
    private static let fftBits: vDSP_Length = 9
    private static let windowSize = 1 << Int(fftBits)
    private let setup: FFTSetup
    private let framesPerStep: Double
    private let count: Int
    private let window: [Float]
    private let bands: [Range<Int>]
    private var samples = [Float](repeating: 0, count: windowSize)
    private var real = [Float](repeating: 0, count: windowSize)
    private var imaginary = [Float](repeating: 0, count: windowSize)
    private var levels: [UInt8]
    private var traces: [Int8]
    private var step = 0
    private var hasSamples = false

    init?(framesPerStep: Double, count: Int) {
        guard let setup = vDSP_create_fftsetup(Self.fftBits, FFTRadix(kFFTRadix2)) else { return nil }
        self.setup = setup
        self.framesPerStep = framesPerStep
        self.count = count
        let size = Self.windowSize
        window = (0..<size).map { 0.5 - 0.5 * cos(2 * .pi * Float($0) / Float(size)) }
        let edges = ClassicAudio.bandEdges.map { Int(ceil(Double($0 * size) / Self.sampleRate)) }
        bands = zip(edges, edges.dropFirst()).map { $0..<$1 }
        levels = [UInt8](repeating: 0, count: count * ClassicAudio.bandCount)
        traces = [Int8](repeating: 0, count: count * ClassicAudio.traceCount)
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    func append(_ buffer: UnsafeBufferPointer<Float>, startingAt firstFrame: Int) {
        let end = firstFrame + buffer.count
        while step < count {
            let start = max(0, Int(((Double(step) + 0.5) * framesPerStep).rounded()) - Self.windowSize / 2)
            guard start < end else { break }
            let stop = start + Self.windowSize
            let lower = max(start, firstFrame)
            let upper = min(stop, end)
            if lower < upper {
                hasSamples = true
                for frame in lower..<upper {
                    let value = buffer[frame - firstFrame]
                    samples[frame - start] = value.isFinite ? min(1, max(-1, value)) : 0
                }
            }
            guard stop <= end else { break }
            finishStep()
        }
    }

    func result() -> ClassicAudio {
        if step < count { finishStep() }
        return ClassicAudio(stepSeconds: framesPerStep / Self.sampleRate, levels: levels, traces: traces)
    }

    private func finishStep() {
        if hasSamples {
            measureBands()
            traceWave()
            samples.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
            hasSamples = false
        }
        step += 1
    }

    private func measureBands() {
        for i in samples.indices {
            real[i] = samples[i] * window[i]
            imaginary[i] = 0
        }
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                guard let real = real.baseAddress, let imaginary = imaginary.baseAddress else { return }
                var split = DSPSplitComplex(realp: real, imagp: imaginary)
                vDSP_fft_zip(setup, &split, 1, Self.fftBits, FFTDirection(FFT_FORWARD))
            }
        }
        let scale = 4 / Float(Self.windowSize) // Correct for the Hann window and the positive half of the FFT.
        for (band, bins) in bands.enumerated() {
            var power: Float = 0
            for bin in bins {
                power = max(power, real[bin] * real[bin] + imaginary[bin] * imaginary[bin])
            }
            let magnitude = power.squareRoot() * scale
            let trebleLift = 6 * Float(band) / Float(bands.count - 1)
            let decibels = 20 * log10(max(0.00001, magnitude)) + trebleLift
            let level = min(1, max(0, (decibels + 66) / 57))
            levels[step * bands.count + band] = UInt8((pow(level, 1.3) * 255).rounded())
        }
    }

    private func traceWave() {
        let count = ClassicAudio.traceCount
        let span = count * 2
        var start = (Self.windowSize - span) / 2
        var steepest: Float = 0
        // A rising zero crossing holds steady tones in place, like a triggered scope.
        for i in (start / 2)..<(Self.windowSize - span) where samples[i - 1] <= 0 && samples[i] > 0 {
            let slope = samples[i + 1] - samples[i - 2]
            if slope > steepest {
                steepest = slope
                start = i
            }
        }
        for i in 0..<count {
            let frame = start + i * 2
            let sample = (samples[frame] + samples[frame + 1]) / 2
            traces[step * count + i] = Int8((min(1, max(-1, sample)) * 127).rounded())
        }
    }
}
