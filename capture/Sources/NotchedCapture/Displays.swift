// NotchedCapture: capture with ScreenCaptureKit, and the notch copy drawn after capture. macOS only.
//
// Displays: which display a capture is of, and which settings sections apply to it.
import AppKit
import NotchAtlasCore
import NotchAtlasMac
import NotchedCore

/// Module identity.
public enum NotchedCapture {
  /// The core this was built against.
  public static let coreVersion = Notched.version
}

extension DisplayFacts {
  /// The [display."…"] sections that apply, most general first: builtin, the display's key, its id.
  public var settingsSections: [String] {
    (isBuiltIn ? ["builtin"] : []) + [displayKey, String(displayID)]
  }

  /// The display's model and panel, such as `Mac17,2-3024x1964`.
  public var displayKey: String { "\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight)" }

  /// The current mode's framebuffer size.
  public var mode: DisplayMode { DisplayMode(width: geometry.framebufferWidth, height: geometry.framebufferHeight) }

  /// The display's frame in AppKit's global coordinates.
  public var globalFrame: CGRect {
    CGRect(
      x: geometry.globalOrigin.x, y: geometry.globalOrigin.y, width: geometry.pointWidth, height: geometry.pointHeight)
  }

  /// A short name for file names: `built-in`, or the display's name.
  public var fileLabel: String { isBuiltIn ? "built-in" : name }
}

/// The display a capture is of: `main`, `pointer` (the display under `pointer`, in global coordinates), or a display
/// id; nil when no such display is active. The main display when the pointer is on none.
public func chooseDisplay(_ setting: String, among displays: [DisplayFacts], pointer: CGPoint) -> DisplayFacts? {
  switch setting {
  case "main": return displays.first(where: \.isMain) ?? displays.first
  case "pointer":
    return displays.first { $0.globalFrame.contains(pointer) } ?? displays.first(where: \.isMain) ?? displays.first
  default:
    guard let id = UInt32(setting) else { return nil }
    return displays.first { $0.displayID == id }
  }
}
