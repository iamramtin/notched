// The sample plan for a hole: a closed contour inside the panel, measured all the way round.
//
// A hole has no top edge, no sides to hang from, and no bottom: every point of its contour is measured by matching, and
// vernier is added where it holds, on a straight stretch along a panel axis. Points are placed per run of the contour's
// curvature segments, spread by the run's own curvature so that linear interpolation between neighbours stays within
// about 0.05 px of the arc, and classed by the way each point's outward normal faces (`hole-top` ... `hole-arc-left`).
import Foundation

/// How far a hole's contour must stay from the panel's border, px: the matching reference spot lies 10 px outward of a
/// point, with a bar reaching 4.5 px past it, and a vernier test window lies 12 px beyond.
public let holeBorderMargin = 16.0

/// The least width and height a hole may have, px: smaller, and the matching bar (3 px long on each side of the
/// contour) and the curvature allowance no longer describe the edge.
public let holeMinimumSize = 12.0

/// How close a calibration stimulus may lie to the hole, px.
let holeCalibrationClearance = 32.0

/// How far the stations of a straight stretch may lie from its chord for vernier, px, and how far the chord's
/// direction may be from an axis.
let axisStraightTolerance = 0.1
let axisStraightAngle = 1.0 * Double.pi / 180

/// The contour with its first vertex the topmost one (least y, then least x), so the plan does not depend on where
/// the seed's vertex list starts.
func rotatedToTopmost(_ contour: [Point<PanelPixels>]) -> [Point<PanelPixels>] {
  guard let k = contour.indices.min(by: { (contour[$0].y, contour[$0].x) < (contour[$1].y, contour[$1].x) }) else {
    return contour
  }
  return Array(contour[k...] + contour[..<k])
}

/// The class of a point of a hole by the way its outward normal faces: top when the normal points up at least as
/// much as sideways, bottom likewise down, otherwise left or right by the normal's x. `arc` picks the arc classes.
@_spi(Testing) public func holeSegment(facing n: Vector<PanelPixels>, arc: Bool) -> ContourSegment {
  if -n.dy >= abs(n.dx) { return arc ? .holeArcTop : .holeTop }
  if n.dy >= abs(n.dx) { return arc ? .holeArcBottom : .holeBottom }
  if n.dx < 0 { return arc ? .holeArcLeft : .holeLeft }
  return arc ? .holeArcRight : .holeRight
}

/// A maximal run of consecutive stations, round the closed contour, in one curvature segment.
private struct HoleRun {
  var stations: [Int]
  /// Arc length from the run's first station to each of its stations.
  var arc: [Double]
  var length: Double
  /// A corner or shoulder by the curvature definition, or the only run of the contour (a circle larger than the
  /// curvature threshold's radius still turns all the way round).
  var curved: Bool
  /// The curvature that sets the spacing, px⁻¹: the peak on a curved run, the mean on a straight one.
  var curvature: Double
  /// The axis-straight stretch of a straight run, as offsets along it, with whether its normals are ±x.
  var stretch: (from: Double, to: Double, vertical: Bool)?
}

/// A place along a run: its arc offset, and whether vernier is placed there beside matching.
private struct Place {
  var offset: Double
  var vernier: Bool
}

/// The plan for a closed contour that does not meet the panel's top edge. See `samplePlan`.
///
/// - Points lie on the contour at 1/16 px, in contour order from the first run boundary at or after the topmost
///   station: matching at every place, vernier where the place lies on an axis-straight stretch.
/// - A run's matching spacing is `sqrt(0.4/|κ|)` px, within `holeArcSpacing` and `holeStraightSpacing`, so a
///   linear interpolation of the offsets between neighbours stays within about 0.05 px of the arc; at least three
///   points per run. A run with a vernier stretch fills what vernier leaves, so no two neighbours are further
///   apart than the spacing. More than `holeMaxPoints` points stretch every spacing until they fit.
/// - Vernier is placed on a straight stretch within 1° of an axis, its stations within 0.1 px of its chord and
///   at least 10 px long: on a vertical stretch `perSide` points spread along it, each compared with a boundary
///   drawn beyond the hole's nearer end; on a horizontal one `bottomVernierPerEnd` points within
///   `bottomVernierReach` px of each end, compared with a boundary drawn beside the hole. Each vernier point has a
///   matching twin at the same place, with the same number in its id.
/// - Calibration is placed about the panel's centre, or the centre moved a quarter of the panel's height down or
///   up, whichever keeps every calibration stimulus on the panel and `holeCalibrationClearance` px from the hole's
///   bounding box.
/// - Ids are `M-<class>-<k>` and `V-<class>-<k>`, `k` counting places per class in plan order.
///
/// - Throws: a `profile` error when the contour runs counter-clockwise, lies within `holeBorderMargin` px of a
///   panel border, is narrower than `holeMinimumSize` px either way, has more curvature runs than the point cap can
///   cover, or leaves no room for calibration.
func holeSamplePlan(
  contour: [Point<PanelPixels>], panelWidth: Int, panelHeight: Int, counts: PlanCounts, onTopEdge: Bool = false
) throws -> [SamplePoint] {
  guard signedArea(contour) > 0 else {
    throw NotchedError(
      .profile, "the hole's contour runs counter-clockwise: a sample plan needs it clockwise on screen")
  }
  let stations = resampleClosed(rotatedToTopmost(contour), spacing: 0.2)
  let xs = stations.map(\.x)
  let ys = stations.map(\.y)
  let (left, right, top, bottom) = (xs.min()!, xs.max()!, ys.min()!, ys.max()!)
  let margin = holeBorderMargin
  // a hole on the top edge lies on that border by definition: its run along the edge is not measured, and the other
  // three borders keep their margin
  let nearest = min(left, onTopEdge ? .infinity : top, Double(panelWidth) - right, Double(panelHeight) - bottom)
  guard nearest >= margin else {
    throw NotchedError(
      .profile,
      String(
        format: "the hole lies %.1f px from the panel's border: a sample plan needs at least %.0f px for the "
          + "reference spots and test windows", nearest, margin))
  }
  guard right - left >= holeMinimumSize, bottom - top >= holeMinimumSize else {
    throw NotchedError(
      .profile,
      String(
        format: "the hole is %.1f px wide and %.1f px high: a sample plan needs at least %.0f px each way",
        right - left, bottom - top, holeMinimumSize))
  }
  let normals = outwardNormals(stations, span: 5)
  if onTopEdge {
    do { _ = try splitAtTopEdge(stations, tolerance: 0.05) } catch let e as NotchedError {
      throw NotchedError(
        .profile, "a hole seed's contour meets the panel's top edge, but not in one run along it: \(e.message)")
    }
  }
  let shape = try ContourCurvature(stations, topTolerance: 0.05)
  let runs = holeRuns(stations, normals: normals, shape: shape)
  guard !runs.isEmpty else {
    throw NotchedError(.profile, "the hole's contour has no stretch off the panel's top edge")
  }

  func place(_ scale: Double) -> [[Place]] { runs.map { holePlaces($0, counts: counts, scale: scale) } }
  func total(_ places: [[Place]]) -> Int { places.reduce(0) { $0 + $1.reduce(0) { $0 + ($1.vernier ? 2 : 1) } } }
  var scale = 1.0
  var places = place(scale)
  while total(places) > counts.holeMaxPoints {
    // the count falls with the spacing; the vernier points and the three-point minimum do not
    guard scale < 64 else {
      throw NotchedError(
        .profile, "the hole's contour has \(runs.count) curvature runs: too many for \(counts.holeMaxPoints) points")
    }
    scale *= max(1.05, Double(total(places)) / Double(counts.holeMaxPoints))
    places = place(scale)
  }

  func q(_ p: Point<PanelPixels>) -> Point<PanelPixels> { Point(x: quantised(p.x), y: quantised(p.y)) }
  // the matching reference spot lies 10 px outward; on a hole on the top edge, where that would be off the panel, it
  // lies 10 px to the side instead
  func referenceSpot(_ p: Point<PanelPixels>, _ n: Vector<PanelPixels>) -> Point<PanelPixels> {
    var r = p + n * 10
    if onTopEdge, r.y < 4 { r = Point(x: p.x + (n.dx < 0 ? -10 : 10), y: max(4, p.y)) }
    return q(r)
  }
  let gap = 3 + VernierWindow.half
  let centre = Point<PanelPixels>(x: (left + right) / 2, y: (top + bottom) / 2)
  var counter: [ContourSegment: Int] = [:]
  var plan: [SamplePoint] = []
  var vernierPoints: [SamplePoint] = []
  for (run, runPlaces) in zip(runs, places) {
    for pl in runPlaces {
      let i = run.stations[run.arc.indices.min { abs(run.arc[$0] - pl.offset) < abs(run.arc[$1] - pl.offset) }!]
      let p = q(stations[i])
      let n = normals[i]
      if pl.vernier, let stretch = run.stretch {
        let axis: Vector<PanelPixels>
        let segment: ContourSegment
        let testCentre: Point<PanelPixels>
        if stretch.vertical {
          axis = Vector(dx: n.dx < 0 ? -1 : 1, dy: 0)
          segment = axis.dx < 0 ? .holeLeft : .holeRight
          testCentre = q(Point(x: p.x, y: p.y >= centre.y ? bottom + gap : top - gap))
        } else {
          axis = Vector(dx: 0, dy: n.dy < 0 ? -1 : 1)
          segment = axis.dy < 0 ? .holeTop : .holeBottom
          testCentre = q(Point(x: p.x < centre.x ? left - gap : right + gap, y: p.y))
        }
        counter[segment, default: 0] += 1
        let k = counter[segment]!
        let v = SamplePoint(
          id: "V-\(segment.rawValue)-\(k)", task: .vernier, segment: segment, point: p, normal: axis,
          testCentre: testCentre)
        vernierPoints.append(v)
        plan.append(v)
        plan.append(
          SamplePoint(
            id: "M-\(segment.rawValue)-\(k)", task: .matching, segment: segment, point: p, normal: n,
            reference: referenceSpot(p, n)))
      } else {
        let segment = holeSegment(facing: n, arc: run.curved)
        counter[segment, default: 0] += 1
        plan.append(
          SamplePoint(
            id: "M-\(segment.rawValue)-\(counter[segment]!)", task: .matching, segment: segment, point: p, normal: n,
            reference: referenceSpot(p, n)))
      }
    }
  }

  // calibration, kept clear of the hole
  let cx = (Double(panelWidth) / 2).rounded(.down)
  let cy = (Double(panelHeight) / 2).rounded(.down)
  let quarter = (Double(panelHeight) / 4).rounded(.down)
  let keepOut = Rect<PanelPixels>(
    x: left - holeCalibrationClearance, y: top - holeCalibrationClearance,
    width: right - left + 2 * holeCalibrationClearance, height: bottom - top + 2 * holeCalibrationClearance)
  for anchorY in [cy, cy + quarter, cy - quarter] {
    let calibration = calibrationPoints(vernier: vernierPoints, anchor: Point(x: cx, y: anchorY))
    let clear = calibration.allSatisfy { p in
      let reach = calibrationReach(of: p)
      return !reach.overlaps(keepOut) && reach.minX >= 0 && reach.minY >= 0 && reach.maxX <= Double(panelWidth)
        && reach.maxY <= Double(panelHeight)
    }
    if clear { return plan + calibration }
  }
  throw NotchedError(
    .profile, "no room for calibration away from the hole: every place tried is off the panel or within 32 px of it")
}

/// The hole's runs: its stations grouped by curvature segment, round the closed contour, starting at the first
/// boundary after station 0.
private func holeRuns(_ stations: [Point<PanelPixels>], normals: [Vector<PanelPixels>], shape: ContourCurvature)
  -> [HoleRun]
{
  let n = stations.count
  let names = stations.indices.map { shape.vertexSegments[$0]?.name ?? "" }
  let first = (0..<n).first { names[$0] != names[($0 + n - 1) % n] } ?? 0
  var groups: [[Int]] = []
  for k in 0..<n {
    let i = (first + k) % n
    // a station with no segment lies on the panel's top edge, on a hole that meets it: not part of any run
    if names[i].isEmpty { continue }
    if let last = groups.last?.last, names[last] == names[i], (i + n - 1) % n == last {
      groups[groups.count - 1].append(i)
    } else {
      groups.append([i])
    }
  }
  let whole = groups.count == 1
  return groups.map { idx in
    var arc: [Double] = [0]
    for k in 1..<idx.count { arc.append(arc[k - 1] + stations[idx[k]].distance(to: stations[idx[k - 1]])) }
    let next = stations[(idx.last! + 1) % n]
    let length = arc.last! + stations[idx.last!].distance(to: next)
    let segment = shape.vertexSegments[idx[0]]!
    let curved = segment.kind.isCurved || whole
    let kappa = segment.kind.isCurved ? abs(segment.peakCurvature) : abs(segment.meanCurvature)
    var run = HoleRun(stations: idx, arc: arc, length: length, curved: curved, curvature: kappa, stretch: nil)
    if !curved { run.stretch = axisStretch(of: run, stations: stations) }
    return run
  }
}

/// The longest centred stretch of a straight run that lies along a panel axis, or nil when there is none: it grows
/// outward from the run's middle third while every station stays within `axisStraightTolerance` of the line through
/// its two ends, and needs a direction within `axisStraightAngle` of horizontal or vertical and a length of at
/// least a vernier window plus 4 px.
private func axisStretch(of run: HoleRun, stations: [Point<PanelPixels>]) -> (from: Double, to: Double, vertical: Bool)?
{
  let m = run.stations.count
  func point(_ k: Int) -> Point<PanelPixels> { stations[run.stations[k]] }
  func flat(_ a: Int, _ b: Int) -> Bool {
    let ab = point(b) - point(a)
    let length = ab.dot(ab).squareRoot()
    guard length > 0 else { return false }
    return (a...b).allSatisfy { k in
      let v = point(k) - point(a)
      return abs(v.dx * ab.dy - v.dy * ab.dx) / length <= axisStraightTolerance
    }
  }
  var a = m / 3
  var b = 2 * m / 3
  guard b > a, flat(a, b) else { return nil }
  var grown = true
  while grown {
    grown = false
    if a > 0, flat(a - 1, b) {
      a -= 1
      grown = true
    }
    if b < m - 1, flat(a, b + 1) {
      b += 1
      grown = true
    }
  }
  let chord = point(b) - point(a)
  let length = run.arc[b] - run.arc[a]
  guard length >= 2 * VernierWindow.half + 4 else { return nil }
  let vertical = abs(chord.dx) < abs(chord.dy)
  let off = vertical ? abs(chord.dx) : abs(chord.dy)
  guard off <= sin(axisStraightAngle) * length else { return nil }
  return (run.arc[a], run.arc[b], vertical)
}

/// A run's places, in order, at spacing stretched by `scale`.
private func holePlaces(_ run: HoleRun, counts: PlanCounts, scale: Double) -> [Place] {
  let h =
    min(
      max((0.4 / max(run.curvature, 1e-9)).squareRoot(), counts.holeArcSpacing),
      counts.holeStraightSpacing) * scale
  guard let stretch = run.stretch else {
    let n = max(3, Int((run.length / h).rounded(.up)))
    return (0..<n).map { Place(offset: (Double($0) + 0.5) * run.length / Double(n), vernier: false) }
  }
  var places: [Place] = []
  let span = stretch.to - stretch.from
  if stretch.vertical {
    for k in 0..<counts.perSide {
      places.append(Place(offset: stretch.from + (Double(k) + 0.5) / Double(counts.perSide) * span, vernier: true))
    }
  } else {
    let reach = min(bottomVernierReach, span / 2)
    for k in 0..<counts.bottomVernierPerEnd {
      let d = (Double(k) + 0.5) / Double(counts.bottomVernierPerEnd) * reach
      places.append(Place(offset: stretch.from + d, vernier: true))
      places.append(Place(offset: stretch.to - d, vernier: true))
    }
    places.sort { $0.offset < $1.offset }
  }
  // matching fills every gap wider than the spacing: between vernier places evenly, and from each end of the run
  // so that the first and last are within half a spacing of it
  var filled: [Place] = []
  func fillBetween(_ u: Double, _ v: Double) {
    let m = max(0, Int(((v - u) / h).rounded(.up)) - 1)
    guard m > 0 else { return }
    for j in 1...m { filled.append(Place(offset: u + Double(j) * (v - u) / Double(m + 1), vernier: false)) }
  }
  func fillEnd(_ w: Double) -> [Double] {
    let m = max(0, Int((w / h - 0.5).rounded(.up)))
    let d = w / (Double(m) + 0.5)
    return (0..<m).map { (Double($0) + 0.5) * d }
  }
  for o in fillEnd(places[0].offset) { filled.append(Place(offset: o, vernier: false)) }
  for (k, pl) in places.enumerated() {
    filled.append(pl)
    if k + 1 < places.count { fillBetween(pl.offset, places[k + 1].offset) }
  }
  for o in fillEnd(run.length - places.last!.offset).reversed() {
    filled.append(Place(offset: run.length - o, vernier: false))
  }
  return filled
}

/// The pixels a calibration point's stimulus can touch, its virtual housing's region included.
@_spi(Testing) public func calibrationReach(of p: SamplePoint) -> Rect<PanelPixels> {
  let s = stimulus(for: p, at: 0)
  let pts =
    s.primitives.flatMap(\.polygon)
    + s.cuts.flatMap { [Point(x: $0.region.minX, y: $0.region.minY), Point(x: $0.region.maxX, y: $0.region.maxY)] }
  let x0 = pts.map(\.x).min()!
  let y0 = pts.map(\.y).min()!
  return Rect(x: x0, y: y0, width: pts.map(\.x).max()! - x0, height: pts.map(\.y).max()! - y0)
}

extension Rect {
  /// Whether this rectangle and `other` share any area.
  func overlaps(_ other: Rect) -> Bool {
    minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
  }
}
