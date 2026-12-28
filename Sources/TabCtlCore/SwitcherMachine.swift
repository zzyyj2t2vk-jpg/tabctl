/// The switcher's state machine, free of any UI or system dependency.
///
/// Feed it events; it returns the side effects to perform, in order. Keeping the
/// rules here rather than spread across callbacks makes the awkward cases
/// (a tap too quick to show the panel, cancel, wrap-around) unit-testable.
public struct SwitcherMachine: Sendable {
    public enum Direction: Sendable, Equatable {
        case forward, backward
    }

    public enum Event: Sendable, Equatable {
        /// The trigger shortcut was pressed.
        ///
        /// While idle this starts a session over a list of `itemCount` entries;
        /// `frontIsCurrent` says whether entry 0 is the window the user is already
        /// in, in which case the first target is entry 1. During a session it only
        /// steps, and both values are ignored.
        case trigger(Direction, itemCount: Int, frontIsCurrent: Bool)
        /// Move the selection during a session (key repeat, arrow keys).
        case step(Direction)
        /// The pointer moved onto this entry of the visible panel.
        case point(Int)
        /// This entry of the visible panel was clicked: commit it right away.
        case pick(Int)
        /// The delay before revealing the panel has passed.
        case showDelayElapsed
        /// The held modifier was released: commit the selection.
        case modifierReleased
        /// Abort without switching.
        case cancel
    }

    public enum Effect: Sendable, Equatable {
        /// Start listening for session-only input and arm the show delay.
        case beginSession
        /// Tear down everything `beginSession` set up.
        case endSession
        case showPanel
        case hidePanel
        /// The selection moved to this index.
        case select(Int)
        /// Bring the window at this index to the front.
        case focus(Int)
    }

    public enum Phase: Sendable, Equatable {
        case idle
        /// A session is running but the panel is not on screen yet.
        case armed
        case visible
    }

    public private(set) var phase: Phase = .idle
    public private(set) var selection = 0
    public private(set) var itemCount = 0

    public var isActive: Bool { phase != .idle }

    public init() {}

    public mutating func handle(_ event: Event) -> [Effect] {
        switch (phase, event) {
        case (.idle, .trigger(let direction, let count, let frontIsCurrent)):
            guard count > 0 else { return [] }
            itemCount = count
            switch direction {
            case .forward: selection = (frontIsCurrent && count > 1) ? 1 : 0
            case .backward: selection = count - 1
            }
            phase = .armed
            return [.beginSession, .select(selection)]

        case (.idle, _):
            // Late timers and stray key events after a session ended.
            return []

        case (_, .trigger(let direction, _, _)), (_, .step(let direction)):
            let delta = direction == .forward ? 1 : -1
            selection = (selection + delta + itemCount) % itemCount
            return [.select(selection)]

        case (.visible, .point(let index)):
            guard index != selection, (0..<itemCount).contains(index) else { return [] }
            selection = index
            return [.select(index)]

        case (.visible, .pick(let index)):
            guard (0..<itemCount).contains(index) else { return [] }
            selection = index
            phase = .idle
            return [.hidePanel, .focus(index), .endSession]

        case (.armed, .point), (.armed, .pick):
            // There is no panel to point at yet.
            return []

        case (.armed, .showDelayElapsed):
            phase = .visible
            return [.showPanel]

        case (.visible, .showDelayElapsed):
            return []

        case (.armed, .modifierReleased):
            // Released before the panel appeared: switch without ever drawing it.
            phase = .idle
            return [.focus(selection), .endSession]

        case (.visible, .modifierReleased):
            phase = .idle
            return [.hidePanel, .focus(selection), .endSession]

        case (.armed, .cancel):
            phase = .idle
            return [.endSession]

        case (.visible, .cancel):
            phase = .idle
            return [.hidePanel, .endSession]
        }
    }
}
