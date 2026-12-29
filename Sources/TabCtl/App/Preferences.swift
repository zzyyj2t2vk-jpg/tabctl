import Foundation

/// The user's choices, kept in the app's defaults. Values are read back on use,
/// so a missing or invalid entry simply falls back to the default.
@MainActor
final class Preferences {
    static let panelDelayRange: ClosedRange<TimeInterval> = 0...0.5

    private enum Key {
        static let holdModifier = "holdModifier"
        static let panelDelay = "panelDelay"
        static let usesGlass = "usesGlass"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var holdModifier: HoldModifier {
        get { defaults.string(forKey: Key.holdModifier).flatMap(HoldModifier.init) ?? .command }
        set { defaults.set(newValue.rawValue, forKey: Key.holdModifier) }
    }

    /// How long the trigger must be held before the panel appears, in seconds. A
    /// quicker tap switches straight to the previous window without drawing
    /// anything. At 0 the panel appears immediately.
    var panelDelay: TimeInterval {
        get {
            let stored = defaults.object(forKey: Key.panelDelay) as? Double ?? 0.1
            return min(max(stored, Self.panelDelayRange.lowerBound), Self.panelDelayRange.upperBound)
        }
        set { defaults.set(newValue, forKey: Key.panelDelay) }
    }

    /// Whether the panel is made of Liquid Glass, on the versions of macOS that
    /// have it.
    var usesGlass: Bool {
        get { defaults.object(forKey: Key.usesGlass) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.usesGlass) }
    }
}
