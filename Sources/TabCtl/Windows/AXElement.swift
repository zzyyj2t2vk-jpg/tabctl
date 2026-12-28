import ApplicationServices
import Foundation

enum AX {
    /// Serial queue for every accessibility call made while tracking windows.
    static let queue = DispatchQueue(label: "dev.tabctl.accessibility", qos: .userInitiated)
}

/// A handle to an accessibility element: an application or one of its windows.
///
/// Every read or action is a synchronous IPC round-trip into the target app and
/// blocks until that app answers or the call times out, so none of it may run
/// on the main thread.
///
/// `@unchecked Sendable`: `AXUIElement` is an immutable Core Foundation handle
/// and the accessibility API may be called from any thread.
struct AXElement: Hashable, @unchecked Sendable {
    let ref: AXUIElement

    init(_ ref: AXUIElement) {
        self.ref = ref
    }

    static func application(pid: pid_t) -> AXElement {
        AXElement(AXUIElementCreateApplication(pid))
    }

    /// Caps how long any accessibility call from this process may block.
    static func setGlobalMessagingTimeout(_ seconds: Float) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds)
    }

    // Two handles to the same UI element are equal, including a handle delivered
    // with the "destroyed" notification for an element tracked earlier.
    static func == (lhs: AXElement, rhs: AXElement) -> Bool {
        CFEqual(lhs.ref, rhs.ref)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(CFHash(ref))
    }

    // MARK: Reading

    func value(_ attribute: String) -> (error: AXError, value: CFTypeRef?) {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(ref, attribute as CFString, &value)
        return (error, value)
    }

    func string(_ attribute: String) -> String? {
        value(attribute).value as? String
    }

    func bool(_ attribute: String) -> Bool? {
        value(attribute).value as? Bool
    }

    func element(_ attribute: String) -> AXElement? {
        guard let value = value(attribute).value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return AXElement(unsafeDowncast(value, to: AXUIElement.self))
    }

    func elements(_ attribute: String) -> (error: AXError, elements: [AXElement]) {
        let (error, value) = value(attribute)
        let handles = (value as? [AXUIElement]) ?? []
        return (error, handles.map { AXElement($0) })
    }

    // MARK: Acting

    @discardableResult
    func perform(_ action: String) -> AXError {
        AXUIElementPerformAction(ref, action as CFString)
    }

    @discardableResult
    func set(_ attribute: String, to value: Bool) -> AXError {
        AXUIElementSetAttributeValue(ref, attribute as CFString, value ? kCFBooleanTrue : kCFBooleanFalse)
    }
}
