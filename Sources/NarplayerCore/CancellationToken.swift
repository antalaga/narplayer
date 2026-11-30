import Foundation

/// A flag that background work checks to stop early. Safe to use from any thread.
public final class CancellationToken:@unchecked Sendable {
    private let lock=NSLock()
    private var cancelled=false
    public init() {}
    public var isCancelled:Bool { lock.lock();defer { lock.unlock() };return cancelled }
    public func cancel() { lock.lock();cancelled=true;lock.unlock() }
}
