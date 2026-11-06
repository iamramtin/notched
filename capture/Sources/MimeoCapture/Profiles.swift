// Profiles: the Notched profile for a display, from Mimeo's profile folder.
import Foundation
import NotchedCore

public enum ProfileStore {
  /// `~/Library/Application Support/Mimeo/profiles`.
  public static func folder(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
    home.appendingPathComponent("Library/Application Support/Mimeo/profiles", isDirectory: true)
  }

  /// The best valid profile for `key` in `folder`: the most trusted, then the most recently measured. Files that are
  /// not valid profiles are skipped.
  public static func profile(for key: ProfileKey, in folder: URL) -> Profile? {
    mostTrusted(validProfiles(in: folder.path).filter { $0.key == key })
  }
}
