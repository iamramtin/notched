import Foundation
import NotchedCore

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

/// A synthetic hole: a circle of radius 12 px centred at (1512, 40) on a 3024×1964 panel, clockwise, about 0.2 px
/// between vertices, in schema 0.4 with a stated panel construction. Not a measurement of any device.
func syntheticHoleProfile(id: String = "synthetic-hole") throws -> Profile {
  let count = 384
  let contour = (0..<count).map { i -> ContourVertex in
    let t = 2 * Double.pi * Double(i) / Double(count)
    return ContourVertex(x: 1512 + 12 * cos(t), y: 40 + 12 * sin(t), sigma: 0.25)
  }
  return try Profile(
    schema: Profile.cutoutSchemaVersion, id: id,
    key: ProfileKey(
      modelIdentifier: "Test2,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41228),
    fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
    contour: contour, status: .seed, scope: .model,
    measurements: [Measurement(method: .probe, version: "0.0.0", date: "2026-11-03", contributor: "test")],
    cutout: .hole(.interior),
    panel: PanelConstruction(
      technology: .oled, subpixelLayout: PanelSubpixelLayout(name: "rgb-stripe", verification: .none))
  ).sealed()
}

/// A synthetic display with no cut-out: no contour, one `reported` measurement, a panel whose layout was checked
/// against a photo (the digest of a made-up string, no photo exists). Not a measurement of any device.
func syntheticNoneProfile(id: String = "synthetic-none") throws -> Profile {
  try Profile(
    schema: Profile.cutoutSchemaVersion, id: id,
    key: ProfileKey(
      modelIdentifier: "Test3,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41229),
    fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
    contour: [], status: .reported, scope: .model,
    measurements: [Measurement(method: .reported, version: "0.0.0", date: "2026-11-03", contributor: "test")],
    cutout: Cutout.noOpening,
    panel: PanelConstruction(
      technology: .lcd,
      subpixelLayout: PanelSubpixelLayout(
        name: "rgb-stripe", verification: .photo(digest: SHA256.hash(Array("synthetic photo".utf8)).prefixed)))
  ).sealed()
}

/// A synthetic notch seed in schema 0.5 with four hand-fit corners: a circular pair on top (radius 40 px) and a
/// superellipse pair below (radius 56 px, exponent 4). Not a measurement of any device.
func syntheticCornersProfile(id: String = "synthetic-corners") throws -> Profile {
  let notch = try syntheticProfile()
  return try Profile(
    id: id,
    key: ProfileKey(
      modelIdentifier: "Test4,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41230),
    fingerprint: notch.fingerprint, contour: notch.contour, status: .seed, scope: .model,
    measurements: [Measurement(method: .handFit, version: "0.0.0", date: "2026-11-03", contributor: "test")],
    panel: PanelConstruction(
      technology: .oled, subpixelLayout: PanelSubpixelLayout(name: "rgb-stripe", verification: .none),
      corners: PanelCorners(
        topLeft: .circular(radius: 40), topRight: .circular(radius: 40),
        bottomLeft: .superellipse(radius: 56, exponent: 4), bottomRight: .superellipse(radius: 56, exponent: 4)))
  ).sealed()
}

/// A synthetic notchless display in schema 0.5: no contour, one `reported` measurement, four circular corners of
/// radius 40 px. Not a measurement of any device.
func syntheticNoneProfile05(id: String = "synthetic-none") throws -> Profile {
  try Profile(
    id: id,
    key: ProfileKey(
      modelIdentifier: "Test3,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41229),
    fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
    contour: [], status: .reported, scope: .model,
    measurements: [Measurement(method: .reported, version: "0.0.0", date: "2026-11-03", contributor: "test")],
    cutout: Cutout.noOpening,
    panel: PanelConstruction(
      technology: .lcd,
      corners: PanelCorners(
        topLeft: .circular(radius: 40), topRight: .circular(radius: 40), bottomLeft: .circular(radius: 40),
        bottomRight: .circular(radius: 40)))
  ).sealed()
}

/// The package's root directory.
let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
