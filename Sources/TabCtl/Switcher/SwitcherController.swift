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
    private lazy var panel = SwitcherPanel(glass: preferences.usesGlass) { [weak self] in
        self?.handle($0)
    }

    /// The modifier in effect. Differs from the preference if that was refused.
    private(set) var hold = HoldModifier.option
    private var triggerHotKeys: [HotKeyCenter.Token] = []
    private var machine = SwitcherMachine()
    /// The windows of the current session, in the order they had when it started,
    /// so that they stay put while the user steps through them. Windows that close
    /// meanwhile are dropped.
    private var session: [WindowRecord] = []
    /// The part of `session` that matches `query`. The machine's indices refer to
    /// this list.
    private var shown: [WindowRecord] = []
    private var query = SearchQuery("")
    private var sessionHotKeys: [HotKeyCenter.Token] = []
    private var showTimer: Timer?
    private var repeatTimer: Timer?

    init(store: WindowStore, preferences: Preferences) {
        self.store = store
        self.preferences = preferences
        _ = panel  // Built now, so that the first switch does not pay for it.
        store.onChange = { [weak self] in self?.windowsChanged() }
    }

    /// Puts the shortcut chosen in the preferences into effect, replacing the
    /// current one. Until this is called the switcher does not react to anything.
    func applyShortcut() {
        send(.cancel)
        guard !activate(preferences.holdModifier) else { return }
        Log.input.error("The chosen shortcut could not be registered; using Option+Tab")
        _ = activate(.option)
    }

    /// Puts the look chosen in the preferences into effect.
    func applyAppearance() {
        panel.setGlass(preferences.usesGlass)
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
        let forward = registerTrigger(modifiers: hold.carbon, .forward)
        let backward = registerTrigger(modifiers: hold.carbon | UInt32(shiftKey), .backward)
        triggerHotKeys = [forward, backward].compactMap { $0 }
        return forward != nil
    }

    // MARK: Input

    private func registerTrigger(modifiers: UInt32, _ direction: Direction) -> HotKeyCenter.Token? {
        hotKeys.register(
            .init(keyCode: kVK_Tab, modifiers: modifiers),
            onPress: { [weak self] in self?.triggerPressed(direction) },
            onRelease: { [weak self] in self?.stopRepeating() }
        )
    }

    private func triggerPressed(_ direction: Direction) {
        if !machine.isActive {
            session = store.windows
            shown = session
        }
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        send(.trigger(direction, itemCount: shown.count, frontIsCurrent: shown.first?.pid == frontmost))
        repeatWhileHeld { .step(direction) }
    }

    /// Registers hold + `keyCode` for the current session.
    private func registerSessionKey(_ keyCode: Int, _ onPress: @escaping @MainActor () -> Void) {
        let token = hotKeys.register(
            .init(keyCode: keyCode, modifiers: hold.carbon),
            onPress: onPress,
            onRelease: { [weak self] in self?.stopRepeating() }
        )
        if let token { sessionHotKeys.append(token) }
    }

    private func registerSessionKeys() {
        let moves: [(Int, @MainActor () -> SwitcherMachine.Event)] = [
            (kVK_RightArrow, { .step(.forward) }),
            (kVK_LeftArrow, { .step(.backward) }),
            (kVK_DownArrow, { [panel] in .stepRow(.forward, columns: panel.columns) }),
            (kVK_UpArrow, { [panel] in .stepRow(.backward, columns: panel.columns) }),
        ]
        for (key, event) in moves {
            registerSessionKey(key) { [weak self] in
                self?.send(event())
                self?.repeatWhileHeld(event)
            }
        }
        registerSessionKey(kVK_Escape) { [weak self] in self?.send(.cancel) }
        registerSessionKey(kVK_ANSI_S) { [weak self] in self?.send(.search) }

        // The same keys as in the system's switcher and in most apps. Without a
        // claim on them they would reach the app underneath instead.
        let actions: [(Int, WindowAction)] = [
            (kVK_ANSI_W, .close), (kVK_ANSI_M, .minimize), (kVK_ANSI_H, .hideApp), (kVK_ANSI_Q, .quitApp),
        ]
        for (key, action) in actions {
            registerSessionKey(key) { [weak self] in self?.act(action) }
        }
    }

    private func unregisterSessionKeys() {
        for token in sessionHotKeys {
            hotKeys.unregister(token)
        }
        sessionHotKeys = []
    }

    /// Only once the panel is there: before that, the user cannot see which window
    /// they would be closing.
    private func act(_ action: WindowAction) {
        guard machine.phase == .visible, shown.indices.contains(machine.selection) else { return }
        WindowActions.perform(action, on: shown[machine.selection])
    }

    /// Carbon reports a held key only once, so key repeat is reproduced here. The
    /// timer only ever moves the selection: it cannot start a session.
    private func repeatWhileHeld(_ event: @escaping @MainActor () -> SwitcherMachine.Event) {
        stopRepeating()
        guard machine.isActive else { return }
        repeatTimer = .onMain(
            after: NSEvent.keyRepeatDelay,
            repeating: max(NSEvent.keyRepeatInterval, 0.02)
        ) { [weak self] in
            self?.send(event())
        }
    }

    private func stopRepeating() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    private func handle(_ input: SwitcherPanel.Input) {
        switch input {
        case .point(let index): send(.point(index))
        case .click(let index): send(.pick(index))
        case .step(let direction): send(.step(direction))
        case .stepRow(let direction): send(.stepRow(direction, columns: panel.columns))
        case .confirm: send(.confirm)
        case .dismiss: send(.cancel)
        case .query(let text):
            guard machine.isActive else { return }
            query = SearchQuery(text)
            shown = session.filter { matchesQuery($0) }
            send(.listChanged(itemCount: shown.count, selection: 0))
        }
    }

    // MARK: Window list

    private func matchesQuery(_ window: WindowRecord) -> Bool {
        query.matches(appName: window.appName, title: window.title)
    }

    /// Brings a running session up to date: closed windows go, titles and icons
    /// change, new windows wait for the next session.
    private func windowsChanged() {
        guard machine.isActive else { return }
        let selected = shown.indices.contains(machine.selection) ? shown[machine.selection].id : nil
        session = session.compactMap { store.window($0.id) }
        shown = session.filter { matchesQuery($0) }
        // If the selected window is gone, the one that takes its place is next.
        let index = shown.firstIndex { $0.id == selected } ?? machine.selection
        send(.listChanged(itemCount: shown.count, selection: index))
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
                panel.show(shown, selection: machine.selection)
            }

        case .hidePanel:
            panel.hide()

        case .beginSearch:
            // The panel has the keyboard now, and the modifier no longer matters.
            // The user may still be holding it while typing the first letters,
            // which must not close or quit anything.
            stopSessionInput()
            panel.beginSearch()

        case .reload:
            panel.update(shown, selection: machine.selection)

        case .select(let index):
            panel.select(index)

        case .focus(let index):
            guard shown.indices.contains(index) else { return }
            let window = shown[index]
            store.promote(window.id)
            WindowFocuser.focus(window)
        }
    }

    private func beginSession() {
        // Claimed only while a session runs; the rest of the time these keys keep
        // their normal meaning in other apps.
        registerSessionKeys()
        modifiers.begin(watching: hold.flags) { [weak self] in
            self?.send(.modifierReleased)
        }
        showTimer = .onMain(after: preferences.panelDelay) { [weak self] in
            self?.send(.showDelayElapsed)
        }
    }

    private func stopSessionInput() {
        unregisterSessionKeys()
        modifiers.end()
        showTimer?.invalidate()
        showTimer = nil
        stopRepeating()
    }

    private func endSession() {
        stopSessionInput()
        session = []
        shown = []
        query = SearchQuery("")
    }
}
