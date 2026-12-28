import Foundation

/// Compile-time settings. What the user can change is in `Preferences`.
enum Config {
    /// Upper bound for one accessibility IPC call. The system default is 6 s,
    /// which lets a single frozen app stall window tracking for all the others.
    static let accessibilityTimeout: Float = 1.0
}
