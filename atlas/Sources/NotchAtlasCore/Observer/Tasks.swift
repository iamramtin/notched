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
// V0 and M0: the same tasks against a virtual housing, a black shape with a known edge, drawn away from the cut-out.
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

  public var isStraight: Bool { self == .sideLeft || self == .sideRight || self == .bottom }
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
  /// Outward unit normal. Vernier points use an axis: ±x on the sides, +y on the bottom.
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
    var prims: [Primitive] = []
    let refInner = p.task == .vernierCalibration ? (p.known ?? 0) : -VernierWindow.inward
    prims.append(window(at: p.point, normal: n, along: t, from: refInner, to: VernierWindow.outward))
    if p.task == .vernierCalibration {
      // the virtual housing: black on the inward side of the known edge, within the reference window's rows
      prims.append(
        window(at: p.point, normal: n, along: t, from: -VernierWindow.inward - 4, to: p.known ?? 0, level: 0))
    }
    let c = p.testCentre ?? p.point
    prims.append(window(at: c, normal: n, along: t, from: quantised(x), to: VernierWindow.outward))
    return Stimulus(background: 0, primitives: prims)
  case .matching, .matchingCalibration:
    let ref = p.reference ?? (p.point + n * 10)
    var prims: [Primitive] = []
    for c in [p.point, ref] {
      prims.append(.bar(centre: c, axis: n, length: 9, width: 7, level: matchingSurround))
      prims.append(.bar(centre: c, axis: n, length: 5, width: 3, level: 0))
    }
    prims.append(.bar(centre: p.point, axis: n, length: 3, width: 1, level: 1))
    if p.task == .matchingCalibration, let k = p.known {
      prims.append(halfPlane(at: p.point, normal: n, offset: k, reach: 6))
    }
    prims.append(.bar(centre: ref, axis: n, length: 3, width: 1, level: min(1, max(0, x))))
    // mid-grey across the screen keeps local dimming even between the test and the reference
    return Stimulus(background: matchingSurround, primitives: prims)
  }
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
func halfPlane(at c: Point<PanelPixels>, normal n: Vector<PanelPixels>, offset: Double, reach: Double) -> Primitive {
  let t = Vector<PanelPixels>(dx: -n.dy, dy: n.dx)
  let e = c + n * offset
  return Primitive(
    polygon: [e + t * (-reach), e + t * reach, e + n * (-reach) + t * reach, e + n * (-reach) + t * (-reach)], level: 0)
}

/// The visible fraction of the 1 × 3 px test bar at `c` along `n` when a straight edge crosses it at offset `delta`
/// along the normal (the housing on the inward side), with the bar's own antialiasing: the share of its rendered light
/// on pixel area the housing leaves open.
public func visibleFraction(at c: Point<PanelPixels>, normal n: Vector<PanelPixels>, delta: Double) -> Double {
  let box = PixelRect(x: Int(c.x.rounded(.down)) - 4, y: Int(c.y.rounded(.down)) - 4, width: 9, height: 9)
  let bar = Primitive.bar(centre: c, axis: n, length: 3, width: 1, level: 1)
  let e = rasterize(bar.polygon, bounds: box)
  let h = rasterize(halfPlane(at: c, normal: n, offset: delta, reach: 8).polygon, bounds: box)
  let total = e.reduce(0, +)
  guard total > 0 else { return 0 }
  return zip(e, h).reduce(0) { $0 + $1.0 * (1 - $1.1) } / total
}

/// The edge offset along the normal whose visible fraction is `f`, by bisection over ±3 px; the fraction falls as the
/// edge moves outward.
public func offsetForFraction(_ f: Double, at c: Point<PanelPixels>, normal n: Vector<PanelPixels>) -> Double {
  var lo = -3.0
  var hi = 3.0
  for _ in 0..<50 {
    let mid = (lo + hi) / 2
    if visibleFraction(at: c, normal: n, delta: mid) > f { lo = mid } else { hi = mid }
  }
  return (lo + hi) / 2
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
/// - vernier on the bottom: ↑ or ↓ says the rendered boundary beside the cut-out lies above or below the edge;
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

/// What the observer is asked, for the instructions shown before a block.
public func question(for p: SamplePoint) -> String {
  if p.task.isVernier {
    return p.normal.dy == 0
      ? "Is the lower edge left (←) or right (→) of the edge above it?"
      : "Is the edge beside the notch above (↑) or below (↓) the notch's bottom edge?"
  }
  return "Which dot looks brighter: the outer one (↑) or the inner one (↓)?"
}
