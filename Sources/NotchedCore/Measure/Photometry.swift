// Occlusion photometry: the fraction of each panel pixel the shape hides, measured directly. The panel lights a sparse
// grid of single pixels (every `pitch`-th pixel in each direction, at one of pitch² phases); each lit pixel's light is
// summed over a small window in the photo, the dark frame subtracted, and divided by what the same pixel would give
// unhidden, predicted from reference pixels far from the shape. Over all phases every pixel near the edge is measured.
import Foundation

/// One phase of the single-pixel grid: panel pixels with x ≡ dx and y ≡ dy (mod pitch) are lit.
public struct GridPhase: Equatable, Hashable, Sendable {
  public let dx: Int
  public let dy: Int
  public let pitch: Int
  public init(dx: Int, dy: Int, pitch: Int = 4) {
    self.dx = dx
    self.dy = dy
    self.pitch = pitch
  }
  public static func all(pitch: Int = 4) -> [GridPhase] {
    (0..<pitch).flatMap { dy in (0..<pitch).map { dx in GridPhase(dx: dx, dy: dy, pitch: pitch) } }
  }
  public func lit(x: Int, y: Int) -> Bool {
    ((x % pitch) + pitch) % pitch == dx && ((y % pitch) + pitch) % pitch == dy
  }
}

/// The pattern: the lit area (the region grown by `margin`) and where reference pixels may be, at least
/// `referenceClearance` panel pixels outside the start contour.
public struct PhotometryLayout: Equatable, Sendable {
  public let area: PixelRect
  public let referenceClearance: Double
  public init(area: PixelRect, referenceClearance: Double) {
    self.area = area
    self.referenceClearance = referenceClearance
  }
}

/// The occlusion measured at one panel pixel.
public struct MeasuredCoverage: Equatable, Sendable {
  public let x: Int
  public let y: Int
  public let value: Double
  public let sigma: Double
  public init(x: Int, y: Int, value: Double, sigma: Double) {
    self.x = x
    self.y = y
    self.value = value
    self.sigma = sigma
  }
}

public struct PhotometryOptions: Equatable, Sendable {
  /// Half-size of the summing window around each lit pixel's image, in panel pixels.
  public var window: Double = 1.5
  public init() {}
}

/// The coverage of every lit, non-reference pixel in `phase`'s photo of one channel. `distance(x, y)` is the pixel
/// centre's distance from the start contour, positive outside: pixels farther out than the layout's clearance are
/// references, and the unhidden signal at any pixel is a quadratic surface fitted to them. `dark` is the same view
/// with the panel black.
public func phaseCoverage(
  photo: Luma, dark: Luma?, phase: GridPhase, layout: PhotometryLayout,
  homography h: Homography<PanelPixels, PhotoPixels>,
  lens: RadialDistortion? = nil, distance: (Int, Int) -> Double, options: PhotometryOptions = PhotometryOptions()
) throws -> [MeasuredCoverage] {
  let a = layout.area
  func signal(_ x: Int, _ y: Int) -> Double {
    // sum the window's photo pixels, the window being the image of a panel square around the pixel centre
    let centre = Point<PanelPixels>(x: Double(x) + 0.5, y: Double(y) + 0.5)
    let corners = [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)].map { (sx, sy) -> Point<PhotoPixels> in
      let q = h.apply(Point(x: centre.x + sx * options.window, y: centre.y + sy * options.window))
      return lens?.distort(q) ?? q
    }
    let u0 = max(0, Int(corners.map(\.x).min()!.rounded(.down)))
    let u1 = min(photo.width - 1, Int(corners.map(\.x).max()!.rounded(.up)))
    let v0 = max(0, Int(corners.map(\.y).min()!.rounded(.down)))
    let v1 = min(photo.height - 1, Int(corners.map(\.y).max()!.rounded(.up)))
    guard u0 <= u1, v0 <= v1 else { return 0 }
    var s = 0.0
    for v in v0...v1 {
      for u in u0...u1 {
        s += Double(photo.pixels[v * photo.width + u]) - Double(dark?.pixels[v * photo.width + u] ?? 0)
      }
    }
    return s
  }
  var refs: [(x: Double, y: Double, s: Double)] = []
  var targets: [(x: Int, y: Int, s: Double)] = []
  for y in a.y..<a.maxY {
    for x in a.x..<a.maxX where phase.lit(x: x, y: y) {
      let d = distance(x, y)
      let s = signal(x, y)
      if d >= layout.referenceClearance { refs.append((Double(x), Double(y), s)) } else { targets.append((x, y, s)) }
    }
  }
  guard refs.count >= 12 else {
    throw MeasureError.evidence(
      "phase \(phase.dx),\(phase.dy) has \(refs.count) reference pixels; 12 or more are needed")
  }
  // unhidden signal: least-squares quadratic in normalised panel coordinates
  let cx = Double(a.x) + Double(a.width) / 2
  let cy = Double(a.y) + Double(a.height) / 2
  let sx = max(1, Double(a.width) / 2)
  let sy = max(1, Double(a.height) / 2)
  func basis(_ x: Double, _ y: Double) -> [Double] {
    let u = (x - cx) / sx
    let v = (y - cy) / sy
    return [1, u, v, u * u, u * v, v * v]
  }
  var ata = [[Double]](repeating: [Double](repeating: 0, count: 6), count: 6)
  var atb = [Double](repeating: 0, count: 6)
  for r in refs {
    let b = basis(r.x, r.y)
    for i in 0..<6 {
      atb[i] += b[i] * r.s
      for j in 0..<6 { ata[i][j] += b[i] * b[j] }
    }
  }
  guard let coef = solveLinear(ata, atb) else {
    throw MeasureError.evidence("reference pixels do not fix the unhidden signal")
  }
  func predicted(_ x: Double, _ y: Double) -> Double { zip(basis(x, y), coef).reduce(0) { $0 + $1.0 * $1.1 } }
  let residuals = refs.map { $0.s / predicted($0.x, $0.y) - 1 }
  let sigma = (residuals.reduce(0) { $0 + $1 * $1 } / Double(max(1, residuals.count - 6))).squareRoot()
  return targets.map { t in
    let s0 = predicted(Double(t.x), Double(t.y))
    let visible = s0 > 0 ? t.s / s0 : 0
    return MeasuredCoverage(x: t.x, y: t.y, value: min(1, max(0, 1 - visible)), sigma: sigma)
  }
}

/// Coverage per channel averaged: with RAW colour channels, each channel sees only its own subpixels, so averaging
/// channel coverages weighs every subpixel equally, where luminance would weigh green most. Every channel must list
/// the same pixels.
public func combineChannels(_ channels: [[MeasuredCoverage]]) throws -> [MeasuredCoverage] {
  guard let first = channels.first else { return [] }
  let keyed = try channels.map { list -> [Int64: MeasuredCoverage] in
    var d: [Int64: MeasuredCoverage] = [:]
    for c in list { d[Int64(c.y) << 32 | Int64(c.x)] = c }
    guard d.count == first.count else { throw MeasureError.input("channels list different pixels") }
    return d
  }
  return try first.map { c in
    let k = Int64(c.y) << 32 | Int64(c.x)
    let all = try keyed.map { d -> MeasuredCoverage in
      guard let v = d[k] else { throw MeasureError.input("channels list different pixels") }
      return v
    }
    let n = Double(all.count)
    return MeasuredCoverage(
      x: c.x, y: c.y, value: all.reduce(0) { $0 + $1.value } / n,
      sigma: (all.reduce(0) { $0 + $1.sigma * $1.sigma }).squareRoot() / n)
  }
}

/// A coverage map over `area` from measured pixels; pixels not measured take `fill(x, y)` (1 inside the start contour,
/// 0 outside, typically).
public struct CoverageMap: Sendable {
  public let area: PixelRect
  public let values: [Double]

  public init(area: PixelRect, measured: [MeasuredCoverage], fill: (Int, Int) -> Double) {
    self.area = area
    var v = [Double](repeating: .nan, count: area.width * area.height)
    for m in measured where m.x >= area.x && m.x < area.maxX && m.y >= area.y && m.y < area.maxY {
      v[(m.y - area.y) * area.width + (m.x - area.x)] = m.value
    }
    for y in 0..<area.height {
      for x in 0..<area.width where v[y * area.width + x].isNaN { v[y * area.width + x] = fill(area.x + x, area.y + y) }
    }
    values = v
  }

  public func value(_ x: Int, _ y: Int) -> Double {
    let cx = min(area.maxX - 1, max(area.x, x))
    let cy = min(area.maxY - 1, max(area.y, y))
    return values[(cy - area.y) * area.width + (cx - area.x)]
  }

  /// The visible fraction as a panel field, bilinear between pixel centres: integrating it along a line across a
  /// straight edge gives the edge's position exactly, since the pixels box-filter the edge and bilinear
  /// interpolation is symmetric.
  public var field: PanelField {
    let copy = self
    return { p in
      let fx = p.x - 0.5
      let fy = p.y - 0.5
      let x0 = Int(fx.rounded(.down))
      let y0 = Int(fy.rounded(.down))
      let tx = fx - Double(x0)
      let ty = fy - Double(y0)
      let top = copy.value(x0, y0) * (1 - tx) + copy.value(x0 + 1, y0) * tx
      let bottom = copy.value(x0, y0 + 1) * (1 - tx) + copy.value(x0 + 1, y0 + 1) * tx
      return 1 - (top * (1 - ty) + bottom * ty)
    }
  }
}
