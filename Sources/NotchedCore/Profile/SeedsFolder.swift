// Where seeds live: `Application Support/Notched/seeds`, shared by Notched Measure, NotchFit, and `Notch.builtIn`.
// Releases up to 0.4 used `Application Support/Notched Measure/seeds`; `migrate` moves it once.
import Foundation

public enum SeedsFolder {
  /// The seeds folder under `applicationSupport`: `Notched/seeds`.
  public static func url(applicationSupport: URL) -> URL {
    applicationSupport.appendingPathComponent("Notched", isDirectory: true)
      .appendingPathComponent("seeds", isDirectory: true)
  }

  /// The folder releases up to 0.4 used: `Notched Measure/seeds`.
  public static func legacyURL(applicationSupport: URL) -> URL {
    applicationSupport.appendingPathComponent("Notched Measure", isDirectory: true)
      .appendingPathComponent("seeds", isDirectory: true)
  }

  /// Moves the legacy folder to the new place when only the legacy one exists, so seeds follow the rename once. A new
  /// folder that already exists is never overwritten, and the legacy one is then left where it is. Returns whether a
  /// move happened.
  @discardableResult
  public static func migrate(applicationSupport: URL) throws -> Bool {
    let fm = FileManager.default
    let old = legacyURL(applicationSupport: applicationSupport)
    let new = url(applicationSupport: applicationSupport)
    guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return false }
    try fm.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.moveItem(at: old, to: new)
    return true
  }
}
