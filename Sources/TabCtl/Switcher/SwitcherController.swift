import AppKit
import Carbon.HIToolbox
import TabCtlCore

/// Wires input, the window list and the panel together around `SwitcherMachine`.
@MainActor
final class SwitcherController {
    private typealias Direction = SwitcherMachine.Direction

    private let store: WindowStore
    private let preferences: Preferences
    private let hotKeys = HotKeyCenter()
    private let modifiers = ModifierMonitor()
    private lazy var panel = SwitcherPanel(
        onPoint: { [weak self] in self?.send(.point($0)) },
        onClick: { [weak self] in self?.send(.pick($0)) }
    )

    /// The modifier in effect. Differs from the preference if that was refused.
    private(set) var hold = HoldModifier.option
    private var triggerHotKeys: [HotKeyCenter.Token] = []
    private var machine = SwitcherMachine()
    /// The window list as it was when the current session started. Freezing it
    /// keeps the indices stable while the user steps through it.
    private var session: [WindowRecord] = []
    private var sessionHotKeys: [HotKeyCenter.Token] = []
    private var showTimer: Timer?
    private var repeatTimer: Timer?

    init(store: WindowStore, preferences: Preferences) {
        self.store = store
        self.preferences = preferences
        _ = panel  // Built now, so that the first switch does not pay for it.
    }

    /// Puts the shortcut chosen in the preferences into effect, replacing the
    /// current one. Until this is called the switcher does not react to anything.
    func applyShortcut() {
        send(.cancel)
        guard !activate(preferences.holdModifier) else { return }
        Log.input.error("The chosen shortcut could not be registered; using Option+Tab")
        _ = activate(.option)
    }

    /// Registers hold + Tab (forward) and hold + Shift + Tab (backward). Returns
    /// whether the forward shortcut, the one that matters, is in place.
    private func activate(_ modifier: HoldModifier) -> Bool {
        for token in triggerHotKeys {
            hotKeys.unregister(token)
        }
        triggerHotKeys = []

        if modifier == .command {
            guard SystemSwitcher.suspend() else { return false }
        } else {
            SystemSwitcher.resume()
        }

        hold = modifier
        let forward = registerStepKey(kVK_Tab, modifiers: hold.carbon, .forward)
        let backward = registerStepKey(kVK_Tab, modifiers: hold.carbon | UInt32(shiftKey), .backward)
        triggerHotKeys = [forward, backward].compactMap { $0 }
        return forward != nil
    }

    // MARK: Input

    private func registerStepKey(_ keyCode: Int, modifiers: UInt32, _ direction: Direction) -> HotKeyCenter.Token? {
        hotKeys.register(
            .init(keyCode: keyCode, modifiers: modifiers),
            onPress: { [weak self] in self?.stepKeyPressed(direction) },
            onRelease: { [weak self] in self?.stopRepeating() }
        )
    }

    private func stepKeyPressed(_ direction: Direction) {
        if !machine.isActive {
            session = store.windows
        }
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        send(.trigger(direction, itemCount: session.count, frontIsCurrent: session.first?.pid == frontmost))

        // Carbon reports a held key only once, so key repeat is reproduced
        // here. The timer only ever steps: it cannot start a session.
        guard machine.isActive else { return }
        repeatTimer?.invalidate()
        repeatTimer = .onMain(
            after: NSEvent.keyRepeatDelay,
            repeating: max(NSEvent.keyRepeatInterval, 0.02)
        ) { [weak self] in
            self?.send(.step(direction))
        }
    }

    private func stopRepeating() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    // MARK: State machine

    private func send(_ event: SwitcherMachine.Event) {
        for effect in machine.handle(event) {
            perform(effect)
        }
    }

    private func perform(_ effect: SwitcherMachine.Effect) {
        switch effect {
        case .beginSession:
            beginSession()

        case .endSession:
            endSession()

        case .showPanel:
            // Time spent here is the app's share of the trigger-to-pixels latency.
            Log.signposter.withIntervalSignpost("ShowPanel") {
                panel.show(session, selection: machine.selection)
            }

        case .hidePanel:
            panel.hide()

        case .select(let index):
            panel.select(index)

        case .focus(let index):
            guard session.indices.contains(index) else { return }
            let window = session[index]
            store.promote(window.id)
            WindowFocuser.focus(window)
        }
    }

    private func beginSession() {
        // Arrow keys and Escape are only claimed while a session runs; the rest
        // of the time hold + arrow keeps its normal meaning in other apps.
        sessionHotKeys = [
            registerStepKey(kVK_RightArrow, modifiers: hold.carbon, .forward),
            registerStepKey(kVK_LeftArrow, modifiers: hold.carbon, .backward),
            hotKeys.register(
                .init(keyCode: kVK_Escape, modifiers: hold.carbon),
                onPress: { [weak self] in self?.send(.cancel) }
            ),
        ].compactMap { $0 }

        // With Command held, these would still reach the app underneath, and
        // someone used to the system switcher expects Q to act on the selected
        // tile. Claimed and ignored, so a habit cannot quit the wrong app.
        if hold == .command {
            sessionHotKeys += [kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_H, kVK_ANSI_M].compactMap {
                hotKeys.register(.init(keyCode: $0, modifiers: hold.carbon), onPress: {})
            }
        }

        modifiers.begin(watching: hold.flags) { [weak self] in
            self?.send(.modifierReleased)
        }
        showTimer = .onMain(after: preferences.panelDelay) { [weak self] in
            self?.send(.showDelayElapsed)
        }
    }

    private func endSession() {
        for token in sessionHotKeys {
            hotKeys.unregister(token)
        }
        sessionHotKeys = []
        modifiers.end()
        showTimer?.invalidate()
        showTimer = nil
        stopRepeating()
        session = []
    }
}
