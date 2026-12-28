import Foundation
import os

enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "dev.tabctl.TabCtl"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let input = Logger(subsystem: subsystem, category: "input")
    static let windows = Logger(subsystem: subsystem, category: "windows")

    /// Intervals recorded here show up in Instruments' Points of Interest track.
    static let signposter = OSSignposter(subsystem: subsystem, category: .pointsOfInterest)
}
