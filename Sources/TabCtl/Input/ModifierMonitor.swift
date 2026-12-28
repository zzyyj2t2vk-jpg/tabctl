import CoreGraphics
import Foundation

/// Reports the moment the held modifier is released, which commits a switch.
///
/// It is active only during a switcher session, so it costs nothing while idle.
/// Two sources feed it:
/// - A listen-only event tap for `flagsChanged`, for an immediate response.
///   Being listen-only, it cannot stall the system's input pipeline the way an
///   active tap does when its callback is slow.
/// - A short poll of the modifier state. It covers the cases in which the tap
///   delivers nothing: Secure Input, a tap the system disabled, missing listen
///   access, or a modifier released before the tap was enabled.
@MainActor
final class ModifierMonitor {
    private var tap: CFMachPort?
    private var poll: Timer?
    private var watched: CGEventFlags = []
    private var onRelease: (@MainActor () -> Void)?

    /// Starts watching. `onRelease` is called once, as soon as any of `flags` is
    /// no longer held. It also fires if that is already the case, though never
    /// before this method has returned.
    func begin(watching flags: CGEventFlags, onRelease: @escaping @MainActor () -> Void) {
        watched = flags
        self.onRelease = onRelease

        createTapIfAllowed()
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }

        // The first poll runs on the next pass of the run loop.
        poll = .onMain(after: 0, repeating: 1.0 / 60, tolerance: 0.004) { [weak self] in
            self?.evaluate(CGEventSource.flagsState(.combinedSessionState))
        }
    }

    func end() {
        onRelease = nil
        poll?.invalidate()
        poll = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
    }

    private func evaluate(_ flags: CGEventFlags) {
        guard let onRelease, !flags.isSuperset(of: watched) else { return }
        self.onRelease = nil  // Report once.
        onRelease()
    }

    private func createTapIfAllowed() {
        // Creating a keyboard tap without listen access can raise a second
        // permission prompt (Input Monitoring). The poll covers that case.
        guard tap == nil, CGPreflightListenEventAccess() else { return }

        let mask = CGEventMask(1) << CGEventType.flagsChanged.rawValue
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: modifierTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            Log.input.notice("Modifier event tap unavailable; relying on polling")
            return
        }
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0),
            .commonModes
        )
        tap = port
    }

    fileprivate func tapFired(_ type: CGEventType, flags: CGEventFlags?) {
        switch type {
        case .flagsChanged:
            if let flags { evaluate(flags) }
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Re-arm only while a session is still waiting for the release.
            if onRelease != nil, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        default:
            break
        }
    }
}

/// Runs on the main thread: the tap's source is on the main run loop.
private func modifierTapCallback(
    _: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    // The "tap disabled" notifications do not carry a real event, so the event
    // is only read for `flagsChanged`.
    let flags: CGEventFlags? = type == .flagsChanged ? event.flags : nil
    if let userInfo {
        let monitor = Unmanaged<ModifierMonitor>.fromOpaque(userInfo).takeUnretainedValue()
        MainActor.assumeIsolated {
            monitor.tapFired(type, flags: flags)
        }
    }
    return Unmanaged.passUnretained(event)
}
