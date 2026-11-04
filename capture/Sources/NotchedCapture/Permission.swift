// Screen Recording permission: checked without asking, and asked for only when a capture needs it.
import AppKit
import CoreGraphics

public enum ScreenRecording {
  /// Whether Notched may capture the screen. Asks nothing.
  public static var allowed: Bool { CGPreflightScreenCaptureAccess() }

  /// The Screen Recording pane of System Settings.
  public static let settingsURL = URL(
    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

  /// Asks macOS for access (the first time, macOS shows its own prompt) and opens the Settings pane.
  @MainActor
  public static func request() {
    if !CGRequestScreenCaptureAccess() { NSWorkspace.shared.open(settingsURL) }
  }
}
