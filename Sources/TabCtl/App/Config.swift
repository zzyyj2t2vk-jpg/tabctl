import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Compile-time settings. These become user preferences once a settings UI exists.
enum Config {
    /// The modifier that is held during a switch; releasing it commits.
    ///
    /// Command cannot be used here: Cmd+Tab belongs to the system switcher and
    /// taking it over needs a private API.
    static let holdModifier = HoldModifier.option

    /// How long the trigger must be held before the panel appears. A quicker tap
    /// switches straight to the previous window without drawing anything.
    /// Set to 0 to show the panel immediately.
    static let panelShowDelay: TimeInterval = 0.1

    /// Upper bound for one accessibility IPC call. The system default is 6 s,
    /// which lets a single frozen app stall window tracking for all the others.
    static let accessibilityTimeout: Float = 1.0
}

struct HoldModifier: Sendable {
    /// Carbon modifier mask, for `RegisterEventHotKey`.
    let carbon: UInt32
    /// Core Graphics flag, for reading the live modifier state.
    let flags: CGEventFlags

    static let option = HoldModifier(carbon: UInt32(optionKey), flags: .maskAlternate)
}
