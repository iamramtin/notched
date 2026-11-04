// Stimuli as data: what to light on the panel for one trial, in linear light and panel pixels. The Measure app draws
// them through the display's transfer function; `render` gives the exact linear-light value of every pixel, which is
// what the simulated observer sees and what the app's drawing must match.
import Foundation

/// Positions are quantised to this step, so a boundary moves in equal sixteenths of a pixel.
public let stimulusStep = 1.0 / 16

public func quantised(_ v: Double) -> Double { (v / stimulusStep).rounded() * stimulusStep }

/// A shape filled with one linear-light level, antialiased by exact area coverage.
public struct Primitive: Equatable, Sendable {
  public let polygon: [Point<PanelPixels>]
  /// Linear light, 0 (black) to 1 (the panel's white at the session's brightness).
  public let level: Double
  public init(polygon: [Point<PanelPixels>], level: Double) {
    self.polygon = polygon
    self.level = level
  }

  public static func rect(_ r: Rect<PanelPixels>, level: Double) -> Primitive {
    Primitive(
      polygon: [
        Point(x: r.minX, y: r.minY), Point(x: r.maxX, y: r.minY), Point(x: r.maxX, y: r.maxY),
        Point(x: r.minX, y: r.maxY),
      ], level: level)
  }

  /// A rectangle `length` long along `axis` (a unit vector) and `width` across it, centred at `centre`.
  public static func bar(
    centre: Point<PanelPixels>, axis: Vector<PanelPixels>, length: Double, width: Double, level: Double
  ) -> Primitive {
    let a = axis * (length / 2)
    let b = Vector<PanelPixels>(dx: -axis.dy, dy: axis.dx) * (width / 2)
    let c = centre
    return Primitive(
      polygon: [
        Point(x: c.x - a.dx - b.dx, y: c.y - a.dy - b.dy), Point(x: c.x + a.dx - b.dx, y: c.y + a.dy - b.dy),
        Point(x: c.x + a.dx + b.dx, y: c.y + a.dy + b.dy), Point(x: c.x - a.dx + b.dx, y: c.y - a.dy + b.dy),
      ], level: level)
  }
}

/// A virtual housing drawn by switching subpixel channels off. Within `region`, every channel whose stripe lies wholly
/// on the housing side of an axis-aligned edge is off, so the edge cuts the panel's light the way a physical edge at
/// that position would. An edge across the stripes (normal ±x) must fall on a stripe boundary, a third of a pixel; an
/// edge along them (normal ±y) on a pixel boundary.
public struct SubpixelCut: Equatable, Sendable {
  /// The outward normal, ±x or ±y; the housing lies on the side it points away from.
  public let normal: Vector<PanelPixels>
  /// The edge's x for a ±x normal, its y for a ±y normal.
  public let edge: Double
  /// Pixels whose centres lie inside are affected.
  public let region: Rect<PanelPixels>

  public init(normal: Vector<PanelPixels>, edge: Double, region: Rect<PanelPixels>) {
    self.normal = normal
    self.edge = edge
    self.region = region
  }

  /// Whether channel `c` of pixel (i, j) is on.
  func lit(_ c: Int, _ i: Int, _ j: Int, layout: SubpixelLayout) -> Bool {
    let cx = Double(i) + 0.5
    let cy = Double(j) + 0.5
    guard cx >= region.minX, cx <= region.maxX, cy >= region.minY, cy <= region.maxY else { return true }
    let tol = 1e-9
    if normal.dy == 0 {
      let q = Double(layout.position(c))
      let lo = Double(i) + q / 3
      let hi = Double(i) + (q + 1) / 3
      return normal.dx > 0 ? hi > edge + tol : lo < edge - tol
    }
    return normal.dy > 0 ? Double(j + 1) > edge + tol : Double(j) < edge - tol
  }
}

/// What the panel shows for one trial: a background level, then primitives painted in order over it, then any
/// subpixel cuts.
public struct Stimulus: Equatable, Sendable {
  public var background: Double
  public var primitives: [Primitive]
  public var cuts: [SubpixelCut]
  public init(background: Double, primitives: [Primitive], cuts: [SubpixelCut] = []) {
    self.background = background
    self.primitives = primitives
    self.cuts = cuts
  }

  /// The smallest pixel rectangle holding every primitive.
  public var bounds: PixelRect {
    let pts = primitives.flatMap(\.polygon)
    guard let x0 = pts.map(\.x).min(), let x1 = pts.map(\.x).max(), let y0 = pts.map(\.y).min(),
      let y1 = pts.map(\.y).max()
    else { return PixelRect(x: 0, y: 0, width: 0, height: 0) }
    return PixelRect.enclosing(Rect<PanelPixels>(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
  }
}

/// The linear-light red, green, and blue levels of every pixel of `bounds`, row-major: the primitives as `render`
/// gives them, with the cuts' channels off.
public func renderChannels(_ s: Stimulus, bounds: PixelRect, layout: SubpixelLayout) -> [[Double]] {
  let grey = render(s, bounds: bounds)
  return grey.indices.map { k in
    let i = bounds.x + k % max(1, bounds.width)
    let j = bounds.y + k / max(1, bounds.width)
    return (0..<3).map { c in s.cuts.allSatisfy { $0.lit(c, i, j, layout: layout) } ? grey[k] : 0 }
  }
}

/// The luminance of every pixel of `bounds`, row-major, under `layout`: 1 for full white.
public func renderLuminance(_ s: Stimulus, bounds: PixelRect, layout: SubpixelLayout) -> [Double] {
  renderChannels(s, bounds: bounds, layout: layout).map { lv in (0..<3).reduce(0) { $0 + layout.weights[$1] * lv[$1] } }
}

/// The linear-light grey of every pixel of `bounds`, row-major, before any cuts: each primitive replaces what lies
/// under it in proportion to the area of the pixel it covers.
public func render(_ s: Stimulus, bounds: PixelRect) -> [Double] {
  var out = [Double](repeating: s.background, count: max(0, bounds.width * bounds.height))
  for p in s.primitives {
    let cov = rasterize(p.polygon, bounds: bounds)
    for i in out.indices where cov[i] > 0 { out[i] = out[i] * (1 - cov[i]) + p.level * cov[i] }
  }
  return out
}
