// Profile validation: the schema, then the rules a schema cannot express.

/// The result of validating one profile document.
public struct ProfileReport: Equatable, Sendable {
  /// Schema violations, then semantic problems; empty when the profile is valid.
  public var problems: [String]
  /// The decoded profile when the document matched the schema.
  public var profile: Profile?
  public var ok: Bool { problems.isEmpty }
}

/// Largest gap allowed between consecutive contour vertices, the closing edge included.
public let maximumContourSpacing = 0.25

/// Validates a profile document against `schema/profile.schema.json` and the semantic rules:
/// - the digest matches the canonical serialisation;
/// - the contour, when there is one, is closed by its last edge, spaced at most 0.25 px, clockwise as seen on the
///   panel (positive area in y-down coordinates), simple (no edge crosses another), and inside the panel;
/// - `cutout` and `panel` need schema 0.4 (`cutout-needs-schema-0.4`, `panel-needs-schema-0.4`);
/// - a cut-out of kind `none` is refused (`cutout-none-refused`): a profile is physical geometry, and "no cut-out" is
///   the catalogue's `expectedCutout`. Its shape is still checked, so the refusal vector fails on that alone: no
///   contour and no coverage (`cutout-none-has-contour`), status `reported` (`cutout-none-not-reported`), and
///   `reported` measurements alone, with no observer record or parallax (`cutout-none-evidence`);
/// - `corners` needs schema 0.5 (`corners-need-schema-0.5`); a measured corner names its method
///   (`corner-method-missing`), has status `seed` unless its method is a reduction method, so a hand-fit corner stays a
///   seed (`corner-status-exceeds-method`, the cut-out's cap), and has an outline spaced at most 0.25 px
///   (`corner-outline-spacing`);
/// - a notch or hole has a contour (`contour-missing`) that meets the panel as its attachment says: a vertex on the
///   top edge for `top-edge`, every vertex inside the border for `interior` (`cutout-attachment-mismatch`, checked
///   only when the profile states a cutout);
/// - coverage pixels lie inside the panel, each listed once;
/// - schema 0.2 has no `hand-fit` method and no vertex without a sigma;
/// - a status above `seed` needs a measurement by a camera or observer method, so a hand fit stays a seed;
/// - `measured` and above carry a measurement by a reduction method, a sigma at every vertex, and every error figure
///   for it;
/// - `corroborated` and above by camera methods needs sessions on two or more dates, or both camera methods
///   (`corroborated-camera-independence`); by observer methods, both tasks on two or more dates;
/// - a status above `seed` by an observer method needs a panel subpixel layout named `rgb-stripe` or `bgr-stripe` and
///   verified by a photo (`observer-layout-unverified`);
/// - `validated` needs `instrumentVerification` `artefact` (`validated-needs-artefact`).
public func validateProfile(_ document: JSONValue) throws -> ProfileReport {
  let schema = try JSONSchema(try JSONValue.parse(profileSchemaText))
  let violations = try schema.validate(document)
  guard violations.isEmpty else {
    // the named cut-out rules first, when the document still decodes, so a fault the schema also states keeps its
    // name; the other semantic rules assume a schema-valid document (coverage indices, contour bounds)
    let named = (try? Profile.decode(document)).map { cutoutProblems($0) + cornerProblems($0) } ?? []
    return ProfileReport(problems: named + violations.map(\.description), profile: nil)
  }
  let profile = try Profile.decode(document)
  return ProfileReport(problems: semanticProblems(profile), profile: profile)
}

public func validateProfile(bytes: [UInt8]) throws -> ProfileReport {
  do {
    return try validateProfile(JSONValue.parse(bytes))
  } catch let e as JSONParseError {
    return ProfileReport(problems: [e.description], profile: nil)
  }
}

/// The semantic rules alone, for a decoded profile; `validateProfile` runs these after the schema.
public func semanticProblems(_ p: Profile) -> [String] {
  var out: [String] = []
  do {
    let computed = try p.computedDigest()
    if computed != p.digest { out.append("digest is \(p.digest), the content hashes to \(computed)") }
  } catch {
    out.append("the profile cannot be written in canonical form: \(error)")
  }
  let pts = p.polygon
  let w = Double(p.key.panelWidth)
  let h = Double(p.key.panelHeight)
  out += cutoutProblems(p)
  out += cornerProblems(p)
  for (i, a) in pts.enumerated() {
    let b = pts[(i + 1) % pts.count]
    let gap = a.distance(to: b)
    if gap > maximumContourSpacing + 1e-9 {
      out.append(
        "contour vertices \(i) and \((i + 1) % pts.count) are \(gap) px apart, more than \(maximumContourSpacing)")
      break
    }
    if gap == 0 {
      out.append("contour vertex \(i) repeats the next one")
      break
    }
  }
  // The orientation and crossing checks assume vertices on the panel: a vertex far beyond it would overflow the
  // crossing grid's integer cells or allocate a grid the size of its coordinates.
  if let outside = pts.firstIndex(where: { !($0.x >= 0 && $0.y >= 0 && $0.x <= w && $0.y <= h) }) {
    out.append("contour vertex \(outside) lies outside the \(p.key.panelWidth)×\(p.key.panelHeight) panel")
  } else if !pts.isEmpty {
    if signedArea(pts) <= 0 { out.append("contour is not clockwise as seen on the panel (its area is not positive)") }
    if let (i, j) = firstCrossing(pts) { out.append("contour edges \(i) and \(j) cross") }
  }
  if let coverage = p.coverage {
    var seen = Set<[Int]>()
    for c in coverage {
      if c.x < 0 || c.y < 0 || c.x >= p.key.panelWidth || c.y >= p.key.panelHeight {
        out.append("coverage pixel (\(c.x), \(c.y)) lies outside the panel")
        break
      }
      if !seen.insert([c.x, c.y]).inserted {
        out.append("coverage pixel (\(c.x), \(c.y)) is listed twice")
        break
      }
    }
  }
  if schemaPrecedes(p.schema, Profile.handFitSchemaVersion) {
    if p.measurements.contains(where: { $0.method == .handFit }) {
      out.append("schema \(p.schema) has no hand-fit method; it needs schema \(Profile.handFitSchemaVersion)")
    }
    if p.contour.contains(where: { $0.sigma == nil }) {
      out.append("schema \(p.schema) needs a sigma at every contour vertex")
    }
  }
  let observerMethods = p.measurements.filter { $0.method.isObserver }
  if !observerMethods.isEmpty && p.observer == nil { out.append("observer methods need an observer record") }
  if observerMethods.isEmpty && p.observer != nil { out.append("an observer record needs an observer method") }
  if p.status > .seed {
    if !p.measurements.contains(where: { $0.method.isReduction }) {
      out.append(
        "status \(p.status.rawValue) needs a measurement by a camera or observer method; a hand fit stays a seed")
    }
    if p.contour.contains(where: { $0.sigma == nil }) {
      out.append("status \(p.status.rawValue) needs a sigma at every contour vertex")
    }
    if p.error.contourMax95Straight == nil || p.error.contourMax95Corner == nil {
      out.append("status \(p.status.rawValue) needs contourMax95Straight and contourMax95Corner")
    }
    if p.coverage != nil && p.error.coverageRMS == nil {
      out.append("status \(p.status.rawValue) with coverage needs coverageRMS")
    }
    if p.evidenceDigest == nil { out.append("status \(p.status.rawValue) needs an evidenceDigest") }
  }
  if p.status > .seed && !observerMethods.isEmpty {
    if p.panel?.subpixelLayout?.liftsObserverCap != true {
      out.append(
        "observer-layout-unverified: status \(p.status.rawValue) by an observer method needs a panel subpixel layout, rgb-stripe or bgr-stripe, verified by a photo"
      )
    }
  }
  if p.status >= .corroborated && p.measurements.count < 2 {
    out.append("status \(p.status.rawValue) needs at least two measurements")
  }
  if p.status >= .corroborated && !observerMethods.isEmpty {
    let methods = Set(observerMethods.map(\.method))
    let dates = Set(observerMethods.map(\.date))
    if methods.count < 2 || dates.count < 2 {
      out.append("status \(p.status.rawValue) by the observer method needs both tasks on two or more dates")
    }
    if p.observer?.canCorroborate == false {
      out.append("status \(p.status.rawValue): the observer's calibration does not allow corroboration")
    }
  }
  let cameraMeasurements = p.measurements.filter { $0.method == .edgeIntegration || $0.method == .photometry }
  if p.status >= .corroborated && observerMethods.isEmpty {
    let methods = Set(cameraMeasurements.map(\.method))
    let dates = Set(cameraMeasurements.map(\.date))
    if methods.count < 2 && dates.count < 2 {
      out.append(
        "corroborated-camera-independence: status \(p.status.rawValue) by camera methods needs two camera sessions on different dates, or both camera methods"
      )
    }
  }
  if p.status == .validated && p.instrumentVerification != .artefact {
    out.append(
      "validated-needs-artefact: status validated needs instrumentVerification artefact, the method's error confirmed against an artefact of known shape"
    )
  }
  return out
}

/// Whether schema version `a` is older than `b`, by the order of `Profile.supportedSchemaVersions`.
private func schemaPrecedes(_ a: String, _ b: String) -> Bool {
  let order = Profile.supportedSchemaVersions
  guard let i = order.firstIndex(of: a), let j = order.firstIndex(of: b) else { return false }
  return i < j
}

/// How far, in panel pixels, a measured corner's outline may lie outside its quadrant or off the panel's edges at its
/// ends (`corner-outline-bounds`).
let cornerBoundsTolerance = 0.5

/// Why `outline` is not the outline of the panel's corner `name`: it leaves the panel, strays out of the corner's own
/// quadrant, or an end does not lie on one of the two panel edges meeting at the corner; nil when it is. Each test
/// allows `cornerBoundsTolerance`.
private func cornerBoundsProblem(
  _ outline: [Point<PanelPixels>], _ name: PanelCornerName, width: Double, height: Double
)
  -> String?
{
  guard let first = outline.first, let last = outline.last else { return nil }
  let tolerance = cornerBoundsTolerance
  // the corner's quadrant: x and y each in the half of the panel the corner is in
  let right = name == .topRight || name == .bottomRight
  let bottom = name == .bottomRight || name == .bottomLeft
  let xRange = right ? (width / 2)...width : 0...(width / 2)
  let yRange = bottom ? (height / 2)...height : 0...(height / 2)
  if let outside = outline.first(where: {
    $0.x < xRange.lowerBound - tolerance || $0.x > xRange.upperBound + tolerance
      || $0.y < yRange.lowerBound - tolerance || $0.y > yRange.upperBound + tolerance
  }) {
    return
      "has a vertex (\(outside.x), \(outside.y)) outside the panel's corner quadrant, x \(xRange.lowerBound) to \(xRange.upperBound), y \(yRange.lowerBound) to \(yRange.upperBound)"
  }
  let sideX = right ? width : 0
  let sideY = bottom ? height : 0
  func onSide(_ p: Point<PanelPixels>) -> Bool { abs(p.x - sideX) <= tolerance }
  func onRow(_ p: Point<PanelPixels>) -> Bool { abs(p.y - sideY) <= tolerance }
  guard (onSide(first) && onRow(last)) || (onRow(first) && onSide(last)) else {
    return "must run from the panel edge x = \(sideX) to the panel edge y = \(sideY), within \(tolerance) px"
  }
  return nil
}

/// The rules on `corners`. Each problem is `"<name>: <sentence>"`.
private func cornerProblems(_ p: Profile) -> [String] {
  guard let corners = p.corners else { return [] }
  var out: [String] = []
  if schemaPrecedes(p.schema, Profile.cornersSchemaVersion) {
    out.append(
      "corners-need-schema-0.5: schema \(p.schema) has no corners; it needs schema \(Profile.cornersSchemaVersion)")
  }
  for name in PanelCornerName.allCases {
    guard let corner = corners[name].measuredCorner else { continue }
    guard let method = corner.method else {
      out.append("corner-method-missing: the measured corner \(name.rawValue) names no method")
      continue
    }
    if corner.status > .seed && !method.isReduction {
      out.append(
        "corner-status-exceeds-method: corner \(name.rawValue) has status \(corner.status.rawValue) by method \(method.rawValue); a status above seed needs a camera or observer method, so a hand fit stays a seed"
      )
    }
    let points = corner.outline.map(\.point)
    if let i = points.indices.dropLast().first(where: {
      points[$0].distance(to: points[$0 + 1]) > maximumContourSpacing + 1e-9
    }) {
      out.append(
        "corner-outline-spacing: corner \(name.rawValue) outline vertices \(i) and \(i + 1) are more than \(maximumContourSpacing) px apart"
      )
    }
    if let reason = cornerBoundsProblem(
      points, name, width: Double(p.key.panelWidth), height: Double(p.key.panelHeight))
    {
      out.append("corner-outline-bounds: corner \(name.rawValue) outline \(reason)")
    }
  }
  return out
}

/// The rules on `cutout`, `panel`, and how the contour agrees with them. Each problem is `"<name>: <sentence>"`.
private func cutoutProblems(_ p: Profile) -> [String] {
  var out: [String] = []
  if p.cutout != nil && schemaPrecedes(p.schema, Profile.cutoutSchemaVersion) {
    out.append(
      "cutout-needs-schema-0.4: schema \(p.schema) has no cutout; it needs schema \(Profile.cutoutSchemaVersion)")
  }
  if p.panel != nil && schemaPrecedes(p.schema, Profile.cutoutSchemaVersion) {
    out.append(
      "panel-needs-schema-0.4: schema \(p.schema) has no panel; it needs schema \(Profile.cutoutSchemaVersion)")
  }
  let cutout = p.resolvedCutout
  if cutout.kind == .noCutout {
    out.append(
      "cutout-none-refused: a profile does not state a cut-out of kind none; it is physical geometry, and a model's missing cut-out is the catalogue's expectedCutout"
    )
    if !p.contour.isEmpty || !(p.coverage ?? []).isEmpty {
      out.append("cutout-none-has-contour: a cut-out of kind none has no contour and no coverage")
    }
    if p.status != .reported {
      out.append("cutout-none-not-reported: a cut-out of kind none has status reported, not \(p.status.rawValue)")
    }
    if p.measurements.isEmpty || p.measurements.contains(where: { $0.method != .reported })
      || p.observer != nil || p.parallax != nil
    {
      out.append(
        "cutout-none-evidence: a cut-out of kind none rests on a reported measurement alone, with no observer record or parallax"
      )
    }
    return out
  }
  if p.contour.isEmpty {
    out.append("contour-missing: a cut-out of kind \(cutout.kind.rawValue) needs a contour")
  } else if let attachment = p.cutout?.attachment {
    let w = Double(p.key.panelWidth)
    let h = Double(p.key.panelHeight)
    switch attachment {
    case .topEdge:
      if !p.contour.contains(where: { $0.y == 0 }) {
        out.append("cutout-attachment-mismatch: attachment top-edge needs a contour vertex on the panel's top edge")
      }
    case .interior:
      if p.contour.contains(where: { $0.x <= 0 || $0.y <= 0 || $0.x >= w || $0.y >= h }) {
        out.append(
          "cutout-attachment-mismatch: attachment interior needs every contour vertex inside the panel's border")
      }
    }
  }
  return out
}

/// Shoelace area in y-down coordinates: positive for a contour clockwise as seen on screen.
public func signedArea<Space>(_ pts: [Point<Space>]) -> Double {
  var s = 0.0
  for i in pts.indices {
    let a = pts[i]
    let b = pts[(i + 1) % pts.count]
    s += a.x * b.y - b.x * a.y
  }
  return s / 2
}

/// The largest coordinate magnitude `firstCrossing` buckets; beyond any panel, and small enough that every grid cell
/// index fits an `Int32`.
let crossingCoordinateLimit = 1e6

/// The first pair of non-adjacent edges that intersect, by edge index (edge i joins vertex i to i + 1); nil when the
/// closed polyline is simple, and nil without a search when a coordinate is not finite or lies beyond
/// `crossingCoordinateLimit` (such a contour fails the panel check first). Buckets edges on a grid, so the cost grows
/// with the number of nearby edge pairs.
func firstCrossing<Space>(_ pts: [Point<Space>]) -> (Int, Int)? {
  let n = pts.count
  guard n >= 4 else { return nil }
  guard pts.allSatisfy({ abs($0.x) <= crossingCoordinateLimit && abs($0.y) <= crossingCoordinateLimit }) else {
    return nil
  }
  let cell = 2.0
  var grid: [Int64: [Int]] = [:]
  func key(_ cx: Int, _ cy: Int) -> Int64 { Int64(cx) << 32 ^ Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: cy))) }
  for i in 0..<n {
    let a = pts[i]
    let b = pts[(i + 1) % n]
    let x0 = Int((min(a.x, b.x) / cell).rounded(.down))
    let x1 = Int((max(a.x, b.x) / cell).rounded(.down))
    let y0 = Int((min(a.y, b.y) / cell).rounded(.down))
    let y1 = Int((max(a.y, b.y) / cell).rounded(.down))
    for cx in x0...x1 { for cy in y0...y1 { grid[key(cx, cy), default: []].append(i) } }
  }
  var best: (Int, Int)?
  for edges in grid.values {
    for (ai, i) in edges.enumerated() {
      for j in edges[(ai + 1)...] {
        let lo = min(i, j)
        let hi = max(i, j)
        if hi - lo <= 1 || (lo == 0 && hi == n - 1) { continue }
        if segmentsCross(pts[lo], pts[(lo + 1) % n], pts[hi], pts[(hi + 1) % n]) {
          if best == nil || (lo, hi) < best! { best = (lo, hi) }
        }
      }
    }
  }
  return best
}

private func segmentsCross<Space>(_ p: Point<Space>, _ q: Point<Space>, _ r: Point<Space>, _ s: Point<Space>) -> Bool {
  func orient(_ a: Point<Space>, _ b: Point<Space>, _ c: Point<Space>) -> Double {
    (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
  }
  let d1 = orient(r, s, p)
  let d2 = orient(r, s, q)
  let d3 = orient(p, q, r)
  let d4 = orient(p, q, s)
  if ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0)) { return true }
  func onSegment(_ a: Point<Space>, _ b: Point<Space>, _ c: Point<Space>) -> Bool {
    min(a.x, b.x) <= c.x && c.x <= max(a.x, b.x) && min(a.y, b.y) <= c.y && c.y <= max(a.y, b.y)
  }
  if d1 == 0 && onSegment(r, s, p) { return true }
  if d2 == 0 && onSegment(r, s, q) { return true }
  if d3 == 0 && onSegment(p, q, r) { return true }
  if d4 == 0 && onSegment(p, q, s) { return true }
  return false
}
