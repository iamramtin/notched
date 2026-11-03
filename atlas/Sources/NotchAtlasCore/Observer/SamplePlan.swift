// The sample plan: where to measure, from the current best contour. Segments are found from the contour's own
// curvature: straight sides and bottom, curved corners, and the shoulders, the top 8 rows where the cut-out meets
// the panel's border.
import Foundation

public struct PlanCounts: Equatable, Sendable {
  public var perSide = 4
  public var bottom = 5
  public var perCorner = 9
  public var perShoulder = 4
  public init() {}
}

/// Rows at the top of each side measured as the shoulder.
public let shoulderRows = 8.0

/// The sample plan for `contour` (closed, clockwise on screen, its top edge on the panel's border) on a panel
/// `panelWidth`×`panelHeight`:
/// - each side: `perSide` points, by vernier and by matching;
/// - the bottom: `bottom` points, by vernier and by matching;
/// - each corner: `perCorner` normals, by matching;
/// - each shoulder: `perShoulder` points in the top 8 rows, by matching;
/// - calibration: three vernier points (a left side, a right side, a bottom) and three matching points (visible
///   fractions near 1/4, 1/2, and 3/4) against a virtual housing near the panel's centre.
/// Points are spread evenly by arc length within each segment.
public func samplePlan(
  contour: [Point<PanelPixels>], panelWidth: Int, panelHeight: Int, counts: PlanCounts = PlanCounts()
) throws -> [SamplePoint] {
  let spacing = 0.2
  let stations = resampleClosed(contour, spacing: spacing)
  let normals = outwardNormals(stations, span: 5)
  let corners = cornerMask(normals: normals, spacing: spacing)
  let xs = stations.map(\.x)
  let ys = stations.map(\.y)
  let left = xs.min()!
  let right = xs.max()!
  let bottom = ys.max()!
  let centre = (left + right) / 2
  var runs: [ContourSegment: [Int]] = [:]
  for i in stations.indices where stations[i].y >= 0.05 {
    let p = stations[i]
    let n = normals[i]
    let isLeft = p.x < centre
    let segment: ContourSegment
    if p.y < shoulderRows {
      segment = isLeft ? .shoulderLeft : .shoulderRight
    } else if !corners[i] && abs(n.dx) > 0.95 {
      segment = n.dx < 0 ? .sideLeft : .sideRight
    } else if !corners[i] && n.dy > 0.95 {
      segment = .bottom
    } else {
      segment = isLeft ? .cornerLeft : .cornerRight
    }
    runs[segment, default: []].append(i)
  }
  func spread(_ segment: ContourSegment, _ count: Int) throws -> [Int] {
    guard let idx = runs[segment], idx.count >= count else {
      throw AtlasError(.profile, "the contour has too little \(segment.rawValue) for \(count) sample points")
    }
    // stations ordered along the contour from the segment's start; the run may wrap past index 0
    let sorted = idx.sorted()
    var ordered = sorted
    if let gap = sorted.indices.dropLast().first(where: { sorted[$0 + 1] - sorted[$0] > 1 }) {
      ordered = Array(sorted[(gap + 1)...]) + Array(sorted[...gap])
    }
    return (0..<count).map {
      ordered[min(ordered.count - 1, Int((Double($0) + 0.5) / Double(count) * Double(ordered.count)))]
    }
  }
  func q(_ p: Point<PanelPixels>) -> Point<PanelPixels> { Point(x: quantised(p.x), y: quantised(p.y)) }
  func referenceSpot(_ p: Point<PanelPixels>, _ n: Vector<PanelPixels>) -> Point<PanelPixels> {
    var r = p + n * 10
    if r.y < 4 { r = Point(x: p.x + (n.dx < 0 ? -10 : 10), y: max(4, p.y)) }
    return q(r)
  }
  let gap = 3 + VernierWindow.half
  var plan: [SamplePoint] = []
  for (segment, axis) in [
    (ContourSegment.sideLeft, Vector<PanelPixels>(dx: -1, dy: 0)), (.sideRight, Vector(dx: 1, dy: 0)),
  ] {
    for (k, i) in try spread(segment, counts.perSide).enumerated() {
      let p = q(stations[i])
      plan.append(
        SamplePoint(
          id: "V-\(segment.rawValue)-\(k + 1)", task: .vernier, segment: segment, point: p, normal: axis,
          testCentre: q(Point(x: p.x, y: bottom + gap))))
      plan.append(
        SamplePoint(
          id: "M-\(segment.rawValue)-\(k + 1)", task: .matching, segment: segment, point: p, normal: normals[i],
          reference: referenceSpot(p, normals[i])))
    }
  }
  for (k, i) in try spread(.bottom, counts.bottom).enumerated() {
    let p = q(stations[i])
    let beside = p.x < centre ? left - gap : right + gap
    plan.append(
      SamplePoint(
        id: "V-bottom-\(k + 1)", task: .vernier, segment: .bottom, point: p, normal: Vector(dx: 0, dy: 1),
        testCentre: q(Point(x: beside, y: p.y))))
    plan.append(
      SamplePoint(
        id: "M-bottom-\(k + 1)", task: .matching, segment: .bottom, point: p, normal: normals[i],
        reference: referenceSpot(p, normals[i])))
  }
  for (segment, count) in [
    (ContourSegment.cornerLeft, counts.perCorner), (.cornerRight, counts.perCorner),
    (.shoulderLeft, counts.perShoulder), (.shoulderRight, counts.perShoulder),
  ] {
    for (k, i) in try spread(segment, count).enumerated() {
      let p = q(stations[i])
      plan.append(
        SamplePoint(
          id: "M-\(segment.rawValue)-\(k + 1)", task: .matching, segment: segment, point: p, normal: normals[i],
          reference: referenceSpot(p, normals[i])))
    }
  }
  // calibration near the panel's centre, with the same window geometry as the real points
  let cx = Double(panelWidth) / 2
  let cy = Double(panelHeight) / 2
  let sideGap = bottom / 2 + gap
  let v0: [(String, Vector<PanelPixels>, Point<PanelPixels>, Point<PanelPixels>, Double)] = [
    ("V0-side-left", Vector(dx: -1, dy: 0), Point(x: cx - 60, y: cy), Point(x: cx - 60, y: cy + sideGap), 5.0 / 16),
    ("V0-side-right", Vector(dx: 1, dy: 0), Point(x: cx + 60, y: cy), Point(x: cx + 60, y: cy + sideGap), -3.0 / 16),
    ("V0-bottom", Vector(dx: 0, dy: 1), Point(x: cx, y: cy + 60), Point(x: cx - 40, y: cy + 60), 2.0 / 16),
  ]
  for (id, n, p, t, k) in v0 {
    plan.append(
      SamplePoint(
        id: id, task: .vernierCalibration, segment: .calibration, point: q(p), normal: n, testCentre: q(t), known: k))
  }
  let s = 1 / 2.0.squareRoot()
  let m0: [(String, Vector<PanelPixels>, Point<PanelPixels>, Double)] = [
    ("M0-quarter", Vector(dx: 0, dy: 1), Point(x: cx - 30, y: cy - 60), 12.0 / 16),
    ("M0-half", Vector(dx: -s, dy: s), Point(x: cx, y: cy - 60), 0),
    ("M0-three-quarters", Vector(dx: 1, dy: 0), Point(x: cx + 30, y: cy - 60), -12.0 / 16),
  ]
  for (id, n, p, k) in m0 {
    plan.append(
      SamplePoint(
        id: id, task: .matchingCalibration, segment: .calibration, point: q(p), normal: n, reference: q(p + n * 10),
        known: k))
  }
  return plan
}
