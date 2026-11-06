// Clearance: distance from any panel point to the cut-out, and the largest free rectangles beside and below it that
// keep a given distance from it. Both are exact for the contour's polygon.
import Foundation
import NotchedCore

/// Where a free rectangle lies relative to the cut-out.
public enum ClearanceSide: String, Sendable, CaseIterable {
  /// Between the panel's left edge and the cut-out, in the band from the panel's top edge down to the band height.
  case left
  /// Between the cut-out and the panel's right edge, in the same band.
  case right
  /// The full panel width below the cut-out.
  case below
}

/// The largest rectangle on one side of the cut-out that stays at least `clearance` px from it.
public struct FreeRectangle: Sendable {
  public let side: ClearanceSide
  public let rect: Rect<PanelPixels>
  public let clearance: Double
  public let status: ProfileStatus
  public let derivation: Derivation
}

extension NotchContour {
  /// The signed distance from `p` to the cut-out (negative inside), and the nearest point of its outline. The
  /// outline here is the region's: inside the cut-out, the panel's top edge is not part of it.
  public func distance(to p: Point<PanelPixels>) -> (distance: Double, nearest: Point<PanelPixels>) {
    let r = boundary.signedDistance(p.x, p.y)
    return (r.distance, Point(x: r.nearest.x, y: r.nearest.y))
  }

  /// The cut-out's depth: how far it reaches below the panel's top edge, px.
  public var depth: Double { curve.map(\.y).max() ?? 0 }

  /// The free rectangle on `side`, or nil when there is no room.
  /// - Parameters:
  ///   - clearance: the distance to keep from the cut-out, px.
  ///   - bandHeight: for `left` and `right`, the band's height from the panel's top edge; by default the depth.
  public func freeRectangle(_ side: ClearanceSide, clearance: Double, bandHeight: Double? = nil) throws
    -> FreeRectangle?
  {
    guard clearance >= 0, clearance.isFinite else { throw NotchedError(.usage, "clearance must be zero or more") }
    let band = bandHeight ?? depth
    guard band > 0, band <= panel.height else { throw NotchedError(.usage, "the band height must be within the panel") }
    let rect: Rect<PanelPixels>
    switch side {
    case .left:
      let x = reach(clearance: clearance, band: band, mirrored: false)
      guard x > panel.minX else { return nil }
      rect = Rect(x: panel.minX, y: 0, width: min(x, panel.maxX) - panel.minX, height: band)
    case .right:
      let x = -reach(clearance: clearance, band: band, mirrored: true)
      guard x < panel.maxX else { return nil }
      let x0 = max(x, panel.minX)
      rect = Rect(x: x0, y: 0, width: panel.maxX - x0, height: band)
    case .below:
      let y = depth + clearance
      guard y < panel.maxY else { return nil }
      rect = Rect(x: panel.minX, y: y, width: panel.width, height: panel.maxY - y)
    }
    var p: [String: JSONValue] = ["side": .string(side.rawValue), "clearance": .number(clearance)]
    if side != .below { p["bandHeight"] = .number(band) }
    return FreeRectangle(
      side: side, rect: rect, clearance: clearance, status: status, derivation: derivation("free-rectangle/1", p))
  }

  /// The free rectangles on every side that has room.
  public func freeRectangles(clearance: Double, bandHeight: Double? = nil) throws -> [FreeRectangle] {
    try ClearanceSide.allCases.compactMap { try freeRectangle($0, clearance: clearance, bandHeight: bandHeight) }
  }

  /// The smallest x (largest, negated, when mirrored) of the region grown by `clearance`, over the band
  /// 0 ≤ y ≤ band. Exact over each boundary segment: the grown region's leftmost point in the band comes from a
  /// boundary point at vertical distance u from the band, at x − √(clearance² − u²), which is convex along a segment.
  func reach(clearance c: Double, band: Double, mirrored: Bool) -> Double {
    var best = Double.infinity
    let n = region.count
    for k in 0..<n {
      var a = region[k]
      var b = region[(k + 1) % n]
      if mirrored {
        a.x = -a.x
        b.x = -b.x
      }
      // split at the band's edges so each piece lies above, inside, or below the band
      var cuts = [0.0, 1.0]
      for line in [0.0, band] where (a.y - line) * (b.y - line) < 0 { cuts.append((line - a.y) / (b.y - a.y)) }
      cuts.sort()
      for i in 0..<(cuts.count - 1) {
        let p0 = Point<PanelPixels>(x: a.x + (b.x - a.x) * cuts[i], y: a.y + (b.y - a.y) * cuts[i])
        let p1 = Point<PanelPixels>(x: a.x + (b.x - a.x) * cuts[i + 1], y: a.y + (b.y - a.y) * cuts[i + 1])
        let midY = (p0.y + p1.y) / 2
        if midY >= 0, midY <= band {
          best = min(best, p0.x - c, p1.x - c)
          continue
        }
        let edge = midY < 0 ? 0.0 : band
        let u0 = p0.y - edge
        let au = p1.y - p0.y
        let ax = p1.x - p0.x
        func g(_ t: Double) -> Double? {
          let u = u0 + au * t
          guard abs(u) <= c else { return nil }
          return p0.x + ax * t - (c * c - u * u).squareRoot()
        }
        var ts = [0.0, 1.0]
        if au != 0 {
          ts += [(-c - u0) / au, (c - u0) / au]
          let k = -ax / au
          let u = k * c / (1 + k * k).squareRoot()
          ts.append((u - u0) / au)
        }
        for t in ts where t >= 0 && t <= 1 {
          if let v = g(t) { best = min(best, v) }
        }
      }
    }
    return best
  }
}
