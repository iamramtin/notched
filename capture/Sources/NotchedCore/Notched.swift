// NotchedCore: what Notched decides without touching the screen. Foundation only; builds on Linux.
import NotchAtlasCore

/// Module identity.
public enum Notched {
  /// The Notched version.
  public static let version = "0.0.0"
  /// The NotchAtlas core this was built against.
  public static let atlasVersion = NotchAtlas.version
}

/// What `status` and the menu list when `feedback.banner` is on but macOS doesn't allow Notched's notifications.
public let bannersRefusedWarning =
  "feedback.banner is on, but macOS doesn't allow notifications from Notched: turn on Allow notifications for Notched in System Settings > Notifications"

/// The app's problems, as the menu, its warnings alert, and `status` list them: the settings file's, the shortcuts',
/// and refused banners.
public func appWarnings(settings: [String], shortcuts: [String], bannersRefused: Bool) -> [String] {
  settings + shortcuts + (bannersRefused ? [bannersRefusedWarning] : [])
}
