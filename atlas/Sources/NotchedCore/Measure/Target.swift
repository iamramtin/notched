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

/// The layout's fiducials in a photo, in the layout's order. Bright regions are found as Shot's method does (the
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
