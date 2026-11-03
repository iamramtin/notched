// Typed coordinate spaces. A point carries its space in its type, and transforms are values from one space to
// another, so passing panel pixels where points are expected does not compile.
//
//   PanelPixels        the panel's native pixels, origin top-left, y down: where profiles live
//   FramebufferPixels  the current display mode's backing pixels, origin top-left, y down
//   DisplayPoints      the display's points, origin top-left, y down (ScreenCaptureKit, CGDisplayBounds-relative)
//   GlobalPoints       AppKit global coordinates, origin bottom-left of the main display, y up
//   ViewLocal          a view's own coordinates
//   PhotoPixels        a camera photo's pixels, origin top-left, y down
import Foundation

public protocol CoordinateSpace: Sendable {
  static var name: String { get }
}

public enum PanelPixels: CoordinateSpace { public static let name = "panel-px" }
public enum FramebufferPixels: CoordinateSpace { public static let name = "framebuffer-px" }
public enum DisplayPoints: CoordinateSpace { public static let name = "display-pt" }
public enum GlobalPoints: CoordinateSpace { public static let name = "global-pt" }
public enum ViewLocal: CoordinateSpace { public static let name = "view" }
public enum PhotoPixels: CoordinateSpace { public static let name = "photo-px" }

public struct Point<Space: CoordinateSpace>: Equatable, Hashable, Sendable, CustomStringConvertible {
  public var x: Double
  public var y: Double
  public init(x: Double, y: Double) {
    self.x = x
    self.y = y
  }
  public static func + (a: Point, b: Vector<Space>) -> Point { Point(x: a.x + b.dx, y: a.y + b.dy) }
  public static func - (a: Point, b: Point) -> Vector<Space> { Vector(dx: a.x - b.x, dy: a.y - b.y) }
  public func distance(to p: Point) -> Double { (self - p).length }
  public var description: String { "(\(x), \(y)) \(Space.name)" }
}

public struct Vector<Space: CoordinateSpace>: Equatable, Hashable, Sendable {
  public var dx: Double
  public var dy: Double
  public init(dx: Double, dy: Double) {
    self.dx = dx
    self.dy = dy
  }
  public var length: Double { (dx * dx + dy * dy).squareRoot() }
  public static func * (v: Vector, s: Double) -> Vector { Vector(dx: v.dx * s, dy: v.dy * s) }
  public func dot(_ o: Vector) -> Double { dx * o.dx + dy * o.dy }
  /// `self` scaled to length 1; zero stays zero.
  public var unit: Vector {
    let l = length
    return l > 0 ? Vector(dx: dx / l, dy: dy / l) : self
  }
}

public struct Rect<Space: CoordinateSpace>: Equatable, Hashable, Sendable {
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double
  public init(x: Double, y: Double, width: Double, height: Double) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }
  public var minX: Double { x }
  public var minY: Double { y }
  public var maxX: Double { x + width }
  public var maxY: Double { y + height }
}

/// An affine map `p -> (a·x + c·y + tx, b·x + d·y + ty)` from one space to another.
public struct Transform<From: CoordinateSpace, To: CoordinateSpace>: Equatable, Sendable {
  public var a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double

  public init(a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double) {
    self.a = a
    self.b = b
    self.c = c
    self.d = d
    self.tx = tx
    self.ty = ty
  }

  /// Scale each axis, then translate.
  public static func scale(_ sx: Double, _ sy: Double, then tx: Double = 0, _ ty: Double = 0) -> Transform {
    Transform(a: sx, b: 0, c: 0, d: sy, tx: tx, ty: ty)
  }

  public func apply(_ p: Point<From>) -> Point<To> {
    Point(x: a * p.x + c * p.y + tx, y: b * p.x + d * p.y + ty)
  }

  public func apply(_ v: Vector<From>) -> Vector<To> { Vector(dx: a * v.dx + c * v.dy, dy: b * v.dx + d * v.dy) }

  /// The bounding rectangle of `r`'s image; exact for axis-aligned transforms.
  public func apply(_ r: Rect<From>) -> Rect<To> {
    let corners = [
      apply(Point(x: r.minX, y: r.minY)), apply(Point(x: r.maxX, y: r.minY)),
      apply(Point(x: r.minX, y: r.maxY)), apply(Point(x: r.maxX, y: r.maxY)),
    ]
    let xs = corners.map(\.x)
    let ys = corners.map(\.y)
    return Rect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
  }

  /// `self`, then `next`.
  public func then<Next: CoordinateSpace>(_ next: Transform<To, Next>) -> Transform<From, Next> {
    Transform<From, Next>(
      a: next.a * a + next.c * b, b: next.b * a + next.d * b,
      c: next.a * c + next.c * d, d: next.b * c + next.d * d,
      tx: next.a * tx + next.c * ty + next.tx, ty: next.b * tx + next.d * ty + next.ty)
  }

  /// The inverse map; nil when singular.
  public var inverse: Transform<To, From>? {
    let det = a * d - b * c
    guard det != 0, det.isFinite else { return nil }
    return Transform<To, From>(
      a: d / det, b: -b / det, c: -c / det, d: a / det,
      tx: (c * ty - d * tx) / det, ty: (b * tx - a * ty) / det)
  }
}

/// A display in one mode: the panel's native pixels, the mode's framebuffer pixels, its size in points, and where
/// it sits in AppKit's global coordinates. Every transform between the display's spaces derives from these.
public struct DisplayGeometry: Equatable, Sendable {
  public var panelWidth: Int
  public var panelHeight: Int
  public var framebufferWidth: Int
  public var framebufferHeight: Int
  public var pointWidth: Double
  public var pointHeight: Double
  /// The display's bottom-left corner in AppKit global coordinates (NSScreen.frame.origin).
  public var globalOrigin: Point<GlobalPoints>

  public init(
    panelWidth: Int, panelHeight: Int, framebufferWidth: Int, framebufferHeight: Int, pointWidth: Double,
    pointHeight: Double, globalOrigin: Point<GlobalPoints> = Point(x: 0, y: 0)
  ) {
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    self.framebufferWidth = framebufferWidth
    self.framebufferHeight = framebufferHeight
    self.pointWidth = pointWidth
    self.pointHeight = pointHeight
    self.globalOrigin = globalOrigin
  }

  /// Framebuffer pixels per point.
  public var scale: Double { Double(framebufferWidth) / pointWidth }

  /// Whether the framebuffer is the panel's own size, so framebuffer pixels lie on panel pixels.
  public var isNative: Bool { framebufferWidth == panelWidth && framebufferHeight == panelHeight }

  public var panelToFramebuffer: Transform<PanelPixels, FramebufferPixels> {
    .scale(Double(framebufferWidth) / Double(panelWidth), Double(framebufferHeight) / Double(panelHeight))
  }

  public var framebufferToPoints: Transform<FramebufferPixels, DisplayPoints> {
    .scale(pointWidth / Double(framebufferWidth), pointHeight / Double(framebufferHeight))
  }

  /// The flip from top-left, y down, to AppKit's bottom-left, y up.
  public var pointsToGlobal: Transform<DisplayPoints, GlobalPoints> {
    Transform(a: 1, b: 0, c: 0, d: -1, tx: globalOrigin.x, ty: globalOrigin.y + pointHeight)
  }

  public var panelToPoints: Transform<PanelPixels, DisplayPoints> { panelToFramebuffer.then(framebufferToPoints) }
  public var panelToGlobal: Transform<PanelPixels, GlobalPoints> { panelToPoints.then(pointsToGlobal) }
}

/// A display's size in pixels: its size in points times its scale, rounded to whole pixels.
public func displayPixels(pointWidth: Double, pointHeight: Double, scale: Double) -> (width: Int, height: Int) {
  (Int((pointWidth * scale).rounded()), Int((pointHeight * scale).rounded()))
}
