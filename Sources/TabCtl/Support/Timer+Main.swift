import Foundation

extension Timer {
    /// Schedules a timer on the main run loop in the common modes, so it keeps
    /// firing while a menu is being tracked.
    ///
    /// Pass `repeating` for a repeating timer; otherwise it fires once.
    @MainActor
    static func onMain(
        after delay: TimeInterval,
        repeating interval: TimeInterval? = nil,
        tolerance: TimeInterval = 0,
        _ body: @escaping @MainActor () -> Void
    ) -> Timer {
        let timer = Timer(
            fire: Date(timeIntervalSinceNow: delay),
            interval: interval ?? 0,
            repeats: interval != nil
        ) { _ in
            // Scheduled on the main run loop, so this always runs on the main thread.
            MainActor.assumeIsolated { body() }
        }
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}
