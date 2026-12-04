// HandFit: the numbers a person sets, and the limits they keep to. The centre line is fixed at the middle of the panel.
// The sides are mirrored about it until a person sets them apart; then each side keeps its own edge, lower corner,
// and shoulder.
import Foundation
import NotchedCore
import NotchedDesign

/// The version recorded for an outline the first release of the tool could draw: a notch with its sides mirrored.
public let notchFitVersion = "0.1.0"

/// The version recorded for an outline only this release draws: a notch whose sides differ, or a hole.
public let handFitVersion = "0.2.0"

/// Whether a fit's sides are tied together or set separately.
public enum Sides: Equatable, Sendable {
  /// Both sides take every value; the notch is symmetric about the centre line.
  case mirrored
  /// Each side keeps its own edge, lower corner, and shoulder.
  case apart
}

/// One side of the notch.
public enum Side: Equatable, Sendable {
  case left, right

  public var other: Side { self == .left ? .right : .left }
}

/// A hand fit of the notch on one panel. Values are whole pixels as the keys and the pointer set them.
///
/// `halfWidth`, `cornerX`, `cornerY`, and `shoulder` are both sides' values while `sides` is `mirrored` and the right
/// side's while it is `apart`; `values(of:)` gives either side's in both states.
public struct HandFit: Equatable, Sendable {
  public let panelWidth: Int
  public let panelHeight: Int
  /// From the centre line to a side, px.
  public private(set) var halfWidth: Double
  public private(set) var depth: Double
  /// The lower corners' radii, px. Equal while `circular`.
  public private(set) var cornerX: Double
  public private(set) var cornerY: Double
  /// Whether the corner radii are linked into one.
  public private(set) var circular: Bool
  /// The quarter-round shoulder's radius, px; 0 is the minimum.
  public private(set) var shoulder: Double
  /// The lower corners' squareness: 2 is round, larger is squarer, in tenths.
  public private(set) var exponent: Double
  /// The left side's own values while the sides are apart; nil while mirrored.
  private var apartLeft: NotchShape.Side?

  /// The centre line's x, panel px: fixed at the middle of the panel.
  public var centre: Double { Double(panelWidth) / 2 }
  /// Whether the sides are mirrored or apart.
  public var sides: Sides { apartLeft == nil ? .mirrored : .apart }
  /// The distance between the sides, px.
  public var width: Double { sides == .mirrored ? 2 * halfWidth : right - left }
  public var left: Double { centre - values(of: .left).halfWidth }
  public var right: Double { centre + halfWidth }

  /// One side's own values: the right side's are the scalars above.
  public func values(of side: Side) -> NotchShape.Side {
    side == .right ? rightValues : (apartLeft ?? rightValues)
  }

  private var rightValues: NotchShape.Side {
    get { NotchShape.Side(halfWidth: halfWidth, cornerX: cornerX, cornerY: cornerY, shoulder: shoulder) }
    set {
      halfWidth = newValue.halfWidth
      cornerX = newValue.cornerX
      cornerY = newValue.cornerY
      shoulder = newValue.shoulder
    }
  }

  /// The shape the values describe.
  public var shape: NotchShape {
    guard let apartLeft else {
      return NotchShape(
        centre: centre, halfWidth: halfWidth, depth: depth, cornerX: cornerX, cornerY: cornerY, shoulder: shoulder,
        exponent: exponent)
    }
    return NotchShape(centre: centre, leftSide: apartLeft, rightSide: rightValues, depth: depth, exponent: exponent)
  }

  /// A fit with the given box and no corners or shoulders, kept within the limits.
  public init(panelWidth: Int, panelHeight: Int, halfWidth: Double, depth: Double) {
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    self.halfWidth = halfWidth
    self.depth = depth
    cornerX = 0
    cornerY = 0
    circular = true
    shoulder = 0
    exponent = Self.roundExponent
    clamp()
  }

  public static let roundExponent = 2.0
  public static let exponentRange = 2.0...6.0

  // MARK: limits

  /// The widest half-width: the shoulder must stay on the panel. While the sides are apart, the right side's.
  public var maximumHalfWidth: Double { (centre - shoulder).rounded(.down) }
  /// The widest half-width of one side: its own shoulder must stay on the panel.
  public func maximumHalfWidth(of side: Side) -> Double { (centre - values(of: side).shoulder).rounded(.down) }
  public var maximumDepth: Double { Double(panelHeight) }
  /// The largest x radius while mirrored: the corner may not pass the centre line. While the sides are apart, the
  /// limit of one side is `maximumCornerX(of:)`.
  public var maximumCornerX: Double { halfWidth }
  /// The largest y radius: below the shoulder's end, as NotchedDesign's fit model requires.
  public var maximumCornerY: Double { depth - shoulder }
  /// The largest radius while circular.
  public var maximumCircularCorner: Double { min(maximumCornerX, maximumCornerY) }
  /// The largest shoulder: half the depth, and clear of the lower corners.
  public var maximumShoulder: Double { max(0, min(depth / 2, depth - cornerY)) }

  /// The largest x radius of one side: the two corners may not overlap along the bottom.
  public func maximumCornerX(of side: Side) -> Double {
    guard sides == .apart else { return maximumCornerX }
    return max(0, width - values(of: side.other).cornerX)
  }
  /// The largest y radius of one side: below its shoulder's end.
  public func maximumCornerY(of side: Side) -> Double { depth - values(of: side).shoulder }
  /// The largest shoulder of one side: half the depth, and clear of its lower corner.
  public func maximumShoulder(of side: Side) -> Double {
    max(0, min(depth / 2, depth - values(of: side).cornerY))
  }

  /// Brings every value into its limits; the box first, then what hangs from it.
  private mutating func clamp() {
    guard apartLeft != nil else { return clampMirrored() }
    clampApart(setting: .right)
  }

  private mutating func clampMirrored() {
    depth = min(max(depth.rounded(), 1), maximumDepth)
    shoulder = min(max(shoulder.rounded(), 0), depth / 2)
    halfWidth = min(max(halfWidth.rounded(), 1), maximumHalfWidth)
    cornerX = min(max(cornerX.rounded(), 0), maximumCornerX)
    cornerY = min(max(cornerY.rounded(), 0), maximumCornerY)
    if circular {
      let r = min(max(cornerX, cornerY), maximumCircularCorner)
      cornerX = r
      cornerY = r
    }
    shoulder = min(shoulder, maximumShoulder)
  }

  /// The same limits for sides that differ: each side's shoulder stays on the panel, the sides are at least 1 px
  /// apart, the corners do not overlap, and what hangs from a side stays within that side's own box. `side` is the
  /// side being set: it gives way where the two sides compete for the same room.
  private mutating func clampApart(setting side: Side) {
    guard var left = apartLeft else { return }
    var right = rightValues
    depth = min(max(depth.rounded(), 1), maximumDepth)
    func rounded(_ v: inout NotchShape.Side) {
      v.shoulder = min(max(v.shoulder.rounded(), 0), depth / 2)
      v.halfWidth = v.halfWidth.rounded()
      v.cornerX = max(v.cornerX.rounded(), 0)
      v.cornerY = min(max(v.cornerY.rounded(), 0), depth - v.shoulder)
    }
    rounded(&left)
    rounded(&right)
    left.halfWidth = min(left.halfWidth, (centre - left.shoulder).rounded(.down))
    right.halfWidth = min(right.halfWidth, (centre - right.shoulder).rounded(.down))
    // at least 1 px between the sides: the side being set gives way
    if side == .left {
      left.halfWidth = max(left.halfWidth, 1 - right.halfWidth)
    } else {
      right.halfWidth = max(right.halfWidth, 1 - left.halfWidth)
    }
    let width = left.halfWidth + right.halfWidth
    left.cornerX = min(left.cornerX, width)
    right.cornerX = min(right.cornerX, width)
    if side == .left {
      left.cornerX = min(left.cornerX, width - right.cornerX)
    } else {
      right.cornerX = min(right.cornerX, width - left.cornerX)
    }
    if circular {
      func link(_ v: inout NotchShape.Side, otherCornerX: Double) {
        let r = min(max(v.cornerX, v.cornerY), min(max(0, width - otherCornerX), depth - v.shoulder))
        v.cornerX = r
        v.cornerY = r
      }
      if side == .left {
        link(&left, otherCornerX: right.cornerX)
        link(&right, otherCornerX: left.cornerX)
      } else {
        link(&right, otherCornerX: left.cornerX)
        link(&left, otherCornerX: right.cornerX)
      }
    }
    left.shoulder = min(left.shoulder, max(0, min(depth / 2, depth - left.cornerY)))
    right.shoulder = min(right.shoulder, max(0, min(depth / 2, depth - right.cornerY)))
    apartLeft = left
    rightValues = right
  }

  // MARK: setters

  /// Applies `change` to the right side's values, and to the left side's too while the sides are apart.
  private mutating func both(_ change: (inout NotchShape.Side) -> Void) {
    var right = rightValues
    change(&right)
    rightValues = right
    if var left = apartLeft {
      change(&left)
      apartLeft = left
    }
  }

  /// Sets the half-width of both sides.
  public mutating func setHalfWidth(_ value: Double) {
    both { $0.halfWidth = value }
    clamp()
  }

  public mutating func setDepth(_ value: Double) {
    depth = value
    clamp()
  }

  /// Sets the x radius; while circular, both radii. Applies to both sides.
  public mutating func setCornerX(_ value: Double) {
    let circular = circular
    both {
      $0.cornerX = value
      if circular { $0.cornerY = value }
    }
    clamp()
  }

  /// Sets the y radius; while circular, both radii. Applies to both sides.
  public mutating func setCornerY(_ value: Double) {
    let circular = circular
    both {
      $0.cornerY = value
      if circular { $0.cornerX = value }
    }
    clamp()
  }

  /// Sets both radii to one value and links them. Applies to both sides.
  public mutating func setCircularCorner(_ value: Double) {
    circular = true
    both {
      $0.cornerX = value
      $0.cornerY = value
    }
    clamp()
  }

  /// Links the radii into the larger of the two, or unlinks them keeping their values.
  public mutating func toggleCircular() {
    circular.toggle()
    clamp()
  }

  /// Sets the shoulder, stopping at 0 and at `maximumShoulder`. Applies to both sides.
  public mutating func setShoulder(_ value: Double) {
    if apartLeft == nil {
      shoulder = min(max(value.rounded(), 0), maximumShoulder)
    } else {
      setShoulder(value, side: .left)
      setShoulder(value, side: .right)
    }
  }

  /// Sets the corners' squareness, in tenths within `exponentRange`.
  public mutating func setExponent(_ value: Double) {
    let tenths = (value * 10).rounded() / 10
    exponent = min(max(tenths, Self.exponentRange.lowerBound), Self.exponentRange.upperBound)
  }

  // MARK: setters for one side

  /// Sets the sides apart: both start from the values they have now.
  public mutating func split() {
    guard apartLeft == nil else { return }
    apartLeft = rightValues
  }

  /// Ties the sides together again: both take `side`'s values.
  public mutating func mirror(from side: Side) {
    let kept = values(of: side)
    rightValues = kept
    apartLeft = nil
    clamp()
  }

  private mutating func set(_ side: Side, _ change: (inout NotchShape.Side) -> Void) {
    guard apartLeft != nil else { return }
    if side == .left {
      var v = apartLeft!
      change(&v)
      apartLeft = v
    } else {
      var v = rightValues
      change(&v)
      rightValues = v
    }
    clampApart(setting: side)
  }

  /// Puts one side's edge at panel x `x`.
  public mutating func setEdge(_ side: Side, x: Double) {
    let centre = centre
    set(side) { $0.halfWidth = side == .left ? centre - x : x - centre }
  }

  /// Sets one side's half-width: its edge's distance from the centre line.
  public mutating func setHalfWidth(_ value: Double, side: Side) { set(side) { $0.halfWidth = value } }

  /// Sets one side's x radius; while circular, both radii.
  public mutating func setCornerX(_ value: Double, side: Side) {
    let circular = circular
    set(side) {
      $0.cornerX = value
      if circular { $0.cornerY = value }
    }
  }

  /// Sets one side's y radius; while circular, both radii.
  public mutating func setCornerY(_ value: Double, side: Side) {
    let circular = circular
    set(side) {
      $0.cornerY = value
      if circular { $0.cornerX = value }
    }
  }

  /// Sets one side's radii to one value and links them.
  public mutating func setCircularCorner(_ value: Double, side: Side) {
    circular = true
    set(side) {
      $0.cornerX = value
      $0.cornerY = value
    }
  }

  /// Sets one side's shoulder, stopping at 0 and at that side's `maximumShoulder(of:)`.
  public mutating func setShoulder(_ value: Double, side: Side) {
    guard apartLeft != nil else { return setShoulder(value) }
    let limit = maximumShoulder(of: side)
    set(side) { $0.shoulder = min(max(value.rounded(), 0), limit) }
  }

  // MARK: start

  /// The box NotchFit starts from when no seed exists: the reported width and depth, recentred on the panel's centre
  /// line. `reported` is the rectangle macOS reports, in points; `scale` converts to panel px.
  public static func start(
    panelWidth: Int, panelHeight: Int, reported: Rect<DisplayPoints>, scale: Double
  ) -> HandFit {
    HandFit(
      panelWidth: panelWidth, panelHeight: panelHeight, halfWidth: (reported.width * scale / 2).rounded(),
      depth: (reported.maxY * scale).rounded())
  }

  /// The fit an existing seed describes. A seed NotchFit saved with its sides apart gives that fit back exactly (see
  /// `apart(from:)`). Any other seed gives its two-radius model fitted to the contour, recentred on the panel's centre
  /// line, with circular corners, sides mirrored. Nil when the seed's contour does not suit the model.
  public static func start(from seed: Profile) -> HandFit? {
    start(reading: seed).fit
  }

  /// `start(from:)` and `isUnreadableApart(_:)` together, reading the seed's sides once: the fit a seed describes (nil
  /// when its contour does not suit the model), and whether the seed was saved apart but could not be rebuilt.
  public static func start(reading seed: Profile) -> (fit: HandFit?, unreadableApart: Bool) {
    if let apart = apart(from: seed) { return (apart, false) }
    return (mirroredStart(from: seed), wasSavedApart(seed))
  }

  /// The two-radius model fitted to the seed's contour, recentred, with circular corners and the sides mirrored.
  private static func mirroredStart(from seed: Profile) -> HandFit? {
    guard let contour = try? NotchContour(profile: seed), let fit = try? contour.fitModel(.twoRadius) else {
      return nil
    }
    let m = fit.model
    var out = HandFit(
      panelWidth: seed.key.panelWidth, panelHeight: seed.key.panelHeight, halfWidth: ((m.right - m.left) / 2).rounded(),
      depth: m.depth.rounded())
    out.setCircularCorner(m.cornerRadius)
    out.setShoulder(m.shoulderRadius)
    return out
  }

  /// Whether the seed was saved with its sides apart (measurement version `handFitVersion`) but `start(from:)` cannot
  /// rebuild that fit, so it would start mirrored.
  public static func isUnreadableApart(_ seed: Profile) -> Bool {
    wasSavedApart(seed) && apart(from: seed) == nil
  }

  private static func wasSavedApart(_ seed: Profile) -> Bool {
    seed.measurements.contains { $0.method == .handFit && $0.version == handFitVersion }
  }

  /// The fit whose sides are apart that drew the seed's contour, or nil.
  ///
  /// Each side's edge, lower corner, and shoulder, the depth, and the squareness are read off the contour's top and
  /// bottom edges and its sides. A reading is kept only when the fit it gives draws the seed's contour vertex for
  /// vertex, so the sides come back with the values they were saved with, and a contour NotchFit did not draw (or
  /// whose sides match) gives nil.
  static func apart(from seed: Profile) -> HandFit? {
    let points = seed.contour.map { (x: $0.x, y: $0.y) }
    let tolerance = 0.0011
    guard let depth = points.map(\.y).max(), depth >= 1, depth <= Double(seed.key.panelHeight),
      abs(depth - depth.rounded()) < tolerance
    else { return nil }
    let centre = Double(seed.key.panelWidth) / 2
    let top = points.filter { $0.y < tolerance }.map(\.x)
    guard let topLeft = top.min(), let topRight = top.max() else { return nil }

    struct Spot: Hashable {
      var x: Int
      var y: Int
      init(_ x: Double, _ y: Double) {
        self.x = Int((x * 1000).rounded())
        self.y = Int((y * 1000).rounded())
      }
    }
    let bottom = points.filter { abs($0.y - depth) < tolerance }.map(\.x)
    guard let bottomLeft = bottom.min(), let bottomRight = bottom.max() else { return nil }
    let vertices = Set(points.map { Spot($0.x, $0.y) })
    func whole(_ v: Double) -> Bool { abs(v - v.rounded()) < tolerance }

    /// The whole pixels a radius read as `reading` could be, up to `limit`. A corner's arc runs so close to the flat
    /// bottom and the straight side that its first vertices round onto them, so a reading is short of the radius by an
    /// amount that grows with the squareness and the radius; the search is bounded by the side's own limits instead.
    func radii(from reading: Double, upTo limit: Double) -> [Double] {
      guard reading > -tolerance else { return [] }
      let low = max(0, (reading - tolerance).rounded(.up))
      return Array(stride(from: low, through: limit, by: 1))
    }

    /// Whether every vertex of one side drawn alone, but the ones on the flat bottom and the flat top, is a vertex of
    /// the contour. The corner, the straight side, and the shoulder do not depend on the other side. The flat top and
    /// bottom are divided from where the two sides meet, which does depend on both, so they are left to the exact
    /// compare below.
    func drawn(_ v: NotchShape.Side, _ side: Side, exponent: Double) -> Bool {
      let half = NotchShape(
        centre: centre, halfWidth: v.halfWidth, depth: depth, cornerX: v.cornerX, cornerY: v.cornerY,
        shoulder: v.shoulder, exponent: exponent
      ).rightHalf(step: 0.2)
      return half.allSatisfy { p in
        p.y > depth - 1e-9 || p.y < 1e-9 || abs(p.x - centre) < 1e-9
          || vertices.contains(Spot(side == .right ? p.x : 2 * centre - p.x, p.y))
      }
    }

    /// What each side could be: the shoulder ends at a vertex on the edge, the corner's arc starts at a vertex on the
    /// edge and ends at one on the bottom, and the side drawn alone lies on the contour.
    func candidates(_ side: Side, exponent: Double) -> [NotchShape.Side] {
      let sign = side == .right ? 1.0 : -1.0
      var out: [NotchShape.Side] = []
      for shoulder in 0...Int(depth / 2) {
        let edge = side == .right ? topRight - Double(shoulder) : topLeft + Double(shoulder)
        let halfWidth = side == .right ? edge - centre : centre - edge
        guard whole(halfWidth), vertices.contains(Spot(edge, Double(shoulder))) else { continue }
        guard let low = points.filter({ abs($0.x - edge) < tolerance && $0.y > tolerance }).map(\.y).max() else {
          continue
        }
        var corners: [(x: Double, y: Double)] = []
        if vertices.contains(Spot(edge, depth)) { corners.append((0, 0)) }
        for cornerX in radii(from: side == .right ? edge - bottomRight : bottomLeft - edge, upTo: topRight - topLeft)
        where cornerX > 0 {
          guard vertices.contains(Spot(edge - sign * cornerX, depth)) else { continue }
          for cornerY in radii(from: depth - low, upTo: depth - Double(shoulder)) where cornerY > 0 {
            if vertices.contains(Spot(edge, depth - cornerY)) { corners.append((cornerX, cornerY)) }
          }
        }
        for c in corners {
          let v = NotchShape.Side(
            halfWidth: halfWidth.rounded(), cornerX: c.x, cornerY: c.y, shoulder: Double(shoulder))
          if drawn(v, side, exponent: exponent) { out.append(v) }
        }
      }
      return out
    }

    for tenths in 20...60 {
      let exponent = Double(tenths) / 10
      let lefts = candidates(.left, exponent: exponent)
      let rights = candidates(.right, exponent: exponent)
      for left in lefts {
        for right in rights where left != right {
          let candidate = HandFit(
            panelWidth: seed.key.panelWidth, panelHeight: seed.key.panelHeight, left: left, right: right,
            depth: depth.rounded(), exponent: exponent)
          var kept = candidate
          kept.clamp()
          guard kept == candidate else { continue }
          let contour = candidate.shape.contour()
          guard contour.count == points.count,
            zip(contour, points).allSatisfy({
              abs(thousandths($0.x) - $1.x) < 1e-9 && abs(thousandths($0.y) - $1.y) < 1e-9
            })
          else { continue }
          return candidate
        }
      }
    }
    return nil
  }

  /// A fit with the sides apart, as given: the corners are linked when each side's radii are equal.
  private init(
    panelWidth: Int, panelHeight: Int, left: NotchShape.Side, right: NotchShape.Side, depth: Double, exponent: Double
  ) {
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    halfWidth = right.halfWidth
    cornerX = right.cornerX
    cornerY = right.cornerY
    shoulder = right.shoulder
    self.depth = depth
    self.exponent = exponent
    circular = left.cornerX == left.cornerY && right.cornerX == right.cornerY
    apartLeft = left
  }

  /// The values with the box set back to `start`'s, and what hangs from it kept within the limits.
  public func resettingBox(to start: HandFit) -> HandFit {
    var out = self
    if start.sides == .apart {
      // apart start: each side goes back to its own edge, and the sides stay apart
      out.split()
      out.apartLeft?.halfWidth = start.values(of: .left).halfWidth
      out.halfWidth = start.values(of: .right).halfWidth
    } else {
      out.both { $0.halfWidth = start.halfWidth }
    }
    out.depth = start.depth
    out.clamp()
    return out
  }
}
