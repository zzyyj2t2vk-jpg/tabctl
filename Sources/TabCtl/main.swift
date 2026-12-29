import AppKit

SystemSwitcher.runGuardIfRequested()

// `LSUIElement` in Info.plist keeps the bundled app out of the Dock. Setting
// the activation policy as well gives the bare executable the same behaviour.
let application = NSApplication.shared
application.setActivationPolicy(.accessory)

#if DEBUG
PreviewRenderer.runIfRequested()
PanelCapture.runIfRequested()
#endif

let delegate = AppDelegate()
application.delegate = delegate
application.run()
