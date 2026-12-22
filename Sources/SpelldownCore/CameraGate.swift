import Foundation

/// The user's camera on/off switch, readable from any thread.
/// Each frame takes a ticket when it arrives; stopping voids every ticket already handed out,
/// so a frame still being read cannot change anything, even if the camera is started again.
public final class CameraGate: @unchecked Sendable {
    private let lock = NSLock()
    private var on = true
    private var run = 0

    public init() {}

    public var isOn: Bool { lock.withLock { on } }

    public func stop() {
        lock.withLock {
            on = false
            run += 1
        }
    }

    public func start() {
        lock.withLock { on = true }
    }

    /// Nil while stopped.
    public func ticket() -> Int? { lock.withLock { on ? run : nil } }

    public func isCurrent(_ ticket: Int) -> Bool { lock.withLock { on && ticket == run } }
}
