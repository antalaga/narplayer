import Foundation

/// The volume goes from 0 to 2 (200 %). Up to 100 % it moves freely. There it stops, so a long swipe
/// or a held key does not go past it by accident. To go louder, push up again a couple of times
/// (separate key presses or swipes, each after a short pause, close together in time). Then it goes on to 200 %.
public struct VolumeGate: Sendable {
    public static let maximum: Float = 2
    /// Pushes at 100 % before the volume goes past it.
    public var pushesNeeded: Int
    /// A push is up-movement after at least this pause (seconds); events of one swipe come closer together.
    public var pushPause: Double
    /// Pushes further apart than this (seconds) start the count again.
    public var forgetAfter: Double
    private var pushes = 0
    private var lastUp = -Double.infinity

    public init(pushesNeeded: Int = 2, pushPause: Double = 0.2, forgetAfter: Double = 2.5) {
        self.pushesNeeded = pushesNeeded
        self.pushPause = pushPause
        self.forgetAfter = forgetAfter
    }

    /// The new volume after a change of `step` from `current` at `time` (seconds).
    public mutating func next(from current: Float, step: Float, time: Double) -> Float {
        guard step.isFinite, current.isFinite else { return current }
        guard step > 0 else { pushes = 0; return min(Self.maximum, max(0, current + step)) }
        let pause = time - lastUp
        lastUp = time
        if current < 1 - 0.0001 {
            pushes = 0
            return min(1, current + step)
        }
        if current > 1 + 0.0001 { return min(Self.maximum, current + step) }
        // At 100 %: count the pushes.
        if pause > forgetAfter { pushes = 0 }
        if pause >= pushPause { pushes += 1 }
        guard pushes >= pushesNeeded else { return 1 }
        return min(Self.maximum, 1 + step)
    }
}

/// Keeps boosted sound inside the range a speaker can play. Quiet samples are not changed;
/// loud ones are rounded off smoothly instead of being cut flat (which crackles).
public enum SoftLimiter {
    public static let knee: Float = 0.8
    @inline(__always) public static func limit(_ sample: Float) -> Float {
        let size = abs(sample)
        guard size > knee else { return sample }
        let room = 1 - knee
        let rounded = knee + room * tanh((size - knee) / room)
        return sample < 0 ? -rounded : rounded
    }
}
