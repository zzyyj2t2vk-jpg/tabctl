import Testing
@testable import TabCtlCore

// Calls to the mutating `handle(_:)` are bound to a local before `#expect`: the
// macro captures its operands immutably, so a mutating call written inside it
// does not compile.
@Suite struct SwitcherMachineTests {
    /// Events that only mean something while a session is running.
    static let sessionEvents: [SwitcherMachine.Event] = [
        .step(.forward),
        .step(.backward),
        .point(0),
        .pick(0),
        .showDelayElapsed,
        .modifierReleased,
        .cancel,
    ]

    /// A machine with a running session over `count` items, selection on entry 1.
    private func started(count: Int = 3) -> SwitcherMachine {
        var machine = SwitcherMachine()
        _ = machine.handle(.trigger(.forward, itemCount: count, frontIsCurrent: true))
        return machine
    }

    // MARK: Starting a session

    @Test func triggerStartsSessionOnThePreviousWindow() {
        var machine = SwitcherMachine()
        let effects = machine.handle(.trigger(.forward, itemCount: 3, frontIsCurrent: true))
        #expect(effects == [.beginSession, .select(1)])
        #expect(machine.phase == .armed)
        #expect(machine.isActive)
    }

    @Test func triggerSelectsFrontEntryWhenItIsNotTheCurrentWindow() {
        // E.g. the desktop is focused: entry 0 is already the window to go back to.
        var machine = SwitcherMachine()
        let effects = machine.handle(.trigger(.forward, itemCount: 3, frontIsCurrent: false))
        #expect(effects == [.beginSession, .select(0)])
    }

    @Test func triggerWithASingleWindowSelectsIt() {
        var machine = SwitcherMachine()
        let effects = machine.handle(.trigger(.forward, itemCount: 1, frontIsCurrent: true))
        #expect(effects == [.beginSession, .select(0)])
    }

    @Test func backwardTriggerStartsOnTheLastEntry() {
        var machine = SwitcherMachine()
        let effects = machine.handle(.trigger(.backward, itemCount: 4, frontIsCurrent: true))
        #expect(effects == [.beginSession, .select(3)])
    }

    @Test func triggerWithNoWindowsDoesNothing() {
        var machine = SwitcherMachine()
        let effects = machine.handle(.trigger(.forward, itemCount: 0, frontIsCurrent: false))
        #expect(effects.isEmpty)
        #expect(machine.phase == .idle)
    }

    // MARK: Committing

    @Test func quickTapSwitchesWithoutShowingThePanel() {
        var machine = started()
        let effects = machine.handle(.modifierReleased)
        #expect(effects == [.focus(1), .endSession])
        #expect(machine.phase == .idle)
    }

    @Test func releaseAfterTheDelayHidesThePanelThenSwitches() {
        var machine = started()
        let shown = machine.handle(.showDelayElapsed)
        #expect(shown == [.showPanel])
        #expect(machine.phase == .visible)
        let committed = machine.handle(.modifierReleased)
        #expect(committed == [.hidePanel, .focus(1), .endSession])
        #expect(machine.phase == .idle)
    }

    // MARK: Moving the selection

    @Test func steppingWrapsAroundInBothDirections() {
        var machine = started(count: 3)
        var selections: [Int] = []
        for direction in [SwitcherMachine.Direction.forward, .forward, .backward, .backward] {
            _ = machine.handle(.step(direction))
            selections.append(machine.selection)
        }
        #expect(selections == [2, 0, 2, 1])
    }

    @Test func stepReportsTheNewSelection() {
        var machine = started(count: 3)
        let effects = machine.handle(.step(.forward))
        #expect(effects == [.select(2)])
    }

    @Test func triggerDuringASessionStepsAndIgnoresItsSnapshotValues() {
        var machine = started(count: 3)
        let effects = machine.handle(.trigger(.forward, itemCount: 99, frontIsCurrent: false))
        #expect(effects == [.select(2)])
        #expect(machine.itemCount == 3)
    }

    @Test func steppedSelectionIsTheOneCommitted() {
        var machine = started(count: 4)
        _ = machine.handle(.step(.forward))
        _ = machine.handle(.step(.forward))
        let effects = machine.handle(.modifierReleased)
        #expect(effects == [.focus(3), .endSession])
    }

    // MARK: Cancelling

    @Test func pointingMovesTheSelection() {
        var machine = started()
        _ = machine.handle(.showDelayElapsed)
        let effects = machine.handle(.point(2))
        #expect(effects == [.select(2)])
        let repeated = machine.handle(.point(2))
        #expect(repeated.isEmpty)
        let released = machine.handle(.modifierReleased)
        #expect(released == [.hidePanel, .focus(2), .endSession])
    }

    @Test func steppingContinuesFromThePointedEntry() {
        var machine = started()
        _ = machine.handle(.showDelayElapsed)
        _ = machine.handle(.point(2))
        let effects = machine.handle(.step(.forward))
        #expect(effects == [.select(0)])
    }

    @Test func pickingCommitsWithoutWaitingForTheRelease() {
        var machine = started()
        _ = machine.handle(.showDelayElapsed)
        let effects = machine.handle(.pick(0))
        #expect(effects == [.hidePanel, .focus(0), .endSession])
        let released = machine.handle(.modifierReleased)
        #expect(released.isEmpty)
    }

    @Test func pointerIsIgnoredWithoutAPanelOrOutsideTheList() {
        var machine = started()
        let early = machine.handle(.point(2)) + machine.handle(.pick(2))
        #expect(early.isEmpty)
        #expect(machine.selection == 1)
        _ = machine.handle(.showDelayElapsed)
        let outside = machine.handle(.point(3)) + machine.handle(.pick(-1))
        #expect(outside.isEmpty)
        #expect(machine.phase == .visible)
    }

    @Test func cancelBeforeThePanelShowsOnlyEndsTheSession() {
        var machine = started()
        let effects = machine.handle(.cancel)
        #expect(effects == [.endSession])
        #expect(machine.phase == .idle)
    }

    @Test func cancelWhileVisibleHidesWithoutFocusing() {
        var machine = started()
        _ = machine.handle(.showDelayElapsed)
        let effects = machine.handle(.cancel)
        #expect(effects == [.hidePanel, .endSession])
        #expect(machine.phase == .idle)
    }

    // MARK: Stray events

    @Test(arguments: SwitcherMachineTests.sessionEvents)
    func idleMachineIgnoresSessionEvents(event: SwitcherMachine.Event) {
        // A show timer or key repeat that fires after the session ended must not
        // reopen the panel or switch windows.
        var machine = SwitcherMachine()
        let effects = machine.handle(event)
        #expect(effects.isEmpty)
        #expect(machine.phase == .idle)
    }

    @Test func secondShowDelayIsIgnored() {
        var machine = started()
        _ = machine.handle(.showDelayElapsed)
        let effects = machine.handle(.showDelayElapsed)
        #expect(effects.isEmpty)
        #expect(machine.phase == .visible)
    }

    @Test func aNewSessionStartsCleanAfterTheLastOneEnded() {
        var machine = started(count: 5)
        _ = machine.handle(.step(.forward))
        _ = machine.handle(.modifierReleased)
        let effects = machine.handle(.trigger(.forward, itemCount: 2, frontIsCurrent: true))
        #expect(effects == [.beginSession, .select(1)])
        #expect(machine.itemCount == 2)
    }
}
