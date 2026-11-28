// HoleModel: a closed rounded opening inside the panel, a circle or a stadium, as a function of a few numbers. The
// pixel test, the signed distance, and the outline all come from it, so they cannot disagree.
import Foundation
import NotchedCore

/// A rounded hole in the panel: a circle, or a stadium (two semicircles joined by straight sides).
///
/// The outline is a closed polygon, clockwise as seen on the panel (y down), whose vertices lie on the shape and whose
/// chords stay within `HoleModel.outlineTolerance` px of it.
public enum HoleModel: Equatable, Sendable {
  /// A circle of `radius` about `centre`.
  case circle(centre: Point<PanelPixels>, radius: Double)
  /// Two semicircles of `radius` joined by straight sides. `halfLength` runs from `centre` to each semicircle's
  /// centre along `angle` (radians, y down, from +x towards +y): 0 is horizontal, pi/2 is vertical. A `halfLength` of
  /// 0 is a circle, which `circle` states.
  case stadium(centre: Point<PanelPixels>, halfLength: Double, radius: Double, angle: Double)

  /// The farthest a chord of the outline lies from the shape, px.
  public static let outlineTolerance = 0.001

  /// The radius of the circle, or of each semicircle.
  public var radius: Double {
    switch self {
    case .circle(_, let radius), .stadium(_, _, let radius, _): radius
    }
  }

  /// The centre of the circle, or the middle of the stadium.
  public var centre: Point<PanelPixels> {
    switch self {
    case .circle(let centre, _), .stadium(let centre, _, _, _): centre
    }
  }

  /// This model, or a `profile` error naming what is wrong: a radius that is not above 0, a stadium half-length that
  /// is not above 0, or a value that is not finite.
  public func validated() throws -> HoleModel {
    func finite(_ values: Double...) -> Bool { values.allSatisfy(\.isFinite) }
    switch self {
    case .circle(let centre, let radius):
      guard finite(centre.x, centre.y, radius) else {
        throw NotchedError(.profile, "a circular hole needs finite values")
      }
      guard radius > 0 else { throw NotchedError(.profile, "a circular hole needs a radius above 0, not \(radius)") }
    case .stadium(let centre, let halfLength, let radius, let angle):
      guard finite(centre.x, centre.y, halfLength, radius, angle) else {
        throw NotchedError(.profile, "a stadium hole needs finite values")
      }
      guard radius > 0 else { throw NotchedError(.profile, "a stadium hole needs a radius above 0, not \(radius)") }
      guard halfLength > 0 else {
        throw NotchedError(
          .profile, "a stadium hole needs a half-length above 0, not \(halfLength); a circle is the circle case")
      }
    }
    return self
  }

  /// The enclosed area, px².
  public var area: Double {
    switch self {
    case .circle(_, let radius): Double.pi * radius * radius
    case .stadium(_, let halfLength, let radius, _): Double.pi * radius * radius + 4 * halfLength * radius
    }
  }

  /// The smallest rectangle holding the shape.
  public var bounds: Rect<PanelPixels> {
    switch self {
    case .circle(let c, let r):
      return Rect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
    case .stadium(let c, let l, let r, let angle):
      let hx = l * abs(cos(angle)) + r
      let hy = l * abs(sin(angle)) + r
      return Rect(x: c.x - hx, y: c.y - hy, width: 2 * hx, height: 2 * hy)
    }
  }

  /// The signed distance from `p` to the boundary, px: negative inside, 0 on it, positive outside. It is the distance
  /// to the circle's centre, or to the stadium's core segment, less the radius.
  public func distance(to p: Point<PanelPixels>) -> Double {
    switch self {
    case .circle(let c, let r):
      return p.distance(to: c) - r
    case .stadium(let c, let l, let r, let angle):
      let along = (p.x - c.x) * cos(angle) + (p.y - c.y) * sin(angle)
      let t = min(max(along, -l), l)
      let core = Point<PanelPixels>(x: c.x + t * cos(angle), y: c.y + t * sin(angle))
      return p.distance(to: core) - r
    }
  }

  /// Whether `p` is inside the shape or on its boundary.
  public func contains(_ p: Point<PanelPixels>) -> Bool { distance(to: p) <= 0 }

  /// The shape as a closed polygon: clockwise as seen on the panel, no vertex repeated, neighbours (the last and the
  /// first too) at most `step` apart, and no chord more than `outlineTolerance` from the shape. A circle starts at its
  /// top. A stadium starts at `centre - halfLength·u + radius·n`, with `u = (cos angle, sin angle)` and
  /// `n = (sin angle, -cos angle)`: the upper straight side's first end when horizontal.
  ///
  /// - Throws: a `profile` error when the model is not valid or `step` is not above 0.
  public func outline(step: Double = 0.2) throws -> Loop<PanelPixels> {
    _ = try validated()
    guard step.isFinite, step > 0 else { throw NotchedError(.profile, "the outline step must be above 0, not \(step)") }
    switch self {
    case .circle(let c, let r):
      // chords of 2π/n: the sagitta r(1 - cos(π/n)) stays within the tolerance, and the chord within the step
      let n = max(
        Int((2 * Double.pi * r / step).rounded(.up)),
        Int((Double.pi / acos(1 - min(Self.outlineTolerance / r, 1))).rounded(.up)), 8)
      return (0..<n).map { k in
        let a = -Double.pi / 2 + 2 * Double.pi * Double(k) / Double(n)
        return Point(x: c.x + r * cos(a), y: c.y + r * sin(a))
      }
    case .stadium(let c, let l, let r, let angle):
      let u = Vector<PanelPixels>(dx: cos(angle), dy: sin(angle))
      let n = Vector<PanelPixels>(dx: sin(angle), dy: -cos(angle))
      let halves = max(
        Int((Double.pi * r / step).rounded(.up)),
        Int((Double.pi / (2 * acos(1 - min(Self.outlineTolerance / r, 1)))).rounded(.up)), 4)
      let straights = max(1, Int((2 * l / step).rounded(.up)))
      let start = angleOf(n)
      var out: [Point<PanelPixels>] = []
      // straight, then the semicircle about the far centre, straight back, the semicircle about the near centre
      func straight(from a: Point<PanelPixels>, to b: Point<PanelPixels>) {
        for j in 0..<straights {
          let t = Double(j) / Double(straights)
          out.append(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
      }
      func semicircle(about m: Point<PanelPixels>, from a0: Double) {
        for i in 0..<halves {
          let a = a0 + Double.pi * Double(i) / Double(halves)
          out.append(Point(x: m.x + r * cos(a), y: m.y + r * sin(a)))
        }
      }
      let far = c + u * l
      let near = c + u * -l
      straight(from: near + n * r, to: far + n * r)
      semicircle(about: far, from: start)
      straight(from: far + n * -r, to: near + n * -r)
      semicircle(about: near, from: start + Double.pi)
      return out
    }
  }

  private func angleOf(_ v: Vector<PanelPixels>) -> Double { atan2(v.dy, v.dx) }
}
