// NotchedProfiles: the model catalogue published with the profiles, compiled into this module (and also shipped as a
// resource). Foundation only; builds on Linux.
import Foundation
import NotchedCore

/// The model catalogue published with Notched, compiled into the library from `Catalogue/models.json` by
/// `scripts/embed-profiles.sh`; the resource bundle `BundledProfiles` documents holds the same file. The tests check
/// the copy against the file and validate it, so one that fails validation never ships.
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

  /// The bytes of the published catalogue, from the compiled-in copy. Never nil; optional for compatibility.
  public static let bytes: [UInt8]? = Array((embeddedCatalogueText + "\n").utf8)

  /// The published catalogue; nil only when the compiled-in copy is not a valid catalogue. Decoded once, on first
  /// use.
  public static let catalogue: ModelCatalogue? = bytes.flatMap {
    try? modelCatalogue(bytes: $0, named: fileName)
  }
}
