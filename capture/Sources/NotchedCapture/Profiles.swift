// Profiles: the NotchAtlas profile for a display, from Notched's profile folder.
import Foundation
import NotchAtlasCore

public enum ProfileStore {
  /// `~/Library/Application Support/Notched/profiles`.
  public static func folder(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
    home.appendingPathComponent("Library/Application Support/Notched/profiles", isDirectory: true)
  }

  /// The best valid profile for `key` in `folder`: the most trusted, then the most recently measured. Files that are
  /// not valid profiles are skipped.
  public static func profile(for key: ProfileKey, in folder: URL) -> Profile? {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    var found: [Profile] = []
    for name in names.sorted() where name.hasSuffix(".json") {
      guard let data = FileManager.default.contents(atPath: folder.appendingPathComponent(name).path),
        let report = try? validateProfile(bytes: [UInt8](data)), report.ok, let p = report.profile, p.key == key
      else { continue }
      found.append(p)
    }
    return found.max {
      ($0.status, $0.measurements.map(\.date).max() ?? "") < ($1.status, $1.measurements.map(\.date).max() ?? "")
    }
  }
}
