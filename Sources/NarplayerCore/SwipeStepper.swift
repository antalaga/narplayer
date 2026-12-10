import Foundation

/// Turns a sideways two-finger swipe on a trackpad into one step, as in Photos and Preview:
/// fingers to the left show the next item, fingers to the right the previous one.
/// One swipe moves one item, however long it is. Each swipe picks its direction at its start,
/// so an up or down scroll that drifts sideways stays a scroll (see `ScrollStepper`).
public struct SwipeStepper: Sendable {
    public enum Axis: Sendable { case undecided, horizontal, vertical }
    /// Finger travel (in points) before the swipe counts.
    public var threshold: Double
    /// Movement (in points) that decides whether the swipe is sideways or up and down.
    public var decideAfter: Double
    public private(set) var axis: Axis = .undecided
    private var travelX = 0.0
    private var travelY = 0.0
    private var done = false

    public init(threshold: Double = 50, decideAfter: Double = 6) {
        self.threshold = threshold
        self.decideAfter = decideAfter
    }

    /// The fingers touched the trackpad: a new swipe starts.
    public mutating func begin() { axis = .undecided; travelX = 0; travelY = 0; done = false }

    /// `fingerDX` is the sideways travel of the fingers, right positive (whatever the natural-scrolling
    /// setting is); `dy` is the vertical delta. Returns 1 for the next item, -1 for the previous one, or 0.
    public mutating func step(fingerDX: Double, dy: Double) -> Int {
        guard fingerDX.isFinite, dy.isFinite else { return 0 }
        travelX += fingerDX; travelY += dy
        if axis == .undecided {
            guard abs(travelX) + abs(travelY) >= decideAfter else { return 0 }
            axis = abs(travelX) > abs(travelY) ? .horizontal : .vertical
        }
        guard axis == .horizontal, !done, abs(travelX) >= threshold else { return 0 }
        done = true
        return travelX < 0 ? 1 : -1
    }
}
