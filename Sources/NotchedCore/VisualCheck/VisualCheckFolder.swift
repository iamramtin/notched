// Where visual-check records live: `Application Support/Notched/checks`, beside the seeds folder.
import Foundation

public enum VisualCheckFolder {
  /// The checks folder under `applicationSupport`: `Notched/checks`.
  public static func url(applicationSupport: URL) -> URL {
    applicationSupport.appendingPathComponent("Notched", isDirectory: true)
      .appendingPathComponent("checks", isDirectory: true)
  }

  /// The name of a record's file: `<profile-id>.<date>.<handle>.check.json`. Every part of it is a field the schema
  /// restricts to letters, digits, and a few separators, so the name holds no path.
  /// A later record of the same name takes a number before `.check.json`: `copy` 2 is `<...>.<handle>.2.check.json`.
  public static func fileName(for record: VisualCheck, copy: Int = 1) -> String {
    let number = copy > 1 ? ".\(copy)" : ""
    return "\(record.profileID).\(record.date).\(record.handle)\(number).check.json"
  }

  /// The file a record is saved to in `folder`: its own name, or with the first number (`.2`, `.3`, ...) that names no
  /// file there. A record is never written over an earlier one.
  public static func freeURL(for record: VisualCheck, in folder: URL) -> URL {
    var copy = 1
    while true {
      let url = folder.appendingPathComponent(fileName(for: record, copy: copy))
      if !FileManager.default.fileExists(atPath: url.path) { return url }
      copy += 1
    }
  }
}
