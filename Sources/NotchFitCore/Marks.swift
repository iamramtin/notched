// Target marks: where the gold marks sit on the outline for the value the next key moves, at both mirrored places.
import Foundation
import NotchedCore

/// A place on the outline, with the unit direction pointing out of the cut-out there.
public struct TargetMark: Equatable, Sendable {
  public var point: Point<PanelPixels>
  public var outward: Vector<PanelPixels>
}

extension HandFit {
  /// The two marks for `target`: the right-hand one, then its mirror image. While the sides are apart, the focused
  /// side's alone (see `marks(for:side:)`); this returns the right side's and its mirror about the split.
  ///
  /// - width: the middle of a side;
  /// - depth: the bottom, halfway between the centre line and a corner;
  /// - corner radii: the corner's arc at 45°;
  /// - shoulder: the shoulder's arc at 45°.
  public func marks(for target: Target) -> [TargetMark] {
    let half = shape.isMirrored ? shape : shape.halves().right
    let one = rightMark(for: target, in: half)
    let mirror = TargetMark(
      point: Point(x: 2 * half.centre - one.point.x, y: one.point.y),
      outward: Vector(dx: -one.outward.dx, dy: one.outward.dy))
    return [one, mirror]
  }

  /// The mark for `target` on one side: the place its value moves, with the direction out of the cut-out there. The
  /// width's mark is the middle of the side, the depth's the bottom halfway between the split and the side.
  public func marks(for target: Target, side: Side) -> [TargetMark] {
    let halves = shape.halves()
    guard side == .left else { return [rightMark(for: target, in: halves.right)] }
    let one = rightMark(for: target, in: halves.left)
    return [
      TargetMark(
        point: Point(x: 2 * halves.left.centre - one.point.x, y: one.point.y),
        outward: Vector(dx: -one.outward.dx, dy: one.outward.dy))
    ]
  }

  /// The mark on the right-hand side of the mirrored notch `shape`.
  private func rightMark(for target: Target, in shape: NotchShape) -> TargetMark {
    let centre = shape.centre
    let halfWidth = shape.halfWidth
    let right = centre + halfWidth
    let depth = shape.depth
    switch target {
    case .width:
      return TargetMark(point: Point(x: right, y: depth / 2), outward: Vector(dx: 1, dy: 0))
    case .depth:
      return TargetMark(point: Point(x: centre + halfWidth / 2, y: depth), outward: Vector(dx: 0, dy: 1))
    case .cornerRadius, .cornerX, .cornerY, .squareness:
      let rx = shape.cornerX
      let ry = shape.cornerY
      let k = 0.5.squareRoot()
      if rx > 0, ry > 0 {
        let c = Point<PanelPixels>(x: right - rx, y: depth - ry)
        return TargetMark(
          point: Point(x: c.x + rx * k, y: c.y + ry * k), outward: Vector(dx: k / rx, dy: k / ry).unit)
      }
      return TargetMark(point: Point(x: right, y: depth), outward: Vector(dx: k, dy: k))
    case .shoulder:
      let shoulder = shape.shoulder
      if shoulder > 0 {
        let k = 0.5.squareRoot()
        return TargetMark(
          point: Point(x: right + shoulder * (1 - k), y: shoulder * (1 - k)), outward: Vector(dx: k, dy: k))
      }
      return TargetMark(point: Point(x: right, y: 0), outward: Vector(dx: 1, dy: 0))
    }
  }
}
