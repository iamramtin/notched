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
  public static func fileName(for record: VisualCheck) -> String {
    "\(record.profileID).\(record.date).\(record.handle).check.json"
  }
}
