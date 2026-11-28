// NotchedProfiles: the model catalogue published with the profiles, shipped as a resource of this module. Foundation
// only; builds on Linux.
import Foundation
import NotchedCore

/// The model catalogue published with Notched: `Catalogue/models.json` in the module's resource bundle, the bundle
/// `BundledProfiles` documents. The tests check the file, so one that fails validation never ships; at run time an
/// invalid or missing one is nil, and nothing traps.
public enum BundledCatalogue {
  /// The file name inside the `Catalogue` folder.
  public static let fileName = "models.json"

  /// The `Catalogue` folder of the first resource bundle among `folders`; nil when none holds one.
  public static func directory(searching folders: [URL]) -> URL? {
    BundledProfiles.folder(named: "Catalogue", searching: folders)
  }

  /// The bytes of `models.json` in the resource bundle found among `folders`; nil when there is none.
  public static func bytes(searching folders: [URL]) -> [UInt8]? {
    directory(searching: folders).flatMap {
      FileManager.default.contents(atPath: $0.appendingPathComponent(fileName).path).map { [UInt8]($0) }
    }
  }

  /// The bytes of the published catalogue; nil when the resource bundle is not found. Read once, on first use.
  public static let bytes: [UInt8]? = bytes(searching: BundledProfiles.candidates)

  /// The published catalogue; nil when the resource bundle is not found or the file is not a valid catalogue. Read
  /// once, on first use.
  public static let catalogue: ModelCatalogue? = bytes.flatMap {
    try? modelCatalogue(bytes: $0, named: fileName)
  }
}
