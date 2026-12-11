// RowMask: a cut-out as per-row spans of panel pixels, the row-mask file format. Each row from the top edge
// down holds [left, right) in panel pixels, fractional where an edge crosses a pixel, and optionally a third number,
// the fraction of the row's height covered (the bottom edge). Kept to read existing masks, to run the panel probe,
// and to compare with earlier results; profiles hold a contour instead (see `contour(staircase:)`).
import Foundation

public struct RowMask: Equatable, Sendable {
  public var model: String
  public var panelWidth: Int
  public var panelHeight: Int
  /// [left, right] or [left, right, row coverage], row 0 at the top edge.
  public var rows: [[Double]]
  public var source: String
  public var updated: String
  /// How the mask was measured: approximate, artwork, eye, probe, or camera; nil in older files.
  public var confidence: String?

  public init(
    model: String, panelWidth: Int, panelHeight: Int, rows: [[Double]], source: String, updated: String,
    confidence: String? = nil
  ) {
    self.model = model
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    self.rows = rows
    self.source = source
    self.updated = updated
    self.confidence = confidence
  }
}

/// How a row mask was measured: the recorded `confidence`, or for files without one, inferred from `source`.
public func maskConfidence(_ mask: RowMask) -> String {
  if let recorded = mask.confidence { return recorded }
  if mask.source.hasPrefix("artwork") { return "artwork" }
  if mask.source.hasPrefix("probe") { return "probe" }
  if mask.source.hasPrefix("camera") { return "camera" }
  if mask.source.contains("by eye") { return "eye" }
  return "approximate"
}

/// How much of pixel (x, the row) the row's span covers, 0 to 1.
public func coverage(_ span: [Double], x: Int) -> Double {
  guard span.count >= 2 else { return 0 }
  let lo = max(Double(x), span[0])
  let hi = min(Double(x + 1), span[1])
  let rowPart = span.count > 2 ? min(1, max(0, span[2])) : 1
  return max(0, hi - lo) * rowPart
}

/// The smallest pixel rectangle holding every covered pixel, origin at the panel's top-left; nil for an empty mask.
public func maskBounds(_ mask: RowMask) -> PixelRect? {
  var minX = Int.max
  var maxX = Int.min
  var last = -1
  for (y, span) in mask.rows.enumerated() where span.count >= 2 && span[1] > span[0] {
    minX = min(minX, Int(span[0].rounded(.down)))
    maxX = max(maxX, Int(span[1].rounded(.up)))
    last = y
  }
  guard last >= 0 else { return nil }
  return PixelRect(x: minX, y: 0, width: maxX - minX, height: last + 1)
}

/// The mask as 8-bit alpha over `bounds` (255 = fully covered), row 0 at the top.
public func maskAlpha(_ mask: RowMask, bounds b: PixelRect) -> [UInt8] {
  var out = [UInt8](repeating: 0, count: max(0, b.width * b.height))
  for y in 0..<b.height where b.y + y < mask.rows.count {
    let span = mask.rows[b.y + y]
    for x in 0..<b.width {
      out[y * b.width + x] = UInt8((coverage(span, x: b.x + x) * 255).rounded())
    }
  }
  return out
}

/// The mask for a framebuffer `width`×`height` pixels by point sampling: itself when that is the panel's size
/// (`exact`); otherwise each framebuffer row takes the panel row under its centre, edges scaled. Point sampling
/// aliases; `framebufferMask` and `coverageRaster` average by area instead.
public func pointSampledMask(_ mask: RowMask, width: Int, height: Int) -> (mask: RowMask, exact: Bool) {
  if width == mask.panelWidth && height == mask.panelHeight { return (mask, true) }
  let fx = Double(width) / Double(mask.panelWidth)
  let fy = Double(height) / Double(mask.panelHeight)
  var rows: [[Double]] = []
  if !mask.rows.isEmpty {
    for j in 0..<Int((Double(mask.rows.count) * fy).rounded(.up)) {
      let span = mask.rows[min(mask.rows.count - 1, Int((Double(j) + 0.5) / fy))]
      rows.append(span.count >= 2 ? [span[0] * fx, span[1] * fx] + span.dropFirst(2) : [0, 0])
    }
  }
  var scaled = mask
  scaled.panelWidth = width
  scaled.panelHeight = height
  scaled.rows = rows
  return (scaled, false)
}

/// The mask as drawn on a framebuffer by area: each framebuffer pixel gets the share of its area the mask covers.
public struct FramebufferMask: Equatable, Sendable {
  public let bounds: PixelRect
  public let alpha: [UInt8]  // row-major over bounds, 255 = fully covered
  public let exact: Bool
  public let source: String
}

public func framebufferMask(_ mask: RowMask, width: Int, height: Int) -> FramebufferMask? {
  guard width > 0, height > 0, mask.panelWidth > 0, mask.panelHeight > 0, let box = maskBounds(mask) else { return nil }
  let exact = width == mask.panelWidth && height == mask.panelHeight
  let fx = Double(width) / Double(mask.panelWidth)
  let fy = Double(height) / Double(mask.panelHeight)
  let x0 = exact ? box.x : Int((Double(box.x) * fx).rounded(.down))
  let x1 = exact ? box.x + box.width : Int((Double(box.x + box.width) * fx).rounded(.up))
  let h = exact ? box.height : Int((Double(box.height) * fy).rounded(.up))
  let bounds = PixelRect(x: x0, y: 0, width: x1 - x0, height: h)
  var alpha = [UInt8](repeating: 0, count: bounds.width * bounds.height)
  for Y in 0..<bounds.height {
    let py0 = Double(Y) / fy
    let py1 = Double(Y + 1) / fy
    for X in 0..<bounds.width {
      let px0 = Double(x0 + X) / fx
      let px1 = Double(x0 + X + 1) / fx
      var covered = 0.0
      for r in Int(py0.rounded(.down))..<min(mask.rows.count, Int(py1.rounded(.up))) {
        let span = mask.rows[r]
        guard span.count >= 2 else { continue }
        let rows = min(py1, Double(r + 1)) - max(py0, Double(r))
        guard rows > 0 else { continue }
        let rowPart = span.count > 2 ? min(1, max(0, span[2])) : 1
        let across = max(0, min(px1, span[1]) - max(px0, span[0]))
        covered += rows * rowPart * across
      }
      let share = covered / ((px1 - px0) * (py1 - py0))
      alpha[Y * bounds.width + X] = UInt8(min(255, (share * 255).rounded()))
    }
  }
  return FramebufferMask(bounds: bounds, alpha: alpha, exact: exact, source: mask.source)
}

/// Whether a mask fits the notch macOS reports: `ok`, and each failed test as a reason.
public struct MaskCheck: Equatable, Sendable {
  public let ok: Bool
  public let reasons: [String]
}

/// How far a mask's width and centre may differ from the reported notch, in panel pixels. macOS reports the notch in
/// whole points (2 px at 2x), so each reported edge can be a point out. Measured on 2026-11-02 against an
/// eye-calibrated mask: left edge 2 px, right edge 4 px, width 2 px, centre 3 px.
public let maskEdgeTolerance = 4

/// Checks `mask` against the notch macOS reports, `reported` in panel pixels, on a panel `panelWidth`×`panelHeight`.
public func checkMask(_ mask: RowMask, reported: PixelRect, panelWidth: Int, panelHeight: Int) -> MaskCheck {
  var reasons: [String] = []
  if mask.panelWidth != panelWidth || mask.panelHeight != panelHeight {
    reasons.append(
      "mask is for a \(mask.panelWidth)×\(mask.panelHeight) panel, this one is \(panelWidth)×\(panelHeight)")
  }
  for (y, span) in mask.rows.enumerated() {
    if span.count < 2 {
      reasons.append("row \(y) has no span")
      break
    }
    if span[0] < 0 || span[1] > Double(panelWidth) {
      reasons.append("row \(y) lies outside the panel")
      break
    }
    if span[1] <= span[0] {
      reasons.append("row \(y) has its right edge at or left of its left edge")
      break
    }
  }
  if mask.rows.count * 4 >= panelHeight { reasons.append("\(mask.rows.count) rows reach a quarter of the panel") }
  guard let box = maskBounds(mask) else { return MaskCheck(ok: false, reasons: reasons + ["the mask is empty"]) }
  if abs(box.height - reported.height) > 1 {
    reasons.append("\(box.height) rows, macOS reports \(reported.height)")
  }
  let spans = mask.rows.filter { $0.count >= 2 && $0[1] > $0[0] }
  let left = spans.map { $0[0] }.min() ?? 0
  let right = spans.map { $0[1] }.max() ?? 0
  let centre = (left + right) / 2
  let reportedCentre = Double(reported.x) + Double(reported.width) / 2
  if abs(centre - reportedCentre) > Double(maskEdgeTolerance) {
    reasons.append("centre at \(centre) px, macOS reports \(reportedCentre) px")
  }
  if abs((right - left) - Double(reported.width)) > Double(maskEdgeTolerance) {
    reasons.append("\(right - left) px wide, macOS reports \(reported.width) px")
  }
  return MaskCheck(ok: reasons.isEmpty, reasons: reasons)
}

/// How well a lower corner fits a circle tangent to its side and the bottom edge.
public struct CornerFit: Equatable, Sendable {
  public let radius: Double
  public let rms: Double
}

/// Shape diagnostics for a mask's lower corners. Insets are measured from the top row's edges, so an offset that
/// moves the whole notch does not count as asymmetry.
public struct NotchDiagnostics: Equatable, Sendable {
  public let left: CornerFit
  public let right: CornerFit
  /// Largest |second difference| of either inset across the corner rows.
  public let maxSecondDifference: Double
  public let asymmetryMax: Double
  public let asymmetryRMS: Double
  /// Both insets never shrink going down the corner.
  public let monotonic: Bool
}

/// The best circle for a corner's insets, (height above the bottom in rows, inset in px), tangent to the side and the
/// bottom; radius searched on a 0.01 px grid from 2 to 80 px.
public func fitCorner(_ insets: [(height: Double, inset: Double)]) -> CornerFit {
  guard insets.count >= 2 else { return CornerFit(radius: 0, rms: 0) }
  func predicted(_ h: Double, _ r: Double) -> Double { h < r ? r - (r * r - (r - h) * (r - h)).squareRoot() : 0 }
  var best = CornerFit(radius: 0, rms: .infinity)
  for step in 200...8000 {
    let r = Double(step) / 100
    let sum = insets.reduce(0) { $0 + pow(predicted($1.height, r) - $1.inset, 2) }
    let rms = (sum / Double(insets.count)).squareRoot()
    if rms < best.rms { best = CornerFit(radius: r, rms: rms) }
  }
  return best
}

/// The diagnostics of `mask`'s lower corners; nil when it has no corner to measure.
public func notchDiagnostics(_ mask: RowMask) -> NotchDiagnostics? {
  let spans = mask.rows.filter { $0.count >= 2 }
  guard let top = spans.first, spans.count >= 2,
    let first = mask.rows.firstIndex(where: { $0.count >= 2 && $0 != top })
  else { return nil }
  let count = Double(mask.rows.count)
  let rows = Array(max(0, first - 1)..<mask.rows.count).filter { mask.rows[$0].count >= 2 }
  let leftInset = rows.map { mask.rows[$0][0] - top[0] }
  let rightInset = rows.map { top[1] - mask.rows[$0][1] }
  let heights = rows.map { count - (Double($0) + 0.5) }
  let left = fitCorner(zip(heights, leftInset).map { (height: $0, inset: $1) })
  let right = fitCorner(zip(heights, rightInset).map { (height: $0, inset: $1) })
  func secondDifferences(_ v: [Double]) -> [Double] {
    v.indices.dropFirst().dropLast().map { abs(v[$0 + 1] - 2 * v[$0] + v[$0 - 1]) }
  }
  let maxSecond = (secondDifferences(leftInset) + secondDifferences(rightInset)).max() ?? 0
  let asymmetry = zip(leftInset, rightInset).map { abs($0 - $1) }
  let rms = (asymmetry.reduce(0) { $0 + $1 * $1 } / Double(max(1, asymmetry.count))).squareRoot()
  func nonDecreasing(_ v: [Double]) -> Bool { zip(v, v.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 } }
  return NotchDiagnostics(
    left: left, right: right, maxSecondDifference: maxSecond, asymmetryMax: asymmetry.max() ?? 0, asymmetryRMS: rms,
    monotonic: nonDecreasing(leftInset) && nonDecreasing(rightInset))
}

// MARK: Row-mask files

extension RowMask {
  /// A row-mask file's JSON: pretty-printed, sorted keys, `confidence` only when set.
  public func encodeJSON() throws -> [UInt8] {
    var o: [String: JSONValue] = [
      "version": .integer(1), "model": .string(model), "panelWidth": .integer(panelWidth),
      "panelHeight": .integer(panelHeight), "source": .string(source), "updated": .string(updated),
      "rows": .array(rows.map { .array($0.map(JSONValue.number)) }),
    ]
    if let confidence { o["confidence"] = .string(confidence) }
    return try JSONValue.object(o).canonicalPretty()
  }

  /// Reads a row-mask file; nil when it is not one.
  public static func decodeJSON(_ bytes: [UInt8]) -> RowMask? {
    guard let v = try? JSONValue.parse(bytes), let model = v["model"]?.stringValue,
      let w = v["panelWidth"]?.intValue, let h = v["panelHeight"]?.intValue,
      let rowItems = v["rows"]?.arrayValue, let source = v["source"]?.stringValue,
      let updated = v["updated"]?.stringValue
    else { return nil }
    var rows: [[Double]] = []
    for item in rowItems {
      guard let values = item.arrayValue?.compactMap(\.doubleValue), values.count == item.arrayValue?.count else {
        return nil
      }
      rows.append(values)
    }
    return RowMask(
      model: model, panelWidth: w, panelHeight: h, rows: rows, source: source, updated: updated,
      confidence: v["confidence"]?.stringValue)
  }
}

// MARK: contour

extension RowMask {
  /// The mask's exact outline: each row's span as a rectangle `[left, right) × [row, row + rowCoverage)`, the
  /// rectangles joined into one staircase polygon, clockwise as seen on the panel, every edge divided so vertices are
  /// at most `spacing` apart. Rasterising it gives exactly the mask's own coverage. Throws when rows are not
  /// contiguous from row 0, or a row is empty.
  public func staircase(spacing: Double = maximumContourSpacing) throws -> [Point<PanelPixels>] {
    guard !rows.isEmpty else { throw NotchedError(.profile, "the mask has no rows") }
    for (y, s) in rows.enumerated() where s.count < 2 || s[1] <= s[0] {
      throw NotchedError(.profile, "row \(y) has no span")
    }
    for (y, s) in rows.enumerated().dropLast() where s.count > 2 && s[2] < 1 {
      throw NotchedError(.profile, "row \(y) is partly covered but is not the last row")
    }
    func bottom(_ y: Int) -> Double { Double(y) + (rows[y].count > 2 ? min(1, max(0, rows[y][2])) : 1) }
    // right side top to bottom, then left side bottom to top: clockwise on screen (y down)
    var corners: [Point<PanelPixels>] = [Point(x: rows[0][0], y: 0), Point(x: rows[0][1], y: 0)]
    for y in rows.indices {
      if y > 0 { corners.append(Point(x: rows[y][1], y: Double(y))) }
      corners.append(Point(x: rows[y][1], y: bottom(y)))
    }
    for y in rows.indices.reversed() {
      corners.append(Point(x: rows[y][0], y: bottom(y)))
      if y > 0 { corners.append(Point(x: rows[y][0], y: Double(y))) }
    }
    var cleaned: [Point<PanelPixels>] = []
    for p in corners where cleaned.last != p { cleaned.append(p) }
    if cleaned.first == cleaned.last { cleaned.removeLast() }
    return densify(cleaned, spacing: spacing)
  }
}

/// `polygon` (closed) with every edge divided into equal parts no longer than `spacing`.
public func densify<Space>(_ polygon: [Point<Space>], spacing: Double) -> [Point<Space>] {
  var out: [Point<Space>] = []
  for i in polygon.indices {
    let a = polygon[i]
    let b = polygon[(i + 1) % polygon.count]
    let n = max(1, Int((a.distance(to: b) / spacing).rounded(.up)))
    for k in 0..<n {
      let t = Double(k) / Double(n)
      out.append(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
    }
  }
  return out
}

extension RowMask {
  /// A smooth outline through the mask's row edges, for a seed: down the right side through each row's right edge at
  /// the row's mid-height, along the bottom edge, and up the left side, clockwise as seen on the panel, vertices at
  /// most `spacing` apart. Unlike `staircase`, its normals follow the shape, which matching needs. It approximates
  /// the shape between row centres: `areaError` is the largest difference, in px², between any row's area under the
  /// outline and under the mask.
  public func rowContour(spacing: Double = 0.2) throws -> (contour: [Point<PanelPixels>], areaError: Double) {
    let full = try staircase(spacing: 1)
    guard rows.count >= 2 else { return (resampleClosed(full, spacing: spacing), 0) }
    let last = rows.count - 1
    let bottom = Double(last) + (rows[last].count > 2 ? min(1, max(0, rows[last][2])) : 1)
    var pts: [Point<PanelPixels>] = [Point(x: rows[0][0], y: 0), Point(x: rows[0][1], y: 0)]
    for y in rows.indices { pts.append(Point(x: rows[y][1], y: Double(y) + 0.5)) }
    pts.append(Point(x: rows[last][1], y: bottom))
    pts.append(Point(x: rows[last][0], y: bottom))
    for y in rows.indices.reversed() { pts.append(Point(x: rows[y][0], y: Double(y) + 0.5)) }
    let contour = resampleClosed(pts, spacing: spacing)
    let box = PixelRect(
      x: Int(pts.map(\.x).min()!.rounded(.down)), y: 0,
      width: Int(pts.map(\.x).max()!.rounded(.up)) - Int(pts.map(\.x).min()!.rounded(.down)),
      height: rows.count)
    let raster = rasterize(contour, bounds: box)
    var worst = 0.0
    for y in rows.indices {
      let area = (0..<box.width).reduce(0) { $0 + raster[y * box.width + $1] }
      let part = rows[y].count > 2 ? min(1, max(0, rows[y][2])) : 1
      worst = max(worst, abs(area - (rows[y][1] - rows[y][0]) * part))
    }
    return (contour, worst)
  }
}

/// A seed profile from a row mask (a probe result or an imported mask): its outline traced through the row edges,
/// status `seed`, the method recorded. `cutout` states a hole (`.hole(.topEdge)` for one on the top edge); nil is a
/// notch.
public func seedProfile(
  from mask: RowMask, key: ProfileKey, fingerprint: Fingerprint, method: MeasurementMethod, contributor: String,
  date: String, cutout: Cutout? = nil
) throws -> Profile {
  let (contour, _) = try mask.rowContour(spacing: 0.2)
  return try Profile(
    id: "\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight)-seed-\(date)", key: key, fingerprint: fingerprint,
    contour: contour.map { ContourVertex(x: $0.x, y: $0.y, sigma: 0.5) }, status: .seed, scope: .device,
    measurements: [Measurement(method: method, version: Notched.version, date: date, contributor: contributor)],
    cutout: cutout
  ).sealed()
}
