// NotchHalo: draws a ring of light around this Mac's notch, from its published profile, or around the rectangle macOS
// reports when there is none, and says which. A click or Esc quits.
//
//   swift run NotchHalo [--profiles DIR] [--allow-seed] [--verbose]
import AppKit
import Foundation
import NotchedCore
import NotchedDesign
import NotchedMac
import SwiftUI

/// A borderless window AppKit leaves where it is put, over the menu bar included, and that takes key presses.
final class HaloWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  /// The first click quits, even when it only activates the window.
  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown { NSApp.terminate(nil) }
    super.sendEvent(event)
  }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data(("NotchHalo: " + message + "\n").utf8))
  exit(1)
}

let arguments = CommandLine.arguments
let profiles = arguments.firstIndex(of: "--profiles").flatMap {
  $0 + 1 < arguments.count ? URL(fileURLWithPath: arguments[$0 + 1]) : nil
}
guard let notch = Notch.builtIn(extraProfiles: profiles, allowSeed: arguments.contains("--allow-seed")) else {
  fail("no built-in display with a notch is active")
}
let ring: DesignPath<PanelPixels>
do {
  ring = try notch.ring(6, 14)
} catch {
  fail("\(error)")
}
print(caption(notch))
if arguments.contains("--verbose") { print(describe(notch)) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let window = HaloWindow(
  contentRect: notch.screenRect(padding: haloPadding), styleMask: .borderless, backing: .buffered, defer: false)
window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
window.isOpaque = false
window.backgroundColor = .clear
window.hasShadow = false
window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
window.contentView = NSHostingView(
  rootView: HaloView(notch: notch, ring: ring).contentShape(Rectangle()).onTapGesture { app.terminate(nil) })
window.setFrame(notch.screenRect(padding: haloPadding), display: true)
NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
  if event.keyCode == 53 { app.terminate(nil) }  // Esc
  return event
}
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
app.run()
