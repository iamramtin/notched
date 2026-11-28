// NotchedProfiles: the published profiles, shipped as a resource of this module. Foundation only; builds on Linux.
import Foundation
import NotchedCore

/// The profiles published with Notched, from the `Profiles` folder of the module's resource bundle. Each is measured
/// or better and valid; the tests check every file, so a file that fails validation never ships, and at run time one
/// would be skipped.
///
/// The resource bundle is `Notched_NotchedProfiles.bundle` (`Notched_NotchedProfiles.resources` on Linux). Xcode and
/// `swift build` put it where it is found; an app packaged by its own script must copy it from the build products into
/// `Contents/Resources`. When it is missing, `directory` is nil and `all` is empty: nothing traps.
public enum BundledProfiles {
  /// The resource bundle's file name, as SwiftPM names it.
  #if os(Linux)
    public static let bundleName = "Notched_NotchedProfiles.resources"
  #else
    public static let bundleName = "Notched_NotchedProfiles.bundle"
  #endif

  /// The folders searched for the resource bundle, in order: the main bundle's resources and its own folder, the
  /// executable's folder, and the folders around the code of this module (a test bundle, a framework, or the build
  /// products).
  public static var candidates: [URL] {
    let own = Bundle(for: Marker.self)
    let urls = [
      Bundle.main.resourceURL, Bundle.main.bundleURL, Bundle.main.executableURL?.deletingLastPathComponent(),
      own.resourceURL, own.bundleURL, own.bundleURL.deletingLastPathComponent(),
    ]
    var seen = Set<String>()
    return urls.compactMap { $0?.standardizedFileURL }.filter { seen.insert($0.path).inserted }
  }

  /// The `Profiles` folder of the first resource bundle among `folders`; nil when none holds one.
  public static func directory(searching folders: [URL]) -> URL? { folder(named: "Profiles", searching: folders) }

  /// The folder `name` of the first resource bundle among `folders` that holds one; nil when none does. The profiles
  /// and the model catalogue are two folders of one bundle.
  static func folder(named name: String, searching folders: [URL]) -> URL? {
    for folder in folders {
      let url = folder.appendingPathComponent(bundleName)
      guard FileManager.default.fileExists(atPath: url.path), let bundle = Bundle(url: url),
        let found = bundle.url(forResource: name, withExtension: nil)
      else { continue }
      return found
    }
    return nil
  }

  /// The valid profiles in the resource bundle found among `folders`, in file name order; empty when there is none.
  public static func profiles(searching folders: [URL]) -> [Profile] {
    directory(searching: folders).map { validProfiles(in: $0.path) } ?? []
  }

  /// The folder of published profiles inside the module's resource bundle; nil when the bundle is not found.
  public static let directory: URL? = directory(searching: candidates)

  /// Every published profile, in file name order; empty when the resource bundle is not found. Read once, on first
  /// use.
  public static let all: [Profile] = directory.map { validProfiles(in: $0.path) } ?? []

  /// The published profile for the display with `key`: the most trusted, then the most recently measured; nil when
  /// none is published for it.
  public static func profile(for key: ProfileKey) -> Profile? { mostTrusted(all, for: key) }

  private final class Marker {}
}
