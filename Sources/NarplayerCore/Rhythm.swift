import Foundation

/// A song's energy and accents, sampled by playback time so seeks and pauses need no animation state.
public struct Rhythm: Sendable, Equatable {
    public struct Motion: Sendable, Equatable {
        /// The slowly changing intensity of the music.
        public let level: Double
        /// A brief, softened response to a distinct hit.
        public let pulse: Double
        /// A continuous clock that advances faster in louder passages.
        public let drift: Double

        public init(level: Double = 0, pulse: Double = 0, drift: Double = 0) {
            self.level = level
            self.pulse = pulse
            self.drift = drift
        }
    }

    public struct Accent: Sendable, Equatable {
        public let step: Int
        public let age: Double
        public let strength: Double
    }

    /// RMS energy scaled so the loudest step is 1.
    public let energy: [Float]
    public let onsets: [Float]
    public let beats: [Int]
    /// Cumulative energy, normalized to end at the step count.
    public let travel: [Float]

    private let stepSeconds: Double
    private let levels: [Float]
    private let meanEnergy: Double

    public init() { self.init(energy: []) }

    /// Each step describes the interval starting at its index times `stepSeconds`.
    public init(energy raw: [Float], bass: [Float] = [], stepSeconds: Double = 0.04, window: Int = 6) {
        let stepSeconds = stepSeconds.isFinite && stepSeconds > 0 ? stepSeconds : 0.04
        self.stepSeconds = stepSeconds
        let count = raw.count
        let loudest = raw.max() ?? 0
        energy = loudest > 0 ? raw.map { $0 / loudest } : raw

        var levels: [Float] = [], travel: [Float] = []
        levels.reserveCapacity(count)
        travel.reserveCapacity(count)
        let attack = Float(1 - exp(-stepSeconds / 0.32))
        let release = Float(1 - exp(-stepSeconds / 1.15))
        var level: Float = 0, total = 0.0
        for rms in raw {
            let gain = min(1, max(0, (20 * log10(max(0.0001, rms)) + 50) / 42))
            let target = gain * gain
            level += (target - level) * (target > level ? attack : release)
            levels.append(level)
            total += Double(rms)
            travel.append(Float(total))
        }
        let mean = count > 0 ? total / Double(count) : 0
        meanEnergy = mean
        self.levels = levels
        self.travel = mean > 0 ? travel.map { Float(Double($0) / mean) } : travel

        // Look for a rise above the recent bed of sound. Bass keeps kicks visible
        // in dense mixes where the overall level barely moves.
        let window = max(1, window)
        let hasBass = bass.count == count
        var recent: Double = 0, recentBass: Double = 0
        var rises = [Float](repeating: 0, count: count)
        for i in raw.indices.dropFirst() {
            recent += Double(raw[i - 1])
            if hasBass { recentBass += Double(bass[i - 1]) }
            if i > window {
                recent -= Double(raw[i - window - 1])
                if hasBass { recentBass -= Double(bass[i - window - 1]) }
            }
            let size = Double(min(i, window))
            let before = Float(recent / size)
            let beforeBass = Float(recentBass / size)
            let wideRise = raw[i] - before - max(0.007, before * 0.12)
            let bassRise = hasBass ? (bass[i] - beforeBass - max(0.006, beforeBass * 0.14)) * 1.3 : 0
            rises[i] = max(0, wideRise, bassRise)
        }
        let positive = rises.filter { $0 > 0 }.sorted()
        let upperRise = positive.isEmpty ? 0 : positive[Int(Double(positive.count - 1) * 0.92)]
        let scale = max(0.055, upperRise)
        let onsets = rises.map { min(1, $0 / scale) }
        self.onsets = onsets

        var beats: [Int] = []
        let look = max(1, Int((0.075 / max(0.001, stepSeconds)).rounded()))
        let spacing = max(2, Int((0.12 / max(0.001, stepSeconds)).rounded()))
        var last = -spacing
        for i in rises.indices where onsets[i] > 0.36 && i - last >= spacing {
            let neighbors = max(0, i - look)...min(count - 1, i + look)
            if rises[neighbors].max() == rises[i] {
                beats.append(i)
                last = i
            }
        }
        self.beats = beats
    }

    /// The number of beats up to and including `step`.
    public func beatCount(upTo step: Int) -> Int {
        var low = 0, high = beats.count
        while low < high {
            let mid = (low + high) / 2
            if beats[mid] <= step { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// The beats in the `span` steps up to and including `step`, newest first.
    public func beats(before step: Int, span: Int) -> [Int] {
        var found: [Int] = [], i = beatCount(upTo: step) - 1
        while i >= 0, beats[i] > step - span {
            found.append(beats[i])
            i -= 1
        }
        return found
    }

    /// Interpolated so the landscape can scroll smoothly between analysis steps.
    public func level(at seconds: Double) -> Double {
        guard seconds.isFinite, !levels.isEmpty else { return 0 }
        let step = max(0, min(seconds / stepSeconds, Double(levels.count - 1)))
        return sample(levels, at: step)
    }

    public func motion(at seconds: Double) -> Motion {
        guard seconds.isFinite, seconds >= 0 else { return Motion() }
        var pulse = 0.0
        for accent in accents(at: seconds, within: 0.62) {
            let attack = min(1, accent.age / 0.065)
            let tail = max(0, 1 - accent.age / 0.62)
            let shape = attack * attack * (3 - 2 * attack) * tail * tail
            pulse = max(pulse, accent.strength * shape)
        }
        // The integral starts at zero and grows continuously through the first bin.
        let step = min(Double(travel.count), seconds / stepSeconds)
        let distance = !travel.isEmpty && step >= 1
            ? sample(travel, at: step - 1)
            : Double(travel.first ?? 0) * step
        let drift = seconds * 0.13 + distance * meanEnergy * stepSeconds * 3.1
        return Motion(level: level(at: seconds), pulse: pulse, drift: drift)
    }

    public func accents(at seconds: Double, within interval: Double) -> [Accent] {
        guard seconds.isFinite, seconds >= 0, interval > 0, let last = beats.last else { return [] }
        let current = Int(min(Double(last), seconds / stepSeconds))
        var i = beatCount(upTo: current) - 1
        var accents: [Accent] = []
        while i >= 0 {
            let step = beats[i]
            let age = max(0, seconds - Double(step) * stepSeconds)
            if age >= interval { break }
            let weight = 0.55 + 0.45 * Double(levels[step])
            accents.append(Accent(step: step, age: age, strength: Double(onsets[step]) * weight))
            i -= 1
        }
        return accents
    }

    private func sample(_ values: [Float], at step: Double) -> Double {
        let lower = Int(step)
        let upper = min(lower + 1, values.count - 1)
        let fraction = step - Double(lower)
        return Double(values[lower]) * (1 - fraction) + Double(values[upper]) * fraction
    }
}
