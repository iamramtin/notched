// NotchShape: the hand-fit outline as a function of five numbers, mirrored about a centre line. The contour, the
// pixel test, and the apron all come from it, so they cannot disagree.
import Foundation
import NotchedCore

/// A rectangle hanging from the panel's top edge, mirrored about `centre`. Its lower corners are quarter ellipses of
/// radii `cornerX` and `cornerY`; each upper corner flares outward into the top edge along a concave quarter circle of
/// radius `shoulder`, tangent to the top edge and to the side.
public struct NotchShape: Equatable, Sendable {
  /// The centre line's x, panel px.
  public var centre: Double
  /// From the centre line to a side, px.
  public var halfWidth: Double
  public var depth: Double
  public var cornerX: Double
  public var cornerY: Double
  public var shoulder: Double
  /// The lower corners' squareness: 2 is a quarter ellipse, larger is squarer, as in NotchedDesign's superellipse.
  public var exponent: Double

  public init(
    centre: Double, halfWidth: Double, depth: Double, cornerX: Double = 0, cornerY: Double = 0, shoulder: Double = 0,
    exponent: Double = 2
  ) {
    self.centre = centre
    self.halfWidth = halfWidth
    self.depth = depth
    self.cornerX = cornerX
    self.cornerY = cornerY
    self.shoulder = shoulder
    self.exponent = exponent
  }

  /// The left side's x.
  public var left: Double { centre - halfWidth }
  /// The right side's x.
  public var right: Double { centre + halfWidth }
  /// The distance between the sides.
  public var width: Double { 2 * halfWidth }

  /// The shape with every size grown by `distance` px (the corner radii too), and the shoulder replaced by `shoulder`.
  public func grown(by distance: Double, shoulder: Double) -> NotchShape {
    NotchShape(
      centre: centre, halfWidth: halfWidth + distance, depth: depth + distance, cornerX: cornerX + distance,
      cornerY: cornerY + distance, shoulder: shoulder, exponent: exponent)
  }

  /// Whether the point lies inside the cut-out. The sides, the bottom, and the top edge count as inside; the shoulder's
  /// arc is the boundary between them and the flare.
  public func contains(x: Double, y: Double) -> Bool {
    guard y >= 0, y <= depth else { return false }
    let dx = abs(x - centre)
    if dx > halfWidth {
      guard shoulder > 0, y < shoulder, dx <= halfWidth + shoulder else { return false }
      let ex = dx - (halfWidth + shoulder)
      let ey = y - shoulder
      return ex * ex + ey * ey >= shoulder * shoulder
    }
    if cornerX > 0, cornerY > 0, dx > halfWidth - cornerX, y > depth - cornerY {
      let ex = (dx - (halfWidth - cornerX)) / cornerX
      let ey = (y - (depth - cornerY)) / cornerY
      return pow(ex, exponent) + pow(ey, exponent) <= 1
    }
    return true
  }

  /// The pixel (`column`, `row`) is inside when its centre is.
  public func containsPixel(column: Int, row: Int) -> Bool { contains(x: Double(column) + 0.5, y: Double(row) + 0.5) }

  /// The right half of the outline, clockwise, from the centre line on the top edge to the centre line on the bottom.
  /// Consecutive points are at most `step` apart and no two coincide; the corners and the shoulder's ends are vertices.
  func rightHalf(step: Double) -> [Point<PanelPixels>] {
    var raw: [Point<PanelPixels>] = [
      Point(x: centre, y: 0), Point(x: right + shoulder, y: 0),
    ]
    func arc(cx: Double, cy: Double, rx: Double, ry: Double, exponent: Double, from a0: Double, to a1: Double) {
      let length = max(rx, ry) * abs(a1 - a0)
      let n = max(1, Int((length / step).rounded(.up)))
      for k in 0...n {
        let a = a0 + (a1 - a0) * Double(k) / Double(n)
        raw.append(
          Point(
            x: cx + rx * pow(abs(cos(a)), 2 / exponent) * (cos(a) < 0 ? -1 : 1),
            y: cy + ry * pow(abs(sin(a)), 2 / exponent) * (sin(a) < 0 ? -1 : 1)))
      }
    }
    if shoulder > 0 {
      arc(cx: right + shoulder, cy: shoulder, rx: shoulder, ry: shoulder, exponent: 2, from: -.pi / 2, to: -.pi)
    }
    if cornerX > 0, cornerY > 0 {
      arc(cx: right - cornerX, cy: depth - cornerY, rx: cornerX, ry: cornerY, exponent: exponent, from: 0, to: .pi / 2)
    } else {
      raw.append(Point(x: right, y: depth))
    }
    raw.append(Point(x: centre, y: depth))
    return densified(deduplicated(raw), step: step)
  }

  /// The right half of the outline for ordering, 0.25 px apart.
  var rightHalfPath: [Point<PanelPixels>] { rightHalf(step: 0.25) }

  /// The whole outline: closed (the last point joins the first), clockwise as seen on the panel, starting where the
  /// left shoulder meets the top edge, mirrored exactly about the centre line, and at most `step` between neighbours.
  public func contour(step: Double = 0.2) -> [Point<PanelPixels>] {
    let rightHalf = rightHalf(step: step)
    let mirrored = rightHalf.dropFirst().dropLast().reversed().map { Point<PanelPixels>(x: 2 * centre - $0.x, y: $0.y) }
    var ring = rightHalf + mirrored  // (centre, 0) ... (centre, depth) ... back towards (centre, 0)
    // start at the left end of the top edge, the first point of the left half
    let start = ring.indices.filter { ring[$0].y == 0 }.min { ring[$0].x < ring[$1].x }!
    ring = Array(ring[start...] + ring[..<start])
    return ring
  }

  /// The contour's polygon area, px².
  public var area: Double { abs(signedArea(contour())) }
}

private func deduplicated(_ pts: [Point<PanelPixels>]) -> [Point<PanelPixels>] {
  var out: [Point<PanelPixels>] = []
  for p in pts where out.last.map({ $0.distance(to: p) > 1e-6 }) ?? true { out.append(p) }
  return out
}

/// `pts` with extra points on any edge longer than `step`, so no two neighbours are further apart.
private func densified(_ pts: [Point<PanelPixels>], step: Double) -> [Point<PanelPixels>] {
  var out: [Point<PanelPixels>] = []
  for (i, a) in pts.enumerated() {
    out.append(a)
    guard i + 1 < pts.count else { break }
    let b = pts[i + 1]
    let n = Int((a.distance(to: b) / step).rounded(.up))
    if n > 1 {
      for k in 1..<n {
        let t = Double(k) / Double(n)
        out.append(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
      }
    }
  }
  return out
}
