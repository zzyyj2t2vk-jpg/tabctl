import AppKit
import Carbon.HIToolbox
import TabCtlCore

/// Wires input, the window list and the panel together around `SwitcherMachine`.
@MainActor
final class SwitcherController {
    private typealias Direction = SwitcherMachine.Direction

    private let store: WindowStore
    private let hotKeys = HotKeyCenter()
    private let modifiers = ModifierMonitor()
    private let panel = SwitcherPanel()

    private var machine = SwitcherMachine()
    /// The window list as it was when the current session started. Freezing it
    /// keeps the indices stable while the user steps through it.
    private var session: [WindowRecord] = []
    private var sessionHotKeys: [HotKeyCenter.Token] = []
    private var showTimer: Timer?
    private var repeatTimer: Timer?

    init(store: WindowStore) {
        self.store = store
    }

    /// Registers the trigger shortcuts: hold + Tab forward, hold + Shift + Tab
    /// backward. They stay registered for the lifetime of the app.
    func start() {
        let hold = Config.holdModifier.carbon
        _ = registerStepKey(kVK_Tab, modifiers: hold, .forward)
        _ = registerStepKey(kVK_Tab, modifiers: hold | UInt32(shiftKey), .backward)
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
        let hold = Config.holdModifier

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

        modifiers.begin(watching: hold.flags) { [weak self] in
            self?.send(.modifierReleased)
        }
        showTimer = .onMain(after: Config.panelShowDelay) { [weak self] in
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
