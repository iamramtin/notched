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

/// What the panel shows for one trial: a background level, then primitives painted in order over it.
public struct Stimulus: Equatable, Sendable {
  public var background: Double
  public var primitives: [Primitive]
  public init(background: Double, primitives: [Primitive]) {
    self.background = background
    self.primitives = primitives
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

/// The linear-light value of every pixel of `bounds`, row-major: each primitive replaces what lies under it in
/// proportion to the area of the pixel it covers.
public func render(_ s: Stimulus, bounds: PixelRect) -> [Double] {
  var out = [Double](repeating: s.background, count: max(0, bounds.width * bounds.height))
  for p in s.primitives {
    let cov = rasterize(p.polygon, bounds: bounds)
    for i in out.indices where cov[i] > 0 { out[i] = out[i] * (1 - cov[i]) + p.level * cov[i] }
  }
  return out
}
