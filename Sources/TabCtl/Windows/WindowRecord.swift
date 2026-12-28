import AppKit

/// One switchable window as the UI sees it.
struct WindowRecord: Identifiable {
    let id: AXElement
    let pid: pid_t
    let appName: String
    /// The app's pre-rendered icon. `nil` for the instant between an app being
    /// discovered and its icon having been rendered.
    var icon: CGImage?
    var title: String
    var isMinimized: Bool
    /// A tab that is not the selected one of its window. See `AppObserver.checkWindows`.
    var isBackgroundTab = false

    /// Untitled windows fall back to the application name.
    var displayTitle: String {
        title.isEmpty ? appName : title
    }
}

/// What the accessibility queue reports to the main thread.
enum WindowChange: Sendable {
    case added(AXElement, pid: pid_t, title: String, isMinimized: Bool)
    case removed(AXElement)
    /// The focused window of `pid` changed. Whether that reorders the list
    /// depends on `pid` being the frontmost app, which the main thread decides.
    case focused(AXElement, pid: pid_t)
    case titleChanged(AXElement, title: String)
    case minimizedChanged(AXElement, isMinimized: Bool)
    case backgroundTabChanged(AXElement, isBackgroundTab: Bool)
}
