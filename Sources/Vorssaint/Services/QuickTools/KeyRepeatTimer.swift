import AppKit

/// Steps once immediately, then repeats at the system key repeat delay and
/// interval until stopped, or until `step` reports it can go no further.
final class KeyRepeatTimer {
    private var timer: DispatchSourceTimer?
    var isRunning: Bool { timer != nil }

    /// `step` returns false when there is nowhere left to go (level at an end).
    func start(step: @escaping () -> Bool) {
        stop()
        guard step() else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(
            deadline: .now() + NSEvent.keyRepeatDelay,
            repeating: NSEvent.keyRepeatInterval)
        source.setEventHandler { [weak self] in
            if !step() { self?.stop() }
        }
        timer = source
        source.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }
}
