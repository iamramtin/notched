// Notched: the menu bar app. A status item for now; capture, recording, hotkeys, and the socket come later.
import AppKit
import NotchedCapture
import NotchedCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  var statusItem: NSStatusItem?

  func applicationDidFinishLaunching(_ notification: Notification) {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Notched")
    item.button?.image?.isTemplate = true
    let menu = NSMenu()
    let version = NSMenuItem(title: "Notched \(Notched.version)", action: nil, keyEquivalent: "")
    version.isEnabled = false
    menu.addItem(version)
    menu.addItem(.separator())
    menu.addItem(NSMenuItem(title: "Quit Notched", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    item.menu = menu
    statusItem = item
  }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
