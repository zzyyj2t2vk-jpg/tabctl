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
        /// Move the selection to the row below or above, without wrapping.
        case stepRow(Direction, columns: Int)
        /// The pointer moved onto this entry of the visible panel.
        case point(Int)
        /// This entry of the visible panel was clicked: commit it right away.
        case pick(Int)
        /// Start typing to narrow the list down. From here on the panel stays open
        /// without the modifier being held.
        case search
        /// Commit the selection of a search.
        case confirm
        /// The list changed under the session: a window closed or the search text
        /// was edited. `selection` is where the selected entry is now.
        case listChanged(itemCount: Int, selection: Int)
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
        /// Show the search field and give it the keyboard.
        case beginSearch
        /// Redraw the visible panel from the current list and selection.
        case reload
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
        /// The panel is on screen with the search field. Only this phase can have
        /// an empty list.
        case searching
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
            guard itemCount > 0 else { return [] }
            let delta = direction == .forward ? 1 : -1
            selection = (selection + delta + itemCount) % itemCount
            return [.select(selection)]

        case (_, .stepRow(let direction, let columns)):
            guard columns > 0, itemCount > 0 else { return [] }
            let target: Int
            switch direction {
            case .backward:
                target = selection - columns
            case .forward:
                // From above the end of a short last row, go to its last entry.
                let isLastRow = selection / columns == (itemCount - 1) / columns
                target = isLastRow ? selection : min(selection + columns, itemCount - 1)
            }
            guard target >= 0, target != selection else { return [] }
            selection = target
            return [.select(target)]

        case (_, .listChanged(let count, let index)):
            itemCount = count
            selection = max(0, min(index, count - 1))
            guard count > 0 || phase == .searching else {
                defer { phase = .idle }
                return phase == .visible ? [.hidePanel, .endSession] : [.endSession]
            }
            return phase == .armed ? [] : [.reload]

        case (.armed, .search):
            phase = .searching
            return [.showPanel, .beginSearch]

        case (.visible, .search):
            phase = .searching
            return [.beginSearch]

        case (.searching, .confirm):
            guard itemCount > 0 else { return [] }
            phase = .idle
            return [.hidePanel, .focus(selection), .endSession]

        case (.armed, .confirm), (.visible, .confirm), (.searching, .search),
             (.searching, .modifierReleased), (.searching, .showDelayElapsed):
            return []

        case (.visible, .point(let index)), (.searching, .point(let index)):
            guard index != selection, (0..<itemCount).contains(index) else { return [] }
            selection = index
            return [.select(index)]

        case (.visible, .pick(let index)), (.searching, .pick(let index)):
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

        case (.visible, .cancel), (.searching, .cancel):
            phase = .idle
            return [.hidePanel, .endSession]
        }
    }
}
