// The sample plan: where to measure, from the current best contour. Segments come from the contour's curvature by
// the one definition in ContourCurvature: straight sides and bottom, convex corners, concave shoulders.
//
// Vernier spread grows with the gap between the reference and test windows (see SimulatedObserver), so vernier is
// kept where the gap is short: the sides, compared below the cut-out, and the bottom only within
// `bottomVernierReach` px of each corner, compared beside it. Matching, which needs no second window, covers the
// bottom's middle. Every vernier point has its own calibration point (V0) with the same gap and orientation.
import Foundation

public struct PlanCounts: Equatable, Sendable {
  public var perSide = 4
  /// Vernier points on the bottom near each corner, each with a matching point at the same place.
  public var bottomVernierPerEnd = 2
  /// Matching points across the bottom's middle.
  public var bottomMiddle = 5
  public var perCorner = 9
  /// Matching points on each concave shoulder, when the contour has one.
  public var perShoulder = 4
  /// A hole's closest point spacing, on its most curved arcs, px.
  public var holeArcSpacing = 3.5
  /// A hole's widest point spacing, on its straight stretches, px.
  public var holeStraightSpacing = 15.0
  /// The most sample points, calibration left out, a hole's plan holds: past it, every spacing is stretched.
  public var holeMaxPoints = 64
  public init() {}
}

/// How far along the bottom from a corner a vernier point may lie, px.
public let bottomVernierReach = 40.0

/// The plan's segment for a curvature segment; nil for a straight stretch that is neither a side nor the bottom.
func planSegment(_ s: CurveSegment) -> ContourSegment? {
  switch (s.kind, s.side) {
  case (.side, .left): return .sideLeft
  case (.side, .right): return .sideRight
  case (.corner, .left): return .cornerLeft
  case (.corner, .right): return .cornerRight
  case (.shoulder, .left): return .shoulderLeft
  case (.shoulder, .right): return .shoulderRight
  case (.bottom, _): return .bottom
  default: return nil
  }
}

/// The sample plan for `contour` (closed, clockwise on screen) on a panel `panelWidth`×`panelHeight`. A contour that
/// does not meet the panel's top edge is a hole's, and `holeSamplePlan` plans it, and so is a contour that does meet
/// it when `seedKind` is `.hole` (a hole on the top edge, attachment `top-edge`: its run along the edge is not
/// measured); the rest is for a notch, whose top edge lies on the panel's border:
/// - each side: `perSide` points, by vernier and by matching;
/// - the bottom: `bottomVernierPerEnd` points within `bottomVernierReach` px of each corner, by vernier and by
///   matching, and `bottomMiddle` points across the rest, by matching;
/// - each corner: `perCorner` normals, by matching;
/// - each shoulder, when there is one: `perShoulder` points, by matching;
/// - calibration near the panel's centre: one V0 point per vertex point, with its window geometry and its edge on a
///   stripe boundary (sides) or a pixel boundary (bottom), the stripe phase cycling; and three M0 points, visible
///   fractions near 1/4, 1/2, and 3/4, two with edges across the stripes and one along them.
/// Points are spread evenly by arc length within each segment. With `seedKind`, a contour whose geometry disagrees
/// with it (a notch seed that does not meet the top edge) is refused by name instead of planned as the other kind.
public func samplePlan(
  contour: [Point<PanelPixels>], panelWidth: Int, panelHeight: Int, counts: PlanCounts = PlanCounts(),
  seedKind: CutoutKind? = nil
) throws -> [SamplePoint] {
  guard contour.count >= 3 else {
    throw NotchedError(.profile, "the contour has \(contour.count) vertices: a sample plan needs a closed outline")
  }
  let spacing = 0.2
  let stations = resampleClosed(contour, spacing: spacing)
  let touchesTop = meetsTopEdge(stations)
  if seedKind == .notch && !touchesTop {
    throw NotchedError(
      .profile,
      "a notch seed's contour does not meet the panel's top edge: it is a hole's, so it cannot be a notch seed")
  }
  // a hole on the top edge is planned as a hole, but only when the seed says it is one: a contour that meets the
  // edge is a notch's otherwise
  if !touchesTop || seedKind == .hole {
    return try holeSamplePlan(
      contour: contour, panelWidth: panelWidth, panelHeight: panelHeight, counts: counts, onTopEdge: touchesTop)
  }
  let normals = outwardNormals(stations, span: 5)
  let shape = try ContourCurvature(stations, topTolerance: 0.05)
  let xs = stations.map(\.x)
  let ys = stations.map(\.y)
  let left = xs.min()!
  let right = xs.max()!
  let bottom = ys.max()!
  let centre = (left + right) / 2
  // stations of each segment, in contour order
  var runs: [ContourSegment: [Int]] = [:]
  let (_, order, _) = try splitAtTopEdge(stations, tolerance: 0.05)
  for i in order {
    guard let seg = shape.vertexSegments[i].flatMap(planSegment) else { continue }
    runs[seg, default: []].append(i)
  }
  func spread(_ idx: [Int], _ count: Int, _ name: String) throws -> [Int] {
    guard idx.count >= count, count > 0 else {
      if count == 0 { return [] }
      throw NotchedError(.profile, "the contour has too little \(name) for \(count) sample points")
    }
    return (0..<count).map { idx[min(idx.count - 1, Int((Double($0) + 0.5) / Double(count) * Double(idx.count)))] }
  }
  func q(_ p: Point<PanelPixels>) -> Point<PanelPixels> { Point(x: quantised(p.x), y: quantised(p.y)) }
  func referenceSpot(_ p: Point<PanelPixels>, _ n: Vector<PanelPixels>) -> Point<PanelPixels> {
    var r = p + n * 10
    if r.y < 4 { r = Point(x: p.x + (n.dx < 0 ? -10 : 10), y: max(4, p.y)) }
    return q(r)
  }
  let gap = 3 + VernierWindow.half
  var plan: [SamplePoint] = []
  var vernierPoints: [SamplePoint] = []
  for (segment, axis) in [
    (ContourSegment.sideLeft, Vector<PanelPixels>(dx: -1, dy: 0)), (.sideRight, Vector(dx: 1, dy: 0)),
  ] {
    for (k, i) in try spread(runs[segment] ?? [], counts.perSide, segment.rawValue).enumerated() {
      let p = q(stations[i])
      let v = SamplePoint(
        id: "V-\(segment.rawValue)-\(k + 1)", task: .vernier, segment: segment, point: p, normal: axis,
        testCentre: q(Point(x: p.x, y: bottom + gap)))
      vernierPoints.append(v)
      plan.append(v)
      plan.append(
        SamplePoint(
          id: "M-\(segment.rawValue)-\(k + 1)", task: .matching, segment: segment, point: p, normal: normals[i],
          reference: referenceSpot(p, normals[i])))
    }
  }
  // the bottom: vernier near each corner, matching across the middle
  let bottomRun = runs[.bottom] ?? []
  guard bottomRun.count >= 2 else {
    throw NotchedError(.profile, "the contour has too little bottom for sample points")
  }
  var arc: [Double] = [0]
  for k in 1..<bottomRun.count {
    arc.append(arc[k - 1] + stations[bottomRun[k]].distance(to: stations[bottomRun[k - 1]]))
  }
  let bottomLength = arc.last!
  func station(atArc a: Double) -> Int {
    bottomRun[arc.indices.min { abs(arc[$0] - a) < abs(arc[$1] - a) }!]
  }
  let reach = min(bottomVernierReach, bottomLength / 2)
  var nearCorners: [Double] = []
  for k in 0..<counts.bottomVernierPerEnd {
    let d = (Double(k) + 0.5) / Double(counts.bottomVernierPerEnd) * reach
    nearCorners += [d, bottomLength - d]
  }
  for (k, a) in nearCorners.sorted().enumerated() {
    let i = station(atArc: a)
    let p = q(stations[i])
    let beside = p.x < centre ? left - gap : right + gap
    let v = SamplePoint(
      id: "V-bottom-\(k + 1)", task: .vernier, segment: .bottom, point: p, normal: Vector(dx: 0, dy: 1),
      testCentre: q(Point(x: beside, y: p.y)))
    vernierPoints.append(v)
    plan.append(v)
    plan.append(
      SamplePoint(
        id: "M-bottom-\(k + 1)", task: .matching, segment: .bottom, point: p, normal: normals[i],
        reference: referenceSpot(p, normals[i])))
  }
  let middle = bottomRun.indices.filter { arc[$0] > reach && arc[$0] < bottomLength - reach }.map { bottomRun[$0] }
  for (k, i) in try spread(middle, min(counts.bottomMiddle, middle.count), "bottom").enumerated() {
    let p = q(stations[i])
    plan.append(
      SamplePoint(
        id: "M-bottom-mid-\(k + 1)", task: .matching, segment: .bottom, point: p, normal: normals[i],
        reference: referenceSpot(p, normals[i])))
  }
  for (segment, count) in [
    (ContourSegment.cornerLeft, counts.perCorner), (.cornerRight, counts.perCorner),
    (.shoulderLeft, counts.perShoulder), (.shoulderRight, counts.perShoulder),
  ] {
    let isShoulder = segment == .shoulderLeft || segment == .shoulderRight
    let idx = runs[segment] ?? []
    if isShoulder && idx.isEmpty { continue }
    for (k, i) in try spread(idx, count, segment.rawValue).enumerated() {
      let p = q(stations[i])
      plan.append(
        SamplePoint(
          id: "M-\(segment.rawValue)-\(k + 1)", task: .matching, segment: segment, point: p, normal: normals[i],
          reference: referenceSpot(p, normals[i])))
    }
  }
  // calibration near the panel's centre
  plan += calibrationPoints(
    vernier: vernierPoints,
    anchor: Point(x: (Double(panelWidth) / 2).rounded(.down), y: (Double(panelHeight) / 2).rounded(.down)))
  return plan
}

/// The calibration points about `anchor` (a whole-pixel position): one V0 point per vernier point, with its window
/// geometry and gap and its virtual edge on a stripe boundary (±x normals) or a pixel boundary (±y), then the three
/// M0 points. The V0 point of a vernier point with normal `n` lies where an edge at the nominal offset would show the
/// known offset along `n`, for either sign of `n.dy`.
func calibrationPoints(vernier vernierPoints: [SamplePoint], anchor: Point<PanelPixels>) -> [SamplePoint] {
  let cx = anchor.x
  let cy = anchor.y
  var plan: [SamplePoint] = []
  let nominal = [5.0 / 16, -3.0 / 16, 2.0 / 16, -6.0 / 16]
  for (k, v) in vernierPoints.enumerated() {
    let n = v.normal
    let shift = (v.testCentre ?? v.point) - v.point
    let point: Point<PanelPixels>
    let known: Double
    if n.dy == 0 {
      // an edge across the stripes, on a stripe boundary, the phase cycling through the three
      let anchorX = n.dx < 0 ? cx - 60 : cx + 60
      let edge = anchorX + Double(k % 3) / 3
      let px = quantised(edge - n.dx * nominal[k % nominal.count])
      point = Point(x: px, y: cy)
      known = (edge - px) * n.dx
    } else {
      // an edge along the stripes, on a pixel boundary
      let edge = cy + 60
      let py = quantised(edge - n.dy * nominal[k % nominal.count])
      point = Point(x: cx + Double(k % 4) * 16 - 24, y: py)
      known = (edge - py) * n.dy
    }
    plan.append(
      SamplePoint(
        id: "V0-" + v.id.dropFirst(2), task: .vernierCalibration, segment: .calibration, point: point, normal: n,
        testCentre: point + shift, known: known))
  }
  // M0: the test bar's centre placed so the edge falls on a stripe or pixel boundary at about the wanted fraction
  let m0: [(String, Vector<PanelPixels>, Point<PanelPixels>, Double)] = [
    // a row boundary 0.75 px out from the bar's centre: about a quarter visible
    ("M0-quarter", Vector(dx: 0, dy: 1), Point(x: cx - 30, y: cy - 60 + 0.25), cy - 59),
    // a stripe boundary a third of the way into a pixel, just past the bar's centre: about a half
    ("M0-half", Vector(dx: -1, dy: 0), Point(x: cx + 0.3125, y: cy - 60), cx + 1.0 / 3),
    // a stripe boundary two thirds into the pixel 0.75 px in from the bar's centre: about three quarters
    ("M0-three-quarters", Vector(dx: 1, dy: 0), Point(x: cx + 30.4375, y: cy - 60), cx + 29 + 2.0 / 3),
  ]
  for (id, n, p, edge) in m0 {
    let known = n.dy == 0 ? (edge - p.x) * n.dx : (edge - p.y) * n.dy
    plan.append(
      SamplePoint(
        id: id, task: .matchingCalibration, segment: .calibration, point: p, normal: n, reference: p + n * 10,
        known: known))
  }
  return plan
}
