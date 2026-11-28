// The measurement target: a clear (white) field around a region of the panel, and fiducials, white squares at known
// panel positions, on every side of the field that has room: at least three. Fiducials around the region constrain
// the homography on all sides, so no part of the region is reached by extrapolation.
import Foundation

public struct TargetLayout: Equatable, Sendable {
  /// The lit field, in panel pixels.
  public let field: PixelRect
  /// Fiducial centres, in panel pixels.
  public let fiducials: [Point<PanelPixels>]
  /// Side length of each fiducial square, in panel pixels.
  public let fiducialSide: Int
  /// Which sides carry fiducials: any of "left", "right", "top", "bottom".
  public let sides: [String]
}

/// The target for `region` (the shape's bounding box, panel pixels) on a panel `panelWidth`×`panelHeight`: the field
/// is the region grown by `margin` and clipped to the panel; each side with room for a line of fiducials `gap` px
/// beyond the field gets `perSide` of them, evenly spaced along it. Throws when fewer than three sides have room.
public func targetLayout(
  region: PixelRect, panelWidth: Int, panelHeight: Int, margin: Int = 24, gap: Int = 24, perSide: Int = 4,
  fiducialSide: Int = 8
) throws -> TargetLayout {
  let field = PixelRect(
    x: region.x - margin, y: region.y - margin, width: region.width + 2 * margin, height: region.height + 2 * margin
  )
  .intersection(PixelRect(x: 0, y: 0, width: panelWidth, height: panelHeight))
  let half = Double(fiducialSide) / 2
  let reach = Double(gap) + half
  var points: [Point<PanelPixels>] = []
  var sides: [String] = []
  func along(_ a: Double, _ b: Double) -> [Double] {
    (0..<perSide).map { a + (b - a) * (Double($0) + 0.5) / Double(perSide) }
  }
  let fx0 = Double(field.x)
  let fx1 = Double(field.maxX)
  let fy0 = Double(field.y)
  let fy1 = Double(field.maxY)
  if fx0 - reach - half >= 0 {
    sides.append("left")
    points += along(fy0, fy1).map { Point(x: fx0 - reach, y: $0) }
  }
  if fx1 + reach + half <= Double(panelWidth) {
    sides.append("right")
    points += along(fy0, fy1).map { Point(x: fx1 + reach, y: $0) }
  }
  if fy0 - reach - half >= 0 {
    sides.append("top")
    points += along(fx0, fx1).map { Point(x: $0, y: fy0 - reach) }
  }
  if fy1 + reach + half <= Double(panelHeight) {
    sides.append("bottom")
    points += along(fx0, fx1).map { Point(x: $0, y: fy1 + reach) }
  }
  guard sides.count >= 3 else {
    throw NotchedError(.usage, "only \(sides.count) sides of the region have room for fiducials; at least 3 are needed")
  }
  return TargetLayout(field: field, fiducials: points, fiducialSide: fiducialSide, sides: sides)
}

extension TargetLayout {
  /// Whether panel pixel (x, y) is lit by the target.
  public func lit(x: Int, y: Int) -> Bool {
    if x >= field.x && x < field.maxX && y >= field.y && y < field.maxY { return true }
    let half = Double(fiducialSide) / 2
    let cx = Double(x) + 0.5
    let cy = Double(y) + 0.5
    return fiducials.contains { abs(cx - $0.x) < half && abs(cy - $0.y) < half }
  }
}

/// What a camera session file says about the target, and nothing about the photos: the part of the session that
/// decides which frames `reduceSession` reads. `Session.decode` takes these fields from `TargetSpec.decode`, so the
/// target a session is photographed with and the target it is reduced against come from one reading of one file.
public struct TargetSpec: Equatable, Sendable {
  public var method: MeasurementMethod
  public var key: ProfileKey
  /// Relative path of the start profile.
  public var start: String
  public var margin: Int
  public var gap: Int
  public var perSide: Int
  public var fiducialSide: Int
  /// Photometry grid pitch, in panel pixels.
  public var pitch: Int
  /// Photometry: how far the lit area extends beyond the start contour's bounding box.
  public var photometryMargin: Int

  /// The largest photometry pitch a session file may ask for: pitch squared frames are drawn.
  public static let maxPitch = 16

  public init(
    method: MeasurementMethod, key: ProfileKey, start: String, margin: Int = 24, gap: Int = 24, perSide: Int = 4,
    fiducialSide: Int = 8, pitch: Int = 4, photometryMargin: Int = 12
  ) {
    self.method = method
    self.key = key
    self.start = start
    self.margin = margin
    self.gap = gap
    self.perSide = perSide
    self.fiducialSide = fiducialSide
    self.pitch = pitch
    self.photometryMargin = photometryMargin
  }

  /// Reads `method`, `key`, `start`, `target` {"margin", "gap", "perSide", "fiducialSide"}, and `photometry` {"pitch",
  /// "margin"} of a session document; absent values take the defaults 24, 24, 4, 8, 4, and 12. Photos, phases, and the
  /// dark frame are not read. Throws a usage error when the method is not edge-integration or photometry, the key or
  /// start is missing or invalid, a present field is not an integer, `perSide`, `fiducialSide`, or the pitch is
  /// below 1, a margin or the gap is negative, a margin or the gap is not below half the panel's shorter side,
  /// `fiducialSide` exceeds that side, `perSide` times `fiducialSide` exceeds it, or the pitch exceeds `maxPitch`; the
  /// message names the field and the limit.
  public static func decode(_ v: JSONValue) throws -> TargetSpec {
    try decodeProbed(v).spec
  }

  /// `decode`, with the throwaway profile that read the session's key and fingerprint, so a caller that needs the
  /// fingerprint does not read them again.
  static func decodeProbed(_ v: JSONValue) throws -> (spec: TargetSpec, probe: Profile) {
    func fail(_ what: String) -> NotchedError { NotchedError(.usage, "session: \(what)") }
    guard let o = v.objectValue else { throw fail("not an object") }
    guard let m = o["method"]?.stringValue, let method = MeasurementMethod(rawValue: m),
      method == .edgeIntegration || method == .photometry
    else { throw fail("method must be edge-integration or photometry") }
    guard let key = o["key"], let fingerprint = o["fingerprint"], let start = o["start"]?.stringValue else {
      throw fail("key, fingerprint, and start are required")
    }
    let t = o["target"]?.objectValue ?? [:]
    let p = o["photometry"]?.objectValue ?? [:]
    let probe = try sessionProbe(key: key, fingerprint: fingerprint)
    let shorter = min(probe.key.panelWidth, probe.key.panelHeight)
    func integer(
      _ field: String, _ value: JSONValue?, default fallback: Int, min lower: Int, max upper: Int, ofPanel: Bool = true
    ) throws -> Int {
      guard let value else { return fallback }
      guard let n = value.intValue else { throw fail("\(field) must be an integer") }
      guard n >= lower else { throw fail("\(field) must be at least \(lower)") }
      guard n <= upper else { throw fail("\(field) must be at most \(upper)" + (ofPanel ? " on this panel" : "")) }
      return n
    }
    // Distances stay below half the panel's shorter side; the fiducial squares of one side must fit along the
    // shorter side; the pitch is bounded by `maxPitch`. The distances and fiducial counts are tied to the panel and the
    // pitch to the fixed `maxPitch`, so no value can overflow or plan an unbounded number of frames.
    let distance = (shorter - 1) / 2
    let pitch = try integer(
      "photometry pitch", p["pitch"], default: 4, min: 1, max: TargetSpec.maxPitch, ofPanel: false)
    let margin = try integer("target margin", t["margin"], default: 24, min: 0, max: distance)
    let gap = try integer("target gap", t["gap"], default: 24, min: 0, max: distance)
    let fiducialSide = try integer("target fiducialSide", t["fiducialSide"], default: 8, min: 1, max: shorter)
    let perSide = try integer("target perSide", t["perSide"], default: 4, min: 1, max: shorter / fiducialSide)
    let photometryMargin = try integer("photometry margin", p["margin"], default: 12, min: 0, max: distance)
    let spec = TargetSpec(
      method: method, key: probe.key, start: start, margin: margin, gap: gap, perSide: perSide,
      fiducialSide: fiducialSide, pitch: pitch, photometryMargin: photometryMargin)
    return (spec, probe)
  }
}

/// What a frame of the target is for.
public enum TargetRole: String, Equatable, Sendable {
  /// The field and its fiducials: read by edge integration, and by photometry for the homography.
  case edge
  /// Nothing lit: photometry's dark frame.
  case dark
  /// One phase of photometry's single-pixel grid.
  case phase
}

/// One picture the session is photographed with.
public struct TargetFrame: Equatable, Sendable {
  /// The file name `notched target` writes it under: `edge.png`, `dark.png`, or `phase-<dx>-<dy>.png`.
  public let name: String
  public let role: TargetRole
  /// The grid phase of a `phase` frame; nil for the others.
  public let phase: GridPhase?

  public init(name: String, role: TargetRole, phase: GridPhase?) {
    self.name = name
    self.role = role
    self.phase = phase
  }
}

/// The target of a session against its start profile: the layout of the edge frame, the lit area of the photometry
/// grid, and every frame in the order reduction reads them (edge, then for photometry dark and the phases by row, then
/// column).
public struct TargetPlan: Equatable, Sendable {
  public let layout: TargetLayout
  /// The area the photometry grid is lit in; nil for edge integration.
  public let photometryArea: PixelRect?
  public let frames: [TargetFrame]

  public init(layout: TargetLayout, photometryArea: PixelRect?, frames: [TargetFrame]) {
    self.layout = layout
    self.photometryArea = photometryArea
    self.frames = frames
  }
}

/// The target `spec` asks for around `start`'s contour: the region is the contour's bounding box rounded outward to
/// whole pixels, the layout is `targetLayout` of that region on the key's panel, and photometry lights the region
/// grown by the photometry margin, clipped to the panel. `reduceSession` reads the same plan, so the frames drawn from
/// it are the frames reduction expects.
///
/// Throws a profile error when `start` has no contour or is for another panel size than the session's key, and a usage
/// error when fewer than three sides of the region have room for fiducials or the photometry area is empty.
public func targetPlan(_ spec: TargetSpec, start: Profile) throws -> TargetPlan {
  try requireContour(start)
  guard start.key.panelWidth == spec.key.panelWidth, start.key.panelHeight == spec.key.panelHeight else {
    throw NotchedError(
      .profile,
      "the start profile is for a \(start.key.panelWidth)×\(start.key.panelHeight) px panel, the session's key for \(spec.key.panelWidth)×\(spec.key.panelHeight)"
    )
  }
  let xs = start.polygon.map(\.x)
  let ys = start.polygon.map(\.y)
  let region = PixelRect.enclosing(
    Rect<PanelPixels>(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!))
  let layout = try targetLayout(
    region: region, panelWidth: spec.key.panelWidth, panelHeight: spec.key.panelHeight, margin: spec.margin,
    gap: spec.gap, perSide: spec.perSide, fiducialSide: spec.fiducialSide)
  var frames = [TargetFrame(name: "edge.png", role: .edge, phase: nil)]
  var area: PixelRect?
  if spec.method == .photometry {
    let lit = PixelRect(
      x: region.x - spec.photometryMargin, y: region.y - spec.photometryMargin,
      width: region.width + 2 * spec.photometryMargin, height: region.height + 2 * spec.photometryMargin
    ).intersection(PixelRect(x: 0, y: 0, width: spec.key.panelWidth, height: spec.key.panelHeight))
    guard !lit.isEmpty else {
      throw NotchedError(.usage, "session: photometry margin \(spec.photometryMargin) leaves no lit area on the panel")
    }
    area = lit
    frames.append(TargetFrame(name: "dark.png", role: .dark, phase: nil))
    for phase in GridPhase.all(pitch: spec.pitch) {  // by row (dy), then column (dx): the order reduction reads
      frames.append(TargetFrame(name: "phase-\(phase.dx)-\(phase.dy).png", role: .phase, phase: phase))
    }
  }
  return TargetPlan(layout: layout, photometryArea: area, frames: frames)
}

/// The levels of `frame` on a `panelWidth`×`panelHeight` panel, row-major from the top-left: 255 where the frame
/// lights a pixel, 0 elsewhere. An edge frame lights `plan.layout.lit`, a phase frame the pixels of its grid phase
/// inside `plan.photometryArea`, a dark frame none. Fields and fiducials are filled by rectangle, with the same
/// test per pixel centre as `TargetLayout.lit`.
public func targetLevels(_ frame: TargetFrame, plan: TargetPlan, panelWidth: Int, panelHeight: Int) -> [UInt8] {
  var levels = [UInt8](repeating: 0, count: panelWidth * panelHeight)
  func fill(_ r: PixelRect) {
    let c = r.intersection(PixelRect(x: 0, y: 0, width: panelWidth, height: panelHeight))
    guard !c.isEmpty else { return }
    for y in c.y..<c.maxY {
      let row = y * panelWidth
      for x in c.x..<c.maxX { levels[row + x] = 255 }
    }
  }
  switch frame.role {
  case .dark:
    break
  case .edge:
    fill(plan.layout.field)
    let half = Double(plan.layout.fiducialSide) / 2
    /// The whole pixels whose centres lie strictly within `half` of `centre`.
    func span(_ centre: Double) -> Range<Int> {
      let first = Int((centre - half - 0.5).rounded(.down)) - 1
      let last = Int((centre + half - 0.5).rounded(.up)) + 1
      let hits = (first...last).filter { abs(Double($0) + 0.5 - centre) < half }
      guard let lo = hits.first, let hi = hits.last else { return 0..<0 }
      return lo..<(hi + 1)
    }
    for f in plan.layout.fiducials {
      let xs = span(f.x)
      let ys = span(f.y)
      fill(PixelRect(x: xs.lowerBound, y: ys.lowerBound, width: xs.count, height: ys.count))
    }
  case .phase:
    guard let phase = frame.phase, let area = plan.photometryArea else { break }
    let c = area.intersection(PixelRect(x: 0, y: 0, width: panelWidth, height: panelHeight))
    guard !c.isEmpty else { break }
    for y in c.y..<c.maxY {
      for x in c.x..<c.maxX where phase.lit(x: x, y: y) { levels[y * panelWidth + x] = 255 }
    }
  }
  return levels
}

/// The layout's fiducials in a photo, in the layout's order. Bright regions are found first (the
/// field is the largest and is dropped; fiducials are those within half to twice the median area of the rest), then
/// matched to the layout by position: both point sets are normalised per axis by their mean and spread, and each
/// layout point takes the nearest unclaimed photo point. The match is accepted only when it is one to one and a
/// homography through it reprojects within `tolerance` panel pixels. The photo must be roughly upright (within about
/// 10°) and show every fiducial.
/// With `lens`, centroids are undistorted before the check and returned undistorted.
public func findFiducials(_ photo: Luma, layout: TargetLayout, lens: RadialDistortion? = nil, tolerance: Double = 0.5)
  throws -> [Point<PhotoPixels>]
{
  let expected = layout.fiducials.count
  let luma = smoothed(photo, radius: 3)
  let blobs = brightBlobs(luma, threshold: otsuThreshold(luma.pixels)).sorted { $0.area > $1.area }
  let others = Array(blobs.dropFirst())
  guard !others.isEmpty else { throw MeasureError.fiducials(found: 0, expected: expected) }
  let areas = others.map(\.area).sorted()
  let med = Double(areas[areas.count / 2])
  let found = others.filter { Double($0.area) >= med * 0.5 && Double($0.area) <= med * 2 }
    .map { refinedCentroid(photo, box: $0.box) }
    .map { lens?.undistort($0).point ?? $0 }
  guard found.count == expected else { throw MeasureError.fiducials(found: found.count, expected: expected) }
  func normalised(_ pts: [(Double, Double)]) -> [(Double, Double)] {
    let n = Double(pts.count)
    let mx = pts.reduce(0) { $0 + $1.0 } / n
    let my = pts.reduce(0) { $0 + $1.1 } / n
    let sx = (pts.reduce(0) { $0 + ($1.0 - mx) * ($1.0 - mx) } / n).squareRoot()
    let sy = (pts.reduce(0) { $0 + ($1.1 - my) * ($1.1 - my) } / n).squareRoot()
    return pts.map { (($0.0 - mx) / max(sx, 1e-9), ($0.1 - my) / max(sy, 1e-9)) }
  }
  let a = normalised(layout.fiducials.map { ($0.x, $0.y) })
  let b = normalised(found.map { ($0.x, $0.y) })
  var claimed = Set<Int>()
  var order: [Int] = []
  for p in a {
    let j = b.indices.filter { !claimed.contains($0) }.min {
      hypot(b[$0].0 - p.0, b[$0].1 - p.1) < hypot(b[$1].0 - p.0, b[$1].1 - p.1)
    }!
    claimed.insert(j)
    order.append(j)
  }
  let matched = order.map { found[$0] }
  guard let h = Homography<PanelPixels, PhotoPixels>.fit(from: layout.fiducials, to: matched) else {
    throw MeasureError.singular
  }
  let rms = h.reprojectionRMS(from: layout.fiducials, to: matched)
  guard rms <= tolerance else {
    throw MeasureError.evidence(
      "the fiducials match the layout only to \(rms) px RMS; is the photo upright and the target whole?")
  }
  return matched
}

/// The centroid of a bright blob from the unsmoothed photo: over its box grown by half its size, the background
/// (the median of the window's outer ring) subtracted, every pixel weighted by its excess, none thresholded away, so
/// any symmetric blur leaves it unbiased.
func refinedCentroid(_ photo: Luma, box: PixelRect) -> Point<PhotoPixels> {
  let grow = max(3, max(box.width, box.height) / 2)
  let w = box.intersection(PixelRect(x: 0, y: 0, width: photo.width, height: photo.height))
  let win = PixelRect(x: w.x - grow, y: w.y - grow, width: w.width + 2 * grow, height: w.height + 2 * grow)
    .intersection(PixelRect(x: 0, y: 0, width: photo.width, height: photo.height))
  var ring: [Double] = []
  for y in win.y..<win.maxY {
    for x in win.x..<win.maxX where x == win.x || y == win.y || x == win.maxX - 1 || y == win.maxY - 1 {
      ring.append(Double(photo.pixels[y * photo.width + x]))
    }
  }
  let background = median(ring)
  var sw = 0.0
  var sx = 0.0
  var sy = 0.0
  for y in win.y..<win.maxY {
    for x in win.x..<win.maxX {
      let v = Double(photo.pixels[y * photo.width + x]) - background
      sw += v
      sx += v * (Double(x) + 0.5)
      sy += v * (Double(y) + 0.5)
    }
  }
  guard sw > 0 else {
    return Point(x: Double(box.x) + Double(box.width) / 2, y: Double(box.y) + Double(box.height) / 2)
  }
  return Point(x: sx / sw, y: sy / sw)
}
