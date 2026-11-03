import Foundation
import NotchAtlasCore

/// A synthetic profile: a 368×64 px notch with round lower corners of radius 20 at the top of a 3024×1964 panel.
/// Not a measurement of any device.
func syntheticProfile(status: ProfileStatus = .seed, id: String = "synthetic-test") throws -> Profile {
  let mask = circleCornerMask(
    model: "Test1,1", panelWidth: 3024, panelHeight: 1964, rect: rect(1328, 0, 368, 64), radius: 20)
  let contour = try mask.staircase().map { ContourVertex(x: $0.x, y: $0.y, sigma: 0.25) }
  let authoritative = status.isAuthoritative
  return try Profile(
    id: id,
    key: ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227),
    fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2),
    contour: contour, status: status, scope: .model,
    error: authoritative ? ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3) : ProfileError(),
    measurements: [
      Measurement(
        method: authoritative ? .edgeIntegration : .rowMask, version: "0.0.0", date: "2026-11-03", contributor: "test")
    ],
    evidenceDigest: authoritative ? SHA256.hash(Array("evidence".utf8)).prefixed : nil
  ).sealed()
}

/// The repository's `atlas/` directory.
let atlasRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
