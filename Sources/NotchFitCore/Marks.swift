// Target marks: where the gold marks sit on the outline for the value the next key moves, at both mirrored places.
import Foundation
import NotchedCore

/// A place on the outline, with the unit direction pointing out of the cut-out there.
public struct TargetMark: Equatable, Sendable {
  public var point: Point<PanelPixels>
  public var outward: Vector<PanelPixels>
}

extension HandFit {
  /// The two marks for `target`: the right-hand one, then its mirror image.
  ///
  /// - width: the middle of a side;
  /// - depth: the bottom, halfway between the centre line and a corner;
  /// - corner radii: the corner's arc at 45°;
  /// - shoulder: the shoulder's arc at 45°.
  public func marks(for target: Target) -> [TargetMark] {
    let one: TargetMark
    switch target {
    case .width:
      one = TargetMark(point: Point(x: right, y: depth / 2), outward: Vector(dx: 1, dy: 0))
    case .depth:
      one = TargetMark(point: Point(x: centre + halfWidth / 2, y: depth), outward: Vector(dx: 0, dy: 1))
    case .cornerRadius, .cornerX, .cornerY, .squareness:
      let rx = cornerX
      let ry = cornerY
      if rx > 0, ry > 0 {
        let c = Point<PanelPixels>(x: right - rx, y: depth - ry)
        let k = 0.5.squareRoot()
        one = TargetMark(
          point: Point(x: c.x + rx * k, y: c.y + ry * k), outward: Vector(dx: k / rx, dy: k / ry).unit)
      } else {
        let k = 0.5.squareRoot()
        one = TargetMark(point: Point(x: right, y: depth), outward: Vector(dx: k, dy: k))
      }
    case .shoulder:
      if shoulder > 0 {
        let k = 0.5.squareRoot()
        one = TargetMark(
          point: Point(x: right + shoulder * (1 - k), y: shoulder * (1 - k)), outward: Vector(dx: k, dy: k))
      } else {
        one = TargetMark(point: Point(x: right, y: 0), outward: Vector(dx: 1, dy: 0))
      }
    }
    let mirror = TargetMark(
      point: Point(x: 2 * centre - one.point.x, y: one.point.y),
      outward: Vector(dx: -one.outward.dx, dy: one.outward.dy))
    return [one, mirror]
  }
}
