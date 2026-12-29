import AppKit

/// Turns the system's own Cmd+Tab switcher off while TabCtl takes its place.
///
/// There is no public API for this. The calls below are undocumented, so they
/// are looked up at run time: if a macOS update removes them, `suspend` returns
/// false and the app falls back to another shortcut instead of failing to launch.
///
/// The setting lives in the window server and outlives the process that changed
/// it, so a crash would leave the user without any Cmd+Tab. A guard process (this
/// same executable) therefore waits for the app to be gone, for whatever reason,
/// and turns the system switcher back on. It sleeps in `read` the whole time.
@MainActor
enum SystemSwitcher {
    private static let guardFlag = "--system-switcher-guard"

    /// The system's ids for Cmd+Tab and Cmd+Shift+Tab.
    private static let hotKeys: [Int32] = [1, 2]

    /// The guard sees this close when this process ends. Never closed before that.
    private static var guardPipe: Pipe?

    // MARK: App

    /// Returns whether Cmd+Tab is free for the app to register.
    static func suspend() -> Bool {
        guard let api = API(), startGuard() else { return false }
        for key in hotKeys { api.set(key, false) }
        guard hotKeys.allSatisfy({ !api.isEnabled($0) }) else {
            resume()
            return false
        }
        return true
    }

    /// Gives Cmd+Tab back to the system. The guard keeps waiting: if it were to do
    /// this instead, it could still be at it when `suspend` is next called.
    static func resume() {
        guard guardPipe != nil, let api = API() else { return }  // Never suspended.
        for key in hotKeys { api.set(key, true) }
    }

    /// Quits the app and has the guard open it again. The guard is the one to do so
    /// because the order matters: it first gives Cmd+Tab back to the system, and
    /// only then may a new instance claim it.
    static func relaunchApp() {
        guard Bundle.main.bundleURL.pathExtension == "app", startGuard(), let guardPipe else { return }
        do {
            try guardPipe.fileHandleForWriting.write(contentsOf: Data([1]))
        } catch {
            Log.app.error("The app cannot be relaunched: \(error)")
            return
        }
        NSApp.terminate(nil)
    }

    private static func startGuard() -> Bool {
        guard guardPipe == nil else { return true }
        let pipe = Pipe()
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [guardFlag]
        process.standardInput = pipe
        do {
            try process.run()
        } catch {
            Log.input.error("The system switcher guard did not start: \(error)")
            return false
        }
        guardPipe = pipe
        return true
    }

    // MARK: Guard process

    /// Turns this process into the guard if it was launched as one, in which case
    /// it never returns. Call first thing in `main`, before any app setup.
    static func runGuardIfRequested() {
        guard CommandLine.arguments.contains(guardFlag) else { return }

        // Outlive whatever ends the app: leave its process group, and ignore
        // signals that are sent to every process of this name.
        setsid()
        for signalNumber in [SIGTERM, SIGINT, SIGHUP] { signal(signalNumber, SIG_IGN) }

        // This ends once the pipe has closed. A byte before that is a request to
        // open the app again.
        var byte: UInt8 = 0
        var shouldRelaunch = false
        while true {
            let count = read(STDIN_FILENO, &byte, 1)
            if count == 1 { shouldRelaunch = true }
            if count == 0 || (count < 0 && errno != EINTR) { break }
        }

        if let api = API() {
            for key in hotKeys { api.set(key, true) }
        }
        if shouldRelaunch {
            // A new instance in the background, even if the old one still counts as
            // running for a moment.
            let open = try? Process.run(
                URL(fileURLWithPath: "/usr/bin/open"), arguments: ["-n", "-g", Bundle.main.bundlePath]
            )
            open?.waitUntilExit()
        }
        exit(0)
    }

    // MARK: Undocumented calls

    private struct API {
        private let setEnabled: @convention(c) (Int32, Bool) -> Int32
        private let getEnabled: @convention(c) (Int32) -> Bool

        init?() {
            let anyImage = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
            guard let set = dlsym(anyImage, "CGSSetSymbolicHotKeyEnabled"),
                  let get = dlsym(anyImage, "CGSIsSymbolicHotKeyEnabled")
            else { return nil }
            setEnabled = unsafeBitCast(set, to: (@convention(c) (Int32, Bool) -> Int32).self)
            getEnabled = unsafeBitCast(get, to: (@convention(c) (Int32) -> Bool).self)
        }

        func set(_ hotKey: Int32, _ enabled: Bool) { _ = setEnabled(hotKey, enabled) }
        func isEnabled(_ hotKey: Int32) -> Bool { getEnabled(hotKey) }
    }
}
