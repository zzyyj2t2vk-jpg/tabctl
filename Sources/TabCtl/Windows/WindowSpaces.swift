import ApplicationServices
import Foundation

/// Tells on how many Spaces a window is. A tab in the background is on none.
///
/// There is no public API for this. As in `SystemSwitcher`, the undocumented calls
/// are looked up at run time, so if a macOS update removes them the answer is `nil`
/// and nothing else breaks.
enum WindowSpaces {
    private typealias ConnectionID = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias GetWindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    private static let connectionID = lookUp("CGSMainConnectionID", as: ConnectionID.self)
    private static let copySpaces = lookUp("CGSCopySpacesForWindows", as: CopySpaces.self)
    private static let getWindowID = lookUp("_AXUIElementGetWindow", as: GetWindowID.self)

    /// Current, other, and full-screen Spaces alike.
    private static let allSpaces: Int32 = 7

    static func count(for window: AXElement) -> Int? {
        guard let connectionID, let copySpaces, let getWindowID else { return nil }
        var id: CGWindowID = 0
        guard getWindowID(window.ref, &id) == .success,
              let spaces = copySpaces(connectionID(), allSpaces, [id] as CFArray)
        else { return nil }
        return CFArrayGetCount(spaces.takeRetainedValue())
    }

    private static func lookUp<Function>(_ name: String, as _: Function.Type) -> Function? {
        let anyImage = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        return dlsym(anyImage, name).map { unsafeBitCast($0, to: Function.self) }
    }
}
