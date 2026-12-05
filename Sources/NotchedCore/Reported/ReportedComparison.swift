// ReportedComparison: a profile's bounding box against a record's rectangle, as figures. It never says whether the two
// agree: there is no tolerance, no pass mark, and no verdict.

/// A profile's bounding box against a record's cut-out rectangle: the differences, profile minus record, in panel
/// pixels (x right, y down: a positive `right` means the profile reaches further right). A reported figure, never a
/// pass mark.
public struct ReportedComparison: Equatable, Sendable {
  /// What the figures mean, written into every output.
  public static let note =
    "a reported figure, never a pass mark: the record is what macOS says, the profile is the outline"

  public let profile: Profile
  public let record: ReportedGeometry
  public let profileBounds: Rect<PanelPixels>
  public let reportedRectangle: Rect<PanelPixels>
  public let left: Double
  public let top: Double
  public let right: Double
  public let bottom: Double
  public let width: Double
  public let height: Double

  /// - Throws: `profile` when the profile has no contour; `usage` when the profile and the record are for different
  ///   panels (naming both keys); `display` when the record reports no cut-out.
  public init(profile: Profile, record: ReportedGeometry) throws {
    try requireContour(profile)
    guard profile.key == record.key else {
      throw NotchedError(
        .usage,
        "profile \(profile.id) is for \(Self.describe(profile.key)); record \(record.id) is for \(Self.describe(record.key))",
        brief:
          "profile \(profile.id) is for \(profile.key.modelIdentifier), panel \(profile.key.panelWidth)×\(profile.key.panelHeight); "
          + "this display is \(record.key.modelIdentifier), panel \(record.key.panelWidth)×\(record.key.panelHeight)"
      )
    }
    guard let rectangle = record.cutoutRectangle else {
      throw NotchedError(.display, "record \(record.id) reports no cut-out")
    }
    let points = profile.polygon
    guard let x0 = points.map(\.x).min(), let x1 = points.map(\.x).max(), let y0 = points.map(\.y).min(),
      let y1 = points.map(\.y).max()
    else { throw NotchedError(.profile, "profile \(profile.id) has no contour") }
    self.profile = profile
    self.record = record
    profileBounds = Rect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    reportedRectangle = rectangle
    left = x0 - rectangle.minX
    top = y0 - rectangle.minY
    right = x1 - rectangle.maxX
    bottom = y1 - rectangle.maxY
    width = (x1 - x0) - rectangle.width
    height = (y1 - y0) - rectangle.height
  }

  static func describe(_ k: ProfileKey) -> String {
    "model \(k.modelIdentifier), panel \(k.panelWidth)×\(k.panelHeight), vendor \(k.displayVendor), product \(k.displayProduct)"
  }

  /// The comparison as JSON: the profile, the record, and `difference`; no verdict.
  public var json: JSONValue {
    func rect(_ r: Rect<PanelPixels>) -> JSONValue {
      .object(["x": .number(r.x), "y": .number(r.y), "width": .number(r.width), "height": .number(r.height)])
    }
    let doc = record.json
    return .object([
      "ok": .bool(true), "note": .string(Self.note),
      "profile": .object([
        "id": .string(profile.id), "digest": .string(profile.digest), "status": .string(profile.status.rawValue),
        "authoritative": .bool(profile.status.isAuthoritative), "bounds": rect(profileBounds),
      ]),
      "record": .object([
        "id": .string(record.id), "digest": .string(record.digest), "os": doc["os"] ?? .null,
        "mode": doc["mode"] ?? .null, "cutoutRectangle": rect(reportedRectangle),
      ]),
      "difference": .object([
        "left": .number(left), "top": .number(top), "right": .number(right), "bottom": .number(bottom),
        "width": .number(width), "height": .number(height),
      ]),
    ])
  }
}
