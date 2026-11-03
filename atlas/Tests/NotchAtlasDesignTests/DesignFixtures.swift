// Synthetic contours for the design tests. None is a measurement of any device.
import Foundation
import NotchAtlasCore
import NotchAtlasDesign

enum Shapes {
  static let key = ProfileKey(
    modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 0, displayProduct: 0)

  /// 368×64 px at x 1328, circular lower corners of radius 20, shoulders of radius 8.
  static let shouldered = notchOutline(x: 1328, width: 368, height: 64, radius: 20, shoulder: 8)
  /// Circular left corner of radius 20, superellipse right corner (n 4) of radius 24, shoulders of radius 6.
  static let asymmetric = notchOutline(
    x: 1328, width: 368, height: 64, radius: 20, rightRadius: 24, rightExponent: 4, shoulder: 6)
  /// A seed as the probe would start it: the reported rectangle with corners of radius 16, traced through rows.
  static let rows: [Point<PanelPixels>] = try! probeStart(
    reported: PixelRect(x: 1328, y: 0, width: 368, height: 64), model: "Test1,1", panelWidth: 3024, panelHeight: 1964,
    radius: 16
  ).rowContour().contour
  /// `shouldered` with each vertex more than 1 px below the top edge moved along its normal by Gaussian noise of
  /// 0.05 px.
  static let noisy: [Point<PanelPixels>] = {
    var rng = SplitMix64(seed: 7)
    let p = shouldered
    return p.indices.map { i in
      let a = p[(i + p.count - 1) % p.count]
      let b = p[(i + 1) % p.count]
      guard p[i].y > 1 else { return p[i] }
      let n = Vector<PanelPixels>(dx: b.y - a.y, dy: -(b.x - a.x)).unit
      return p[i] + n * (0.05 * rng.gaussian())
    }
  }()

  /// The repository's synthetic seed vector: a staircase of whole-pixel rows with exactly axis-aligned steps.
  static let staircase: [Point<PanelPixels>] = {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("vectors/profile-synthetic-seed.json")
    let bytes = [UInt8](FileManager.default.contents(atPath: url.path)!)
    return try! validateProfile(bytes: bytes).profile!.polygon
  }()

  static func profile(_ contour: [Point<PanelPixels>], status: ProfileStatus = .seed, id: String = "design-test")
    throws -> Profile
  {
    try Profile(
      id: id, key: key, fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2),
      contour: contour.map { ContourVertex(x: $0.x, y: $0.y, sigma: 0.1) }, status: status, scope: .model
    ).sealed()
  }

  static func contour(_ c: [Point<PanelPixels>]) throws -> NotchContour { try NotchContour(profile: profile(c)) }

  static let all: [(String, [Point<PanelPixels>])] = [
    ("shouldered", shouldered), ("asymmetric", asymmetric), ("rows", rows), ("noisy", noisy), ("staircase", staircase),
  ]
}
