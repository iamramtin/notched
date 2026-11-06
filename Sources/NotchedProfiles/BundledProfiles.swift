// NotchedProfiles: the published profiles, shipped as a resource of this module. Foundation only; builds on Linux.
import Foundation
import NotchedCore

/// The profiles published with Notched, from the module's `Profiles` folder. Each is measured or better and valid;
/// the tests check every file, so a file that fails validation never ships, and at run time one would be skipped.
public enum BundledProfiles {
  /// The folder of published profiles inside the module's resource bundle.
  public static var directory: URL? { Bundle.module.url(forResource: "Profiles", withExtension: nil) }

  /// Every published profile, in file name order. Read once, on first use.
  public static let all: [Profile] = directory.map { validProfiles(in: $0.path) } ?? []

  /// The published profile for the display with `key`: the most trusted, then the most recently measured; nil when
  /// none is published for it.
  public static func profile(for key: ProfileKey) -> Profile? { mostTrusted(all, for: key) }
}
