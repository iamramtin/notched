// The names of the files that hold a display's seed, one place for the tools that write them and the app that reads
// them.
import Foundation

/// The name of the file a display's seed of `kind` is kept in: `<model>-<width>x<height>.json` for a notch and
/// `<model>-<width>x<height>.hole.json` for a hole, so a hole fit never takes a notch seed's place. Nil for a
/// display with no cut-out, which has no seed.
public func seedFileName(_ key: ProfileKey, kind: CutoutKind) -> String? {
  let stem = "\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight)"
  switch kind {
  case .notch: return stem + ".json"
  case .hole: return stem + ".hole.json"
  case .noCutout: return nil
  }
}
