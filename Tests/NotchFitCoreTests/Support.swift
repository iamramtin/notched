import Foundation
import NotchFitCore
import NotchedCore
import Testing

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The synthetic seed: a 368 × 64 px notch at x 1328, round lower corners of radius 20, no shoulder.
func syntheticSeed() throws -> Profile {
  let url = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json")
  let report = try validateProfile(bytes: [UInt8](try Data(contentsOf: url)))
  return try #require(report.profile)
}

/// A 3024 × 1964 panel's fit: the box, then corners and shoulder.
func fit(
  halfWidth: Double = 184, depth: Double = 64, corner: Double = 0, shoulder: Double = 0, panelWidth: Int = 3024
) -> HandFit {
  var f = HandFit(panelWidth: panelWidth, panelHeight: 1964, halfWidth: halfWidth, depth: depth)
  f.setCircularCorner(corner)
  f.setShoulder(shoulder)
  return f
}

let testKey = ProfileKey(
  modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41052)
let testFingerprint = Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)

/// What the seed's housing hides: exact coverage per pixel over a window of the panel.
struct Housing {
  let bounds = PixelRect(x: 1300, y: 0, width: 424, height: 90)
  let coverage: [Double]
  init() throws {
    coverage = rasterize(try syntheticSeed().polygon, bounds: bounds)
  }
  func covered(_ column: Int, _ row: Int) -> Double {
    guard column >= bounds.x, column < bounds.x + bounds.width, row >= 0, row < bounds.height else { return 0 }
    return coverage[row * bounds.width + (column - bounds.x)]
  }

  /// Dots the housing hides at least half of, within `rows`.
  func hiddenDots(_ fit: HandFit, rows: Range<Int> = 0..<90) -> Int {
    fit.dots.filter { rows.contains($0.row) && covered($0.column, $0.row) >= 0.5 }.count
  }

  /// Pixels inside the fit that the housing mostly leaves lit: grey in the drawings.
  func slack(_ fit: HandFit, rows: Range<Int> = 0..<90) -> Int {
    var n = 0
    for row in rows {
      for column in 1300..<1724 where fit.shape.containsPixel(column: column, row: row) && covered(column, row) < 0.5 {
        n += 1
      }
    }
    return n
  }
}
