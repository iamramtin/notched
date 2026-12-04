// Clearance: distance from any panel point to the cut-out, and the largest free rectangles beside and below it that
// keep a given distance from it. Both are exact for the contour's polygon.
import Foundation
import NotchedCore

/// Where a free rectangle lies relative to the cut-out.
///
/// A notch on the top edge has `left`, `right` and `below`. A hole inside the panel has all four, so the rectangles
/// ring it: `above`, `left` and `right`, and `below`, each at least the clearance from it.
public enum ClearanceSide: String, Sendable, CaseIterable {
  /// A notch: between the panel's left edge and the cut-out, in the band from the panel's top edge down to the band
  /// height. A hole: between the panel's left edge and the hole, in the band from the clearance above the hole to the
  /// clearance below it.
  case left
  /// Between the cut-out and the panel's right edge, in the same band as `left`.
  case right
  /// The full panel width below the cut-out.
  case below
  /// A hole only: the full panel width above the hole, from the panel's top edge down to the clearance above the
  /// hole. A notch meets the top edge, so it has nothing above it. Added after `below`, so the order of `allCases`
  /// for a notch is unchanged.
  case above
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

  /// The free rectangle on `side`, or nil when there is no room. `left` and `right` are also nil when the band misses
  /// the cut-out grown by the clearance, since nothing then limits them.
  /// - Parameters:
  ///   - clearance: the distance to keep from the cut-out, px.
  ///   - bandHeight: for `left` and `right`, the band's height from the panel's top edge; by default the depth for a
  ///     notch, and for a hole the band from `clearance` above the hole to `clearance` below it.
  public func freeRectangle(_ side: ClearanceSide, clearance: Double, bandHeight: Double? = nil) throws
    -> FreeRectangle?
  {
    guard clearance >= 0, clearance.isFinite else { throw NotchedError(.usage, "clearance must be zero or more") }
    if let bandHeight {
      guard bandHeight > 0, bandHeight <= panel.height else {
        throw NotchedError(.usage, "the band height must be within the panel")
      }
    }
    return try freeRectangle(side, clearance: clearance, resolvedBand: bandHeight.map { 0...$0 })
  }

  /// The free rectangle on `side`, with `left` and `right` taken over the band of y values `band`, or nil when there
  /// is no room.
  /// - Parameters:
  ///   - clearance: the distance to keep from the cut-out, px.
  ///   - band: for `left` and `right`, the y range they cover, within the panel.
  public func freeRectangle(_ side: ClearanceSide, clearance: Double, band: ClosedRange<Double>) throws
    -> FreeRectangle?
  {
    return try freeRectangle(side, clearance: clearance, resolvedBand: band)
  }

  private func freeRectangle(_ side: ClearanceSide, clearance: Double, resolvedBand: ClosedRange<Double>?) throws
    -> FreeRectangle?
  {
    guard clearance >= 0, clearance.isFinite else { throw NotchedError(.usage, "clearance must be zero or more") }
    let extent = verticalExtent
    let band =
      resolvedBand
      ?? (isClosed
        ? max(0, extent.lowerBound - clearance)...min(panel.height, extent.upperBound + clearance) : 0...depth)
    guard band.lowerBound >= 0, band.upperBound <= panel.height, band.lowerBound < band.upperBound else {
      throw NotchedError(.usage, "the band height must be within the panel")
    }
    let rect: Rect<PanelPixels>
    switch side {
    case .left:
      let x = reach(clearance: clearance, from: band.lowerBound, to: band.upperBound, mirrored: false)
      guard x.isFinite, x > panel.minX else { return nil }
      rect = Rect(
        x: panel.minX, y: band.lowerBound, width: min(x, panel.maxX) - panel.minX,
        height: band.upperBound - band.lowerBound)
    case .right:
      let x = -reach(clearance: clearance, from: band.lowerBound, to: band.upperBound, mirrored: true)
      guard x.isFinite, x < panel.maxX else { return nil }
      let x0 = max(x, panel.minX)
      rect = Rect(
        x: x0, y: band.lowerBound, width: panel.maxX - x0, height: band.upperBound - band.lowerBound)
    case .below:
      let y = depth + clearance
      guard y < panel.maxY else { return nil }
      rect = Rect(x: panel.minX, y: y, width: panel.width, height: panel.maxY - y)
    case .above:
      let y = extent.lowerBound - clearance
      guard isClosed, y > panel.minY else { return nil }
      rect = Rect(x: panel.minX, y: panel.minY, width: panel.width, height: min(y, panel.maxY) - panel.minY)
    }
    var p: [String: JSONValue] = ["side": .string(side.rawValue), "clearance": .number(clearance)]
    if side == .left || side == .right {
      // a band that starts below the panel's top edge states its bottom, not a height: `bandHeight` stays the band's
      // extent from y = 0, so a record never names the bottom y as a height
      if isClosed || band.lowerBound != 0 {
        p["bandBottom"] = .number(band.upperBound)
      } else {
        p["bandHeight"] = .number(band.upperBound)
      }
      if band.lowerBound != 0 { p["bandTop"] = .number(band.lowerBound) }
    }
    return FreeRectangle(
      side: side, rect: rect, clearance: clearance, status: status, derivation: derivation("free-rectangle/1", p))
  }

  /// The free rectangles on every side that has room.
  public func freeRectangles(clearance: Double, bandHeight: Double? = nil) throws -> [FreeRectangle] {
    try ClearanceSide.allCases.compactMap { try freeRectangle($0, clearance: clearance, bandHeight: bandHeight) }
  }

  /// The smallest x (largest, negated, when mirrored) of the region grown by `clearance`, over the band
  /// `top` ≤ y ≤ `bottom`. Exact over each boundary segment: the grown region's leftmost point in the band comes from a
  /// boundary point at vertical distance u from the band, at x − √(clearance² − u²), which is convex along a segment.
  func reach(clearance c: Double, from top: Double, to bottom: Double, mirrored: Bool) -> Double {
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
      for line in [top, bottom] where (a.y - line) * (b.y - line) < 0 { cuts.append((line - a.y) / (b.y - a.y)) }
      cuts.sort()
      for i in 0..<(cuts.count - 1) {
        let p0 = Point<PanelPixels>(x: a.x + (b.x - a.x) * cuts[i], y: a.y + (b.y - a.y) * cuts[i])
        let p1 = Point<PanelPixels>(x: a.x + (b.x - a.x) * cuts[i + 1], y: a.y + (b.y - a.y) * cuts[i + 1])
        let midY = (p0.y + p1.y) / 2
        if midY >= top, midY <= bottom {
          best = min(best, p0.x - c, p1.x - c)
          continue
        }
        let edge = midY < top ? top : bottom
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
