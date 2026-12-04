// The observer tasks and their geometry.
//
// V, vernier: a white window beside the edge shows the hardware edge as a white-to-black boundary. Beyond the
// cut-out, in line with that edge, a second window shows a rendered boundary at a trial offset. The observer says
// whether the rendered boundary lies outward or inward of the hardware one. Sides are compared with a vertical
// boundary drawn below the cut-out; the bottom with a horizontal boundary drawn beside it.
//
// M, occlusion matching: a white bar, 1 px wide and 3 px long along the contour's normal, straddles the contour
// estimate, so the housing hides part of it. A reference bar of the same shape, unhidden, is lit at a trial level.
// The observer says whether the reference looks brighter. At the match, the reference level is the test bar's
// visible fraction, which gives the edge's offset along the normal.
//
// V0 and M0: the same tasks against a virtual housing with a known edge, drawn away from the cut-out by switching
// subpixel channels off (SubpixelCut), so its edge cuts the stripes the way the real housing does.
import Foundation

public enum ObserverTask: String, Sendable, CaseIterable {
  case vernier = "V"
  case matching = "M"
  case vernierCalibration = "V0"
  case matchingCalibration = "M0"

  public var isCalibration: Bool { self == .vernierCalibration || self == .matchingCalibration }
  public var isVernier: Bool { self == .vernier || self == .vernierCalibration }
}

public enum ContourSegment: String, Sendable, CaseIterable {
  case sideLeft = "side-left"
  case sideRight = "side-right"
  case bottom
  case cornerLeft = "corner-left"
  case cornerRight = "corner-right"
  case shoulderLeft = "shoulder-left"
  case shoulderRight = "shoulder-right"
  case calibration
  // A hole's classes, named by the way a point's outward normal faces (straight edges and arcs apart). A hole has no
  // sides, bottom, corners or shoulders: those presume a notch hanging from the top edge.
  case holeTop = "hole-top"
  case holeRight = "hole-right"
  case holeBottom = "hole-bottom"
  case holeLeft = "hole-left"
  case holeArcTop = "hole-arc-top"
  case holeArcRight = "hole-arc-right"
  case holeArcBottom = "hole-arc-bottom"
  case holeArcLeft = "hole-arc-left"

  public var isStraight: Bool {
    self == .sideLeft || self == .sideRight || self == .bottom || self == .holeTop || self == .holeRight
      || self == .holeBottom || self == .holeLeft
  }
  /// Whether the segment is curved: a notch's corner or shoulder, or a hole's arc.
  public var isCurved: Bool {
    self == .cornerLeft || self == .cornerRight || self == .shoulderLeft || self == .shoulderRight
      || self == .holeArcTop || self == .holeArcRight || self == .holeArcBottom || self == .holeArcLeft
  }
  /// Whether the segment belongs to a hole's closed contour.
  public var isHole: Bool {
    switch self {
    case .holeTop, .holeRight, .holeBottom, .holeLeft, .holeArcTop, .holeArcRight, .holeArcBottom, .holeArcLeft: true
    default: false
    }
  }
}

/// The background and surround level for matching trials: mid-grey keeps local dimming similar at the test and the
/// reference.
public let matchingSurround = 0.18

/// One sample point: where on the contour, along which outward normal, by which task.
public struct SamplePoint: Equatable, Sendable {
  public let id: String
  public let task: ObserverTask
  public let segment: ContourSegment
  /// The contour estimate at the point, quantised to 1/16 px.
  public let point: Point<PanelPixels>
  /// Outward unit normal. Vernier points use an axis: ±x on a notch's sides and a hole's vertical edges, +y on a
  /// notch's bottom, ±y on a hole's horizontal edges.
  public let normal: Vector<PanelPixels>
  /// For M: the reference bar's centre, away from the cut-out.
  public let reference: Point<PanelPixels>?
  /// For V: the far end of the rendered boundary's window, beyond the cut-out (its centre along the edge).
  public let testCentre: Point<PanelPixels>?
  /// For V0: the virtual edge's offset from `point` along the normal. For M0: the virtual edge's offset, from which
  /// the known visible fraction follows.
  public let known: Double?

  public init(
    id: String, task: ObserverTask, segment: ContourSegment, point: Point<PanelPixels>, normal: Vector<PanelPixels>,
    reference: Point<PanelPixels>? = nil, testCentre: Point<PanelPixels>? = nil, known: Double? = nil
  ) {
    self.id = id
    self.task = task
    self.segment = segment
    self.point = point
    self.normal = normal
    self.reference = reference
    self.testCentre = testCentre
    self.known = known
  }

  /// The grid the staircase runs on.
  public var grid: PsiGrid { task.isVernier ? .vernier : .matching }
}

/// Window sizes for vernier stimuli, panel pixels.
public enum VernierWindow {
  /// Along the edge.
  public static let half = 3.0
  /// Outward from the edge, white.
  public static let outward = 12.0
  /// Inward past the estimate, white under the housing.
  public static let inward = 4.0
}

/// The stimulus for one trial at `x`: the boundary's offset along the normal for vernier tasks, the reference level
/// for matching tasks.
public func stimulus(for p: SamplePoint, at x: Double) -> Stimulus {
  let n = p.normal
  let t = Vector<PanelPixels>(dx: -n.dy, dy: n.dx)
  switch p.task {
  case .vernier, .vernierCalibration:
    // reference window: white from `inward` px inside the estimate to `outward` px outside, 2·half along the edge
    var prims = [referenceWindow(p)]
    let c = p.testCentre ?? p.point
    prims.append(window(at: c, normal: n, along: t, from: quantised(x), to: VernierWindow.outward))
    return Stimulus(background: 0, primitives: prims, cuts: p.task == .vernierCalibration ? [virtualHousing(p)] : [])
  case .matching, .matchingCalibration:
    let ref = p.reference ?? (p.point + n * 10)
    var prims: [Primitive] = []
    for c in [p.point, ref] {
      prims.append(.bar(centre: c, axis: n, length: 9, width: 7, level: matchingSurround))
      prims.append(.bar(centre: c, axis: n, length: 5, width: 3, level: 0))
    }
    prims.append(testBar(p))
    prims.append(.bar(centre: ref, axis: n, length: 3, width: 1, level: min(1, max(0, x))))
    // mid-grey across the screen keeps local dimming even between the test and the reference
    return Stimulus(
      background: matchingSurround, primitives: prims,
      cuts: p.task == .matchingCalibration ? [virtualHousing(p)] : [])
  }
}

/// The vernier reference window at `p`: white from `inward` px inside the point to `outward` px outside.
func referenceWindow(_ p: SamplePoint) -> Primitive {
  let n = p.normal
  return window(
    at: p.point, normal: n, along: Vector(dx: -n.dy, dy: n.dx), from: -VernierWindow.inward, to: VernierWindow.outward)
}

/// The matching test bar at `p`: 1 px wide, 3 px long along the normal.
func testBar(_ p: SamplePoint) -> Primitive { .bar(centre: p.point, axis: p.normal, length: 3, width: 1, level: 1) }

/// A calibration point's virtual housing: channels off on the inward side of its known edge, around the stimulus.
public func virtualHousing(_ p: SamplePoint) -> SubpixelCut {
  let n = p.normal
  let e = p.point + n * (p.known ?? 0)
  let reach = 14.0
  return SubpixelCut(
    normal: n, edge: n.dy == 0 ? e.x : e.y,
    region: Rect(x: p.point.x - reach, y: p.point.y - reach, width: 2 * reach, height: 2 * reach))
}

/// The pixels a primitive can touch, with a pixel to spare, within the panel's top and left edges: a primitive
/// reaching past them lights nothing there, because there are no pixels.
func box(_ prims: [Primitive]) -> PixelRect {
  let b = Stimulus(background: 0, primitives: prims).bounds
  let x0 = max(0, b.x - 1)
  let y0 = max(0, b.y - 1)
  return PixelRect(x: x0, y: y0, width: max(0, b.maxX + 1 - x0), height: max(0, b.maxY + 1 - y0))
}

/// The gap along the edge between a vernier point's reference window and its test window, px: from the near end of
/// one to the near end of the other.
public func vernierGap(_ p: SamplePoint) -> Double {
  guard let c = p.testCentre else { return 0 }
  let along = Vector<PanelPixels>(dx: -p.normal.dy, dy: p.normal.dx)
  return max(0, abs((c - p.point).dot(along)) - 2 * VernierWindow.half)
}

/// Where the observer sees the edge in a vernier point's reference window, as the offset along the normal at which
/// the rendered test boundary gives the same light: the window's light, past `occluder` and with any cut, measured as
/// a length of fully lit window. A test window from x to `outward`, rendered by area, emits (outward − x) times its
/// width, so x = outward − light / width. With `layout` uniform and a straight occluder this is the edge's own offset.
public func vernierEquivalent(
  _ p: SamplePoint, occluder: [Point<PanelPixels>]?, layout: SubpixelLayout, cut: SubpixelCut? = nil
) -> Double {
  let w = referenceWindow(p)
  let s = Stimulus(background: 0, primitives: [w], cuts: cut.map { [$0] } ?? [])
  let b = box([w])
  let light = emittedLight(renderChannels(s, bounds: b, layout: layout), bounds: b, layout: layout, occluder: occluder)
  return VernierWindow.outward - light / (2 * VernierWindow.half)
}

/// The straight edge's offset along the normal that the observer would see at rendered offset `x`, under `layout`:
/// the inverse of `vernierEquivalent` for a straight edge. Where the black matrix leaves a range of edge positions
/// looking alike, the middle of the range.
public func vernierEdge(fromRendered x: Double, _ p: SamplePoint, layout: SubpixelLayout) -> Double {
  func seen(_ e: Double) -> Double {
    vernierEquivalent(
      p, occluder: halfPlane(at: p.point, normal: p.normal, offset: e, reach: 24).polygon, layout: layout)
  }
  // the smallest e seen at or beyond x − ε, and the largest seen at or before x + ε
  let eps = 1e-9
  func search(_ above: Bool) -> Double {
    var lo = x - 3
    var hi = x + 3
    for _ in 0..<60 {
      let mid = (lo + hi) / 2
      if above ? seen(mid) >= x - eps : seen(mid) > x + eps { hi = mid } else { lo = mid }
    }
    return (lo + hi) / 2
  }
  return (search(true) + search(false)) / 2
}

/// A white (or `level`) window from `from` to `to` along the normal, `half` either side along the edge.
private func window(
  at c: Point<PanelPixels>, normal n: Vector<PanelPixels>, along t: Vector<PanelPixels>, from a: Double, to b: Double,
  level: Double = 1
) -> Primitive {
  let h = VernierWindow.half
  let p0 = c + n * a + t * (-h)
  let p1 = c + n * b + t * (-h)
  let p2 = c + n * b + t * h
  let p3 = c + n * a + t * h
  return Primitive(polygon: [p0, p1, p2, p3], level: level)
}

/// Black over everything on the inward side of the line through `c + n·offset`, within `reach` px.
public func halfPlane(at c: Point<PanelPixels>, normal n: Vector<PanelPixels>, offset: Double, reach: Double)
  -> Primitive
{
  let t = Vector<PanelPixels>(dx: -n.dy, dy: n.dx)
  let e = c + n * offset
  return Primitive(
    polygon: [e + t * (-reach), e + t * reach, e + n * (-reach) + t * reach, e + n * (-reach) + t * (-reach)], level: 0)
}

/// The share of the matching test bar's light at `p` that reaches the eye past `occluder` and through any cut, under
/// `layout`: the reference level that matches it.
public func barFraction(
  _ p: SamplePoint, occluder: [Point<PanelPixels>]?, layout: SubpixelLayout, cut: SubpixelCut? = nil
) -> Double {
  let bar = testBar(p)
  let b = box([bar])
  let plain = Stimulus(background: 0, primitives: [bar])
  let full = emittedLight(renderChannels(plain, bounds: b, layout: layout), bounds: b, layout: layout)
  guard full > 0 else { return 0 }
  let shown = Stimulus(background: 0, primitives: [bar], cuts: cut.map { [$0] } ?? [])
  return emittedLight(renderChannels(shown, bounds: b, layout: layout), bounds: b, layout: layout, occluder: occluder)
    / full
}

/// The visible fraction of the 1 × 3 px test bar at `c` along `n` when a straight edge crosses it at offset `delta`
/// along the normal (the housing on the inward side), under `layout`: the share of the bar's light from aperture area
/// the housing leaves open.
public func visibleFraction(
  at c: Point<PanelPixels>, normal n: Vector<PanelPixels>, delta: Double, layout: SubpixelLayout = .uniform
) -> Double {
  let p = SamplePoint(id: "", task: .matching, segment: .calibration, point: c, normal: n)
  return barFraction(p, occluder: halfPlane(at: c, normal: n, offset: delta, reach: 8).polygon, layout: layout)
}

/// The edge offset along the normal whose visible fraction is `f`, by bisection over ±3 px; the fraction falls as the
/// edge moves outward. Where the black matrix leaves a range of offsets with the same fraction, the middle of it.
public func offsetForFraction(
  _ f: Double, at c: Point<PanelPixels>, normal n: Vector<PanelPixels>, layout: SubpixelLayout = .uniform
) -> Double {
  let eps = 1e-9
  func search(_ low: Bool) -> Double {
    var lo = -3.0
    var hi = 3.0
    for _ in 0..<50 {
      let mid = (lo + hi) / 2
      let v = visibleFraction(at: c, normal: n, delta: mid, layout: layout)
      if low ? v > f + eps : v >= f - eps { lo = mid } else { hi = mid }
    }
    return (lo + hi) / 2
  }
  return (search(true) + search(false)) / 2
}

/// Where the line through `p` along `n` crosses the closed polygon, as the signed offset from `p` along `n`; the
/// crossing nearest `p` when there are several; nil when none.
public func crossingOffset(_ polygon: [Point<PanelPixels>], from p: Point<PanelPixels>, along n: Vector<PanelPixels>)
  -> Double?
{
  var best: Double?
  for i in polygon.indices {
    let a = polygon[i]
    let b = polygon[(i + 1) % polygon.count]
    let e = b - a
    let denom = n.dx * e.dy - n.dy * e.dx
    guard abs(denom) > 1e-12 else { continue }
    let w = a - p
    let t = (w.dx * e.dy - w.dy * e.dx) / denom
    let u = (w.dx * n.dy - w.dy * n.dx) / denom
    guard u >= 0, u <= 1 else { continue }
    if best == nil || abs(t) < abs(best!) { best = t }
  }
  return best
}

/// The observer's keys, as the task runner reads them.
public enum ObserverKey: String, Sendable, CaseIterable {
  case left, right, up, down, space
}

/// The answer a key gives for a trial at `p`, or nil when the key does not answer this task:
/// - vernier on a side: ← or → says the lower (rendered) boundary lies left or right of the edge above it;
/// - vernier on a horizontal edge (a notch's bottom, a hole's top or bottom): ↑ or ↓ says the rendered boundary beside
///   the cut-out lies above or below the edge;
/// - matching: ↑ says the outer bar (the reference) looks brighter, ↓ the inner bar (the test);
/// - Space: "can't tell", for every task.
public func answer(for key: ObserverKey, at p: SamplePoint) -> Answer? {
  if key == .space { return .cantTell }
  if p.task.isVernier {
    // outward is the normal's direction: left on the left side, right on the right side, down on the bottom
    if p.normal.dy == 0 {
      guard key == .left || key == .right else { return nil }
      return (key == .right) == (p.normal.dx > 0) ? .positive : .negative
    }
    guard key == .up || key == .down else { return nil }
    return (key == .down) == (p.normal.dy > 0) ? .positive : .negative
  }
  guard key == .up || key == .down else { return nil }
  return key == .up ? .positive : .negative
}

/// What the observer is asked at `p`, in one line, shown while the trial is on screen. `hole` words it for a hole
/// session, calibration points included: the edge is then a hole's, and a vernier on a vertical edge may compare it
/// with a boundary drawn above the hole, not only below it.
public func question(for p: SamplePoint, hole: Bool = false) -> String {
  let hole = hole || p.segment.isHole
  if p.task.isVernier {
    if p.normal.dy == 0 {
      let above = hole && (p.testCentre?.y ?? p.point.y) < p.point.y
      return above
        ? "Is the UPPER edge further LEFT (←) or further RIGHT (→) than the edge below it?"
        : "Is the LOWER edge further LEFT (←) or further RIGHT (→) than the edge above it?"
    }
    return hole
      ? "Is the edge BESIDE the hole HIGHER (↑) or LOWER (↓) than the hole's edge?"
      : "Is the edge BESIDE the notch HIGHER (↑) or LOWER (↓) than the notch's bottom edge?"
  }
  return hole
    ? "Which dot is BRIGHTER: the OUTER one (↑) or the INNER one, at the hole (↓)?"
    : "Which dot is BRIGHTER: the OUTER one (↑) or the INNER one, at the notch (↓)?"
}
