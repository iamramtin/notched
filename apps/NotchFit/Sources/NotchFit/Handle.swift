// The contributor's handle, asked once and remembered, as Notched Measure does.
import AppKit
import Foundation
import NotchFitCore

enum HandleStore {
  static let key = "handle"

  static var stored: String? {
    UserDefaults.standard.string(forKey: key).flatMap { isValidHandle($0) ? $0 : nil }
  }

  static func remember(_ handle: String) { UserDefaults.standard.set(handle, forKey: key) }

  /// The remembered handle, or one the user types; nil when they decline.
  @MainActor
  static func resolve() -> String? {
    if let stored { return stored }
    let alert = NSAlert()
    alert.messageText = "Contributor handle"
    alert.informativeText =
      "A hand fit records who made it: a handle, never a real name or email. Letters, digits, - and _. Asked once."
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
    field.placeholderString = "handle"
    alert.accessoryView = field
    alert.addButton(withTitle: "Continue")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    NSApp.activate(ignoringOtherApps: true)
    while alert.runModal() == .alertFirstButtonReturn {
      let typed = field.stringValue.trimmingCharacters(in: .whitespaces)
      if isValidHandle(typed) {
        remember(typed)
        return typed
      }
      alert.informativeText = "That is not a handle. Use letters, digits, - and _, starting with a letter or digit."
    }
    return nil
  }
}
