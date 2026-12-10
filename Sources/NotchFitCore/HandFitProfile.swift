// The saved result: a hand fit as a schema 0.3 seed profile.
import Foundation
import NotchedCore

extension HandFit {
  /// A sealed seed profile for this fit: status `seed`, scope `device`, one `hand-fit` measurement, no sigma, error,
  /// parallax, evidence, or observer, alignment and instrument verification `none`. Never a probe or a row mask. It
  /// is schema 0.3 with no cut-out statement, and records `notchFitVersion` when the sides are mirrored (what the
  /// first release drew) and `handFitVersion` when they differ.
  ///
  /// - Parameters:
  ///   - key: the display the fit is for.
  ///   - fingerprint: what macOS reported for it.
  ///   - date: YYYY-MM-DD.
  ///   - contributor: the contributor's handle.
  ///   - corners: the panel's corners as a person set them; nil, or a fit with no corner set, writes none and leaves
  ///     the output as it was. When one is set the profile is schema 0.5.
  public func profile(
    key: ProfileKey, fingerprint: Fingerprint, date: String, contributor: String, corners: PanelCornerFit? = nil
  ) throws -> Profile {
    guard key.panelWidth == panelWidth, key.panelHeight == panelHeight else {
      throw NotchedError(
        .profile, "the fit is for a \(panelWidth)×\(panelHeight) panel, not \(key.panelWidth)×\(key.panelHeight)")
    }
    let shape = shape
    return try handFitProfile(
      contour: shape.contour(), cutout: nil, idSuffix: "", version: shape.isMirrored ? notchFitVersion : handFitVersion,
      key: key, fingerprint: fingerprint, date: date, contributor: contributor, corners: corners?.corners)
  }
}

extension HoleFit {
  /// A sealed seed profile for this hole: schema 0.4 with `cutout` hole and attachment interior, otherwise as a notch
  /// fit's: status `seed`, scope `device`, one `hand-fit` measurement of version `handFitVersion`.
  public func profile(
    key: ProfileKey, fingerprint: Fingerprint, date: String, contributor: String, corners: PanelCornerFit? = nil
  ) throws -> Profile {
    guard key.panelWidth == panelWidth, key.panelHeight == panelHeight else {
      throw NotchedError(
        .profile, "the fit is for a \(panelWidth)×\(panelHeight) panel, not \(key.panelWidth)×\(key.panelHeight)")
    }
    return try handFitProfile(
      contour: outline(), cutout: .hole(.interior), idSuffix: "-hole", version: handFitVersion, key: key,
      fingerprint: fingerprint, date: date, contributor: contributor, corners: corners?.corners)
  }
}

/// The profile both kinds of hand fit write: the contour rounded to thousandths, the one hand-fit measurement, and the
/// panel corners when one is set (schema 0.5; none leaves the schema and the digest as they were). Its id is `<model>-<width>x<height>-hand-fit-<date>` plus `idSuffix`, so a notch and a hole fit of one day differ.
private func handFitProfile(
  contour: [Point<PanelPixels>], cutout: Cutout?, idSuffix: String, version: String, key: ProfileKey,
  fingerprint: Fingerprint,
  date: String, contributor: String, corners: PanelCorners?
) throws -> Profile {
  try Profile(
    id: "\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight)-hand-fit-\(date)\(idSuffix)", key: key,
    fingerprint: fingerprint,
    contour: contour.map { ContourVertex(x: thousandths($0.x), y: thousandths($0.y), sigma: nil) }, status: .seed,
    scope: .device,
    measurements: [Measurement(method: .handFit, version: version, date: date, contributor: contributor)],
    cutout: cutout, corners: corners
  ).sealed()
}

/// Whether `handle` is a valid contributor handle: letters, digits, `-` and `_`, starting with a letter or digit, at
/// most 39 characters.
public func isValidHandle(_ handle: String) -> Bool {
  handle.range(of: #"^[A-Za-z0-9][A-Za-z0-9_-]{0,38}$"#, options: .regularExpression) != nil
}

func thousandths(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
