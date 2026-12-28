import Carbon.HIToolbox

/// Global shortcuts through Carbon `RegisterEventHotKey`.
///
/// Compared with an event tap, a Carbon hot key needs no permission, costs
/// nothing while idle (the window server only messages this process when the
/// exact combination is pressed) and still fires while Secure Input is active,
/// e.g. when a password field has focus.
@MainActor
final class HotKeyCenter {
    struct Shortcut: Hashable, Sendable {
        /// A virtual key code (`kVK_Tab`, `kVK_Escape`, ...).
        var keyCode: Int
        /// Carbon modifier mask (`optionKey`, `shiftKey`, ...).
        var modifiers: UInt32
    }

    /// Identifies a registration so it can be removed again.
    struct Token: Hashable, Sendable {
        fileprivate let id: UInt32
    }

    private struct Registration {
        let reference: EventHotKeyRef
        let onPress: @MainActor () -> Void
        let onRelease: (@MainActor () -> Void)?
    }

    private var registrations: [UInt32: Registration] = [:]
    private var nextID: UInt32 = 1
    private var eventHandler: EventHandlerRef?

    init() {
        let events = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        // The dispatcher target, rather than the application target, keeps hot
        // keys working while a menu is open.
        let status = InstallEventHandler(
            GetEventDispatcherTarget(), hotKeyEventHandler, events.count, events,
            Unmanaged.passUnretained(self).toOpaque(), &eventHandler
        )
        if status != noErr {
            Log.input.error("InstallEventHandler failed with status \(status)")
        }
    }

    /// Registers a system-wide shortcut. Returns `nil` if the system refuses it.
    ///
    /// Carbon reports a held key once: `onPress` when it goes down and
    /// `onRelease` when it comes back up, with no key repeat in between.
    func register(
        _ shortcut: Shortcut,
        onPress: @escaping @MainActor () -> Void,
        onRelease: (@MainActor () -> Void)? = nil
    ) -> Token? {
        let id = nextID
        nextID += 1
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.modifiers,
            EventHotKeyID(signature: hotKeySignature, id: id),
            GetEventDispatcherTarget(), 0, &reference
        )
        guard status == noErr, let reference else {
            Log.input.error("RegisterEventHotKey failed for key code \(shortcut.keyCode) with status \(status)")
            return nil
        }
        registrations[id] = Registration(reference: reference, onPress: onPress, onRelease: onRelease)
        return Token(id: id)
    }

    func unregister(_ token: Token) {
        guard let registration = registrations.removeValue(forKey: token.id) else { return }
        UnregisterEventHotKey(registration.reference)
    }

    fileprivate func dispatch(id: UInt32, pressed: Bool) {
        guard let registration = registrations[id] else { return }
        if pressed {
            registration.onPress()
        } else {
            registration.onRelease?()
        }
    }
}

/// Tags this app's hot keys so events for anyone else's are passed on: 'TCTL'.
private let hotKeySignature: OSType = 0x5443_544C

/// Carbon delivers hot key events on the main thread, through the main run loop.
private func hotKeyEventHandler(
    _: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }

    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
    )
    guard status == noErr, hotKeyID.signature == hotKeySignature else {
        return OSStatus(eventNotHandledErr)
    }

    let id = hotKeyID.id
    let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
    let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
    MainActor.assumeIsolated {
        center.dispatch(id: id, pressed: pressed)
    }
    return noErr
}
