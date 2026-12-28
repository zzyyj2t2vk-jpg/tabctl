// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TabCtl",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure switching logic. No AppKit or Accessibility dependency, so it is
        // unit-testable without any system permission.
        .target(name: "TabCtlCore"),

        // The agent app: input, accessibility window model, switcher panel.
        .executableTarget(name: "TabCtl", dependencies: ["TabCtlCore"]),

        .testTarget(name: "TabCtlCoreTests", dependencies: ["TabCtlCore"]),
    ]
)
