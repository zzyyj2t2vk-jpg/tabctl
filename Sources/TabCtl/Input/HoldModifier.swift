import Carbon.HIToolbox
import CoreGraphics

/// The key that is held during a switch; Tab steps and releasing it commits.
///
/// Control is left out on purpose: browsers use Control+Tab for their own tabs,
/// and Control+arrow, needed while the panel is open, belongs to Mission Control.
///
/// The raw values are stored in the user's preferences, so they must not change.
enum HoldModifier: String, CaseIterable, Sendable {
    /// Replaces the system's own switcher; see `SystemSwitcher`.
    case command
    case option

    /// Carbon modifier mask, for `RegisterEventHotKey`.
    var carbon: UInt32 {
        switch self {
        case .command: UInt32(cmdKey)
        case .option: UInt32(optionKey)
        }
    }

    /// Core Graphics flag, for reading the live modifier state.
    var flags: CGEventFlags {
        switch self {
        case .command: .maskCommand
        case .option: .maskAlternate
        }
    }
}
