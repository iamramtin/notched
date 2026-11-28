// The observer engine against a simulated observer: fits, staircase, plan, stimuli, log, reduction, and the checks.
import Foundation
@_spi(Testing) import NotchedCore
import Testing

/// Errors of one reduced session against the truth, by quantity, px.
struct SessionErrors {
  var width: Double
  var centre: Double
  /// Vernier points on the sides.
  var sides: [Double]
  /// Vernier points on the bottom near the corners.
  var bottom: [Double]
  /// The final contour's vertices on the bottom's middle, where matching measures.
  var bottomMiddle: [Double]
  /// The final contour's vertices on corners and shoulders, below the top 1.5 px.
  var corners: [Double]
}

/// The truth's segments, by the shared definition.
let truthShape = try! ContourCurvature(ObserverRig.truth)

/// Measures a report against the rig's orthographic truth: vernier points on the sides and near the bottom's corners,
/// and the final contour's vertices on the bottom's middle and on the curved segments. A vertex's segment is that of
/// the nearest truth vertex.
func errors(_ r: ObserverReport) throws -> SessionErrors {
  let p = try #require(r.profile)
  var sides: [Double] = []
  var bottom: [Double] = []
  for e in r.estimates where e.point.task == .vernier && e.inRange {
    let err = e.offset - ObserverRig.orthographicOffset(e.point)
    if e.point.segment == .bottom { bottom.append(err) } else { sides.append(err) }
  }
  let truth = ObserverRig.truth
  let bottomSeg = truthShape.segments.first { $0.kind == .bottom }!
  let bottomEnds = [
    truthShape.point(at: bottomSeg.range.lowerBound).x, truthShape.point(at: bottomSeg.range.upperBound).x,
  ]
  var middle: [Double] = []
  var curved: [Double] = []
  for v in p.contour where v.y >= 1.5 {
    let i = truth.indices.min { truth[$0].distance(to: v.point) < truth[$1].distance(to: v.point) }!
    guard let seg = truthShape.vertexSegments[i] else { continue }
    let d = signedDistance(v.point, truth)
    if seg.kind.isCurved {
      curved.append(d)
    } else if seg.kind == .bottom, v.x > bottomEnds.min()! + bottomVernierReach,
      v.x < bottomEnds.max()! - bottomVernierReach
    {
      middle.append(d)
    }
  }
  let w = try #require(r.summary.width)
  let c = try #require(r.summary.centre)
  return SessionErrors(
    width: w.value - 368, centre: c.value - 1512, sides: sides, bottom: bottom, bottomMiddle: middle, corners: curved)
}

func p95(_ v: [Double]) -> Double { percentile95(v.map(abs)) ?? .nan }

@Suite struct PsychometricTests {
  @Test func fitRecoversAKnownFunctionWithADeterministicInterval() {
    var rng = SplitMix64(seed: 4)
    let truth = Psychometric(mu: 0.4, sigma: 0.2, lapse: 0.03)
    let data = (0..<400).map { _ -> Judgement in
      let x = -0.6 + 2 * rng.unit()
      return Judgement(x: x, positive: rng.unit() < truth.p(x))
    }
    let start = Psychometric(mu: 0, sigma: 0.5, lapse: 0.02)
    let f = fitWithInterval(data, start: start, seed: 7)
    #expect(abs(f.function.mu - 0.4) < 0.05 && abs(f.function.sigma - 0.2) < 0.07, "\(f.function)")
    #expect(f.lower < 0.4 && f.upper > 0.4, "[\(f.lower), \(f.upper)]")
    #expect(fitWithInterval(data, start: start, seed: 7) == f)
  }

  @Test func staircaseConvergesInThirtyFiveTrials() {
    var hits = 0
    for seed in 0..<20 as Range<UInt64> {
      var rng = SplitMix64(seed: seed)
      var st = PsiStaircase(grid: .vernier)
      let truth = Psychometric(mu: 0.8, sigma: 0.15, lapse: 0.02)
      for _ in 0..<35 {
        let x = st.next
        st.record(x: x, positive: rng.unit() < truth.p(x))
      }
      if abs(st.estimate.mu - 0.8) < 0.1 { hits += 1 }
    }
    #expect(hits >= 18, "\(hits) of 20 within 0.1 px")
  }

  @Test func chiSquareUpperTail() {
    #expect(abs(chiSquareTail(3.841, dof: 1) - 0.05) < 1e-3)
    #expect(abs(chiSquareTail(18.307, dof: 10) - 0.05) < 1e-3)
  }
}

@Suite struct ObserverPlanTests {
  @Test func planHasTheSpecifiedPoints() throws {
    let plan = try samplePlan(contour: ObserverRig.start, panelWidth: 3024, panelHeight: 1964)
    func count(_ t: ObserverTask, _ s: ContourSegment) -> Int { plan.filter { $0.task == t && $0.segment == s }.count }
    #expect(count(.vernier, .sideLeft) == 4 && count(.vernier, .sideRight) == 4 && count(.vernier, .bottom) == 4)
    #expect(count(.matching, .sideLeft) == 4 && count(.matching, .sideRight) == 4 && count(.matching, .bottom) == 9)
    #expect(count(.matching, .cornerLeft) == 9 && count(.matching, .cornerRight) == 9)
    #expect(count(.matching, .shoulderLeft) == 4 && count(.matching, .shoulderRight) == 4)
    #expect(count(.vernierCalibration, .calibration) == 12 && count(.matchingCalibration, .calibration) == 3)
    #expect(Set(plan.map(\.id)).count == plan.count)
    #expect(
      plan.filter { !$0.task.isCalibration }.allSatisfy {
        ($0.point.x * 16).rounded() == $0.point.x * 16 && ($0.point.y * 16).rounded() == $0.point.y * 16
      })
    #expect(plan.filter { $0.segment == .shoulderLeft || $0.segment == .shoulderRight }.allSatisfy { $0.point.y < 8 })
  }

  /// Bottom vernier points lie within 40 px of a corner; the bottom's middle is matching only.
  @Test func bottomVernierStaysNearTheCorners() throws {
    let plan = try samplePlan(contour: ObserverRig.start, panelWidth: 3024, panelHeight: 1964)
    let shape = try ContourCurvature(resampleClosed(ObserverRig.start, spacing: 0.2), topTolerance: 0.05)
    let b = shape.segments.first { $0.kind == .bottom }!
    let ends = [shape.point(at: b.range.lowerBound).x, shape.point(at: b.range.upperBound).x]
    for v in plan where v.task == .vernier && v.segment == .bottom {
      #expect(ends.map { abs($0 - v.point.x) }.min()! <= bottomVernierReach + 0.5, "\(v.id) at \(v.point.x)")
    }
    let middle = plan.filter { $0.id.hasPrefix("M-bottom-mid-") }
    #expect(middle.count == 5)
    #expect(middle.allSatisfy { m in ends.allSatisfy { abs($0 - m.point.x) > bottomVernierReach } })
  }

  /// Every vertex point has a V0 point with the same gap and orientation, its edge on a stripe boundary across the
  /// stripes or a pixel boundary along them.
  @Test func everyVernierPointHasItsOwnCalibration() throws {
    let plan = try samplePlan(contour: ObserverRig.start, panelWidth: 3024, panelHeight: 1964)
    let byID = Dictionary(uniqueKeysWithValues: plan.map { ($0.id, $0) })
    var phases = Set<Int>()
    for v in plan where v.task == .vernier {
      let c = try #require(byID["V0-" + v.id.dropFirst(2)], "\(v.id) has no V0 point")
      #expect(c.normal == v.normal)
      #expect(abs(vernierGap(c) - vernierGap(v)) < 1e-9)
      let k = try #require(c.known)
      let edge = c.normal.dy == 0 ? c.point.x + c.normal.dx * k : c.point.y + c.normal.dy * k
      let thirds = edge * 3
      if c.normal.dy == 0 {
        #expect(abs(thirds - thirds.rounded()) < 1e-9, "\(c.id) edge \(edge)")
        phases.insert(Int(thirds.rounded()) % 3)
      } else {
        #expect(abs(edge - edge.rounded()) < 1e-9, "\(c.id) edge \(edge)")
      }
    }
    #expect(phases == [0, 1, 2], "every stripe phase is calibrated")
  }

  /// A V0 cut on a stripe boundary sends the same light as a physical edge there.
  @Test func subpixelCutMatchesAPhysicalEdge() throws {
    let plan = try samplePlan(contour: ObserverRig.start, panelWidth: 3024, panelHeight: 1964)
    for c in plan where c.task.isCalibration {
      let k = try #require(c.known)
      let edge = halfPlane(at: c.point, normal: c.normal, offset: k, reach: 24).polygon
      if c.task == .vernierCalibration {
        let cut = vernierEquivalent(c, occluder: nil, layout: .assumed, cut: virtualHousing(c))
        let physical = vernierEquivalent(c, occluder: edge, layout: .assumed)
        #expect(abs(cut - physical) < 1e-9, "\(c.id)")
      } else {
        let cut = barFraction(c, occluder: nil, layout: .assumed, cut: virtualHousing(c))
        #expect(abs(cut - visibleFraction(at: c.point, normal: c.normal, delta: k, layout: .assumed)) < 1e-9, "\(c.id)")
      }
    }
  }

  /// Through RGB stripes, a vertical edge a third of a pixel in hides the red stripe: about 23% of the light, not a
  /// third. Along the stripes, an edge a third of a pixel down hides a share set by the black matrix.
  @Test func stripesWeighTheLightAnEdgeHides() {
    // the bar runs along x from 99 to 102 in row 100; the housing covers x below 100⅓: all of pixel 99 and the
    // leftmost stripe of pixel 100, which is red
    let c = Point<PanelPixels>(x: 100.5, y: 100.5)
    let across = visibleFraction(at: c, normal: Vector(dx: 1, dy: 0), delta: -1.0 / 6, layout: .assumed)
    let uniformAcross = visibleFraction(at: c, normal: Vector(dx: 1, dy: 0), delta: -1.0 / 6, layout: .uniform)
    #expect(abs(uniformAcross - (2.0 / 3 + 1) / 3) < 1e-9)
    #expect(abs(across - ((1 - SubpixelLayout.assumed.weights[0]) + 1) / 3) < 1e-9, "\(across)")
    // along the stripes: the bar runs along y from 99 to 102 in column 100; the housing above y 100⅓ covers row 99
    // and, of row 100, the black matrix's top 0.05 and 0.283 of the 0.9 lit height
    let down = visibleFraction(at: c, normal: Vector(dx: 0, dy: 1), delta: -1.0 / 6, layout: .assumed)
    let lit = (0.95 - 1.0 / 3) / 0.9
    #expect(abs(down - (lit + 1) / 3) < 1e-9, "\(down)")
  }

  /// A rendered vernier boundary moves by exactly 1/16 px per step: the window's total light changes by 1/16 of its
  /// height for each step.
  @Test func renderedBoundaryMovesInSixteenths() throws {
    let p = try #require(
      try samplePlan(contour: ObserverRig.start, panelWidth: 3024, panelHeight: 1964).first { $0.id == "V-side-left-1" }
    )
    let c = try #require(p.testCentre)
    let box = PixelRect(x: Int(c.x) - 20, y: Int(c.y) - 4, width: 40, height: 8)
    var totals: [Double] = []
    for k in 0..<17 {
      totals.append(render(stimulus(for: p, at: Double(k) / 16), bounds: box).reduce(0, +))
    }
    for (a, b) in zip(totals, totals.dropFirst()) { #expect(abs((a - b) - 6.0 / 16) < 1e-9, "\(a - b)") }
  }

  @Test func matchingModel() {
    let c = Point<PanelPixels>(x: 100.5, y: 50.5)
    let n = Vector<PanelPixels>(dx: 0, dy: 1)
    #expect(abs(visibleFraction(at: c, normal: n, delta: 0) - 0.5) < 1e-9)
    #expect(abs(visibleFraction(at: c, normal: n, delta: 0.75) - 0.25) < 1e-9)
    for f in [0.1, 0.3, 0.5, 0.8] {
      let d = offsetForFraction(f, at: c, normal: n)
      #expect(abs(visibleFraction(at: c, normal: n, delta: d) - f) < 1e-9)
    }
  }

  @Test func appendedLinesMakeTheLog() throws {
    var o = ObserverRig.observer(seed: 1)
    var h = try ObserverRig.header(seed: 1)
    h.trialsPerPoint = 2
    h.calibrationTrials = 2
    let run = try simulateSession(header: h, observer: &o)
    let appended = try run.headerLine() + run.records.flatMap { try run.line(for: $0) }
    let whole = try run.logBytes()
    #expect(appended == whole)
  }

  @Test func probeSeedIsAValidSeedProfile() throws {
    let start = probeStart(
      reported: rect(1328, 0, 368, 64), model: "Test1,1", panelWidth: 3024, panelHeight: 1964, radius: 16)
    var probe = Probe(start: start, rows: defaultProbeRows(start))
    _ = runProbe(&probe, truth: ObserverRig.truthRows)
    let p = try seedProfile(
      from: probe.result(updated: ""), key: ObserverRig.key, fingerprint: ObserverRig.fingerprint, method: .probe,
      contributor: "sim", date: "2026-11-03")
    #expect(p.status == .seed && !p.status.isAuthoritative)
    #expect(try validateProfile(bytes: try p.fileBytes()).problems == [])
    #expect(p.contour.allSatisfy { abs(signedDistance($0.point, ObserverRig.truth)) < 1.5 })
  }

  @Test func keysMapToAnswersPerTask() throws {
    let plan = try samplePlan(contour: ObserverRig.start, panelWidth: 3024, panelHeight: 1964)
    let left = plan.first { $0.id == "V-side-left-1" }!
    let right = plan.first { $0.id == "V-side-right-1" }!
    let bottom = plan.first { $0.id == "V-bottom-1" }!
    let m = plan.first { $0.id == "M-corner-left-1" }!
    // outward: left on the left side, right on the right side, down on the bottom, the reference brighter
    #expect(answer(for: .left, at: left) == .positive && answer(for: .right, at: left) == .negative)
    #expect(answer(for: .right, at: right) == .positive && answer(for: .left, at: right) == .negative)
    #expect(answer(for: .down, at: bottom) == .positive && answer(for: .up, at: bottom) == .negative)
    #expect(answer(for: .up, at: m) == .positive && answer(for: .down, at: m) == .negative)
    #expect(
      answer(for: .up, at: left) == nil && answer(for: .left, at: bottom) == nil && answer(for: .left, at: m) == nil)
    #expect(plan.allSatisfy { answer(for: .space, at: $0) == .cantTell })
  }

  @Test func matchingTrialsSitOnMidGrey() throws {
    let plan = try samplePlan(contour: ObserverRig.start, panelWidth: 3024, panelHeight: 1964)
    #expect(stimulus(for: plan.first { $0.task == .matching }!, at: 0.5).background == matchingSurround)
    #expect(stimulus(for: plan.first { $0.task == .vernier }!, at: 0).background == 0)
  }

  @Test func pentadiagonalSolverMatchesDense() {
    var rng = SplitMix64(seed: 2)
    let n = 12
    let off1 = (0..<n).map { _ in rng.unit() - 0.5 }
    let off2 = (0..<n).map { _ in rng.unit() - 0.5 }
    let diag = (0..<n).map { _ in 4 + rng.unit() }
    let rhs = (0..<n).map { _ in rng.unit() }
    var dense = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
    for i in 0..<n {
      dense[i][i] = diag[i]
      if i + 1 < n {
        dense[i][i + 1] = off1[i]
        dense[i + 1][i] = off1[i]
      }
      if i + 2 < n {
        dense[i][i + 2] = off2[i]
        dense[i + 2][i] = off2[i]
      }
    }
    let a = solveBanded(diag: diag, off1: off1, off2: off2, rhs: rhs)
    let b = solveLinear(dense, rhs)!
    for (x, y) in zip(a, b) { #expect(abs(x - y) < 1e-9) }
  }

  /// Straight rows trace exactly; corner rows, where the edge runs nearly along the row, do not, and the error says so.
  @Test func rowContourReportsItsApproximation() throws {
    let straight = RowMask(
      model: "Test1,1", panelWidth: 300, panelHeight: 200, rows: Array(repeating: [100, 200], count: 20), source: "",
      updated: "")
    #expect(try straight.rowContour().areaError < 1e-6)
    let (contour, err) = try ObserverRig.truthRows.rowContour()
    #expect(err > 0.05 && err < 1.5, "largest row area difference \(err) px²")
    #expect(contour.allSatisfy { abs(signedDistance($0, ObserverRig.truth)) < 1.5 })
  }
}

@Suite(.serialized) struct ObserverSessionTests {
  @Test func logRoundTripsAndReductionIsDeterministic() throws {
    var o = ObserverRig.observer(seed: 11)
    let run = try simulateSession(header: try ObserverRig.header(seed: 10), observer: &o)
    let bytes = try run.logBytes()
    let log = try TrialLog.parse(bytes)
    #expect(log.trials.count == 55 * 35 + 15 * 70 && log.trials == run.records)
    #expect(log.header.plan == run.header.plan)
    let a = try reduceObserverLogs([log])
    let b = try reduceObserverLogs([try TrialLog.parse(bytes)])
    let pa = try #require(a.profile)
    let pb = try #require(b.profile)
    #expect(try pa.fileBytes() == pb.fileBytes())
    #expect(try validateProfile(bytes: try pa.fileBytes()).problems == [])
    #expect(pa.status == .seed, "simulated evidence never gives more than seed")
    #expect(a.eligibleStatus == .measured)
    #expect(Set(pa.measurements.map(\.method)) == [.observerVernier, .observerMatching])
    #expect(pa.instrumentVerification == .none && pa.alignment == .reflection && pa.observer?.handle == "sim")
    #expect(pa.evidenceDigest == log.digest)
  }

  /// A log written before the rename names its format notchatlas-observer-log, and reads as it did; another name is
  /// refused.
  @Test func logsFromBeforeTheRenameStillRead() throws {
    var o = ObserverRig.observer(seed: 11)
    let run = try simulateSession(header: try ObserverRig.header(seed: 10), observer: &o)
    let text = String(decoding: try run.logBytes(), as: UTF8.self)
    #expect(text.contains("\"notched-observer-log/2\""))
    let old = try TrialLog.parse(
      Array(text.replacingOccurrences(of: "notched-observer-log/2", with: "notchatlas-observer-log/2").utf8))
    #expect(old.trials == run.records && old.header.plan == run.header.plan)
    #expect(throws: NotchedError.self) {
      _ = try TrialLog.parse(Array(text.replacingOccurrences(of: "notched-observer-log/2", with: "other-log/2").utf8))
    }
  }

  /// The log's bytes with the header's `subpixels` key removed and its format named `format`.
  private func logWithoutLayout(seed: UInt64, format: String) throws -> [UInt8] {
    var o = ObserverRig.observer(seed: seed ^ 0xabcdef)
    let run = try simulateSession(header: try ObserverRig.header(seed: seed), observer: &o)
    let text = String(decoding: try run.logBytes(), as: UTF8.self)
    var lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    var header = try #require(try JSONValue.parse(Array(lines[0].utf8)).objectValue)
    #expect(header["subpixels"] != nil)
    header["subpixels"] = nil
    header["format"] = .string(format)
    lines[0] = String(decoding: try JSONValue.object(header).canonicalCompact(), as: UTF8.self)
    return Array(lines.joined(separator: "\n").utf8)
  }

  /// A format 2 log without a layout is refused by name; a format 1 log, which records none, reduces as an evenly lit
  /// pixel.
  @Test(arguments: ["notched-observer-log/2", "notchatlas-observer-log/2"])
  func aLaterLogWithoutALayoutIsRefused(format: String) throws {
    let bytes = try logWithoutLayout(seed: 1, format: format)
    do {
      _ = try TrialLog.parse(bytes)
      Issue.record("a \(format) log without subpixels was read")
    } catch let e as NotchedError {
      #expect(e.code == .file)
      #expect(e.message.contains("format \(format) needs a subpixel layout"), "\(e.message)")
    }
  }

  @Test func aFormatOneLogWithoutALayoutIsEvenlyLit() throws {
    let log = try TrialLog.parse(try logWithoutLayout(seed: 1, format: "notchatlas-observer-log/1"))
    #expect(log.header.subpixels == .uniform)
  }

  /// A point's vertex sigma takes the larger half of its interval, so an asymmetric interval is not narrowed to its
  /// mean.
  @Test func boundsUseTheLargerHalfOfAnAsymmetricInterval() throws {
    let r = try reduceObserverLogs([try ObserverRig.log(seed: 3)])
    let profile = try #require(r.profile)
    // the points the contour is fitted to: in range, every vernier point and the matching points with no vernier twin
    let paired = Set(r.estimates.filter { $0.point.task == .vernier }.map { "M-" + $0.point.id.dropFirst(2) })
    let contour = r.estimates.filter {
      $0.inRange && ($0.point.task == .vernier || ($0.point.task == .matching && !paired.contains($0.point.id)))
    }
    let asymmetric = contour.filter { abs(($0.upper - $0.offset) - ($0.offset - $0.lower)) > 0.01 }
    #expect(!asymmetric.isEmpty, "the session has no point with an asymmetric interval")
    for e in r.estimates {
      #expect(e.boundSigma >= e.sigma - 1e-12)
      #expect(abs(e.boundSigma - max(e.upper - e.offset, e.offset - e.lower) / 1.96) < 1e-12)
    }
    // a vertex at an asymmetric point's measured position is at least that point's boundSigma
    for e in asymmetric where e.point.segment.isStraight {
      let qx = e.point.point.x + e.point.normal.dx * e.offset
      let qy = e.point.point.y + e.point.normal.dy * e.offset
      let nearest = try #require(profile.contour.min { hypot($0.x - qx, $0.y - qy) < hypot($1.x - qx, $1.y - qy) })
      #expect(
        try #require(nearest.sigma) >= e.boundSigma - 0.001,
        "\(e.point.id): vertex \(nearest.sigma ?? -1), bound \(e.boundSigma), mean \(e.sigma)")
    }
    for b in r.segmentBounds {
      let e = r.estimates.filter { $0.point.segment == b.segment && $0.point.task == b.task && $0.inRange }
      #expect(b.bound == percentile95(e.map { 1.96 * $0.boundSigma }))
    }
  }

  /// Only vertices on a corner or shoulder are widened: a straight vertex's sigma is a point's bound, never the
  /// corner factor times one, even beside the last straight point before a corner.
  @Test func straightVerticesAreNotWidenedByANeighbouringCorner() throws {
    let r = try reduceObserverLogs([try ObserverRig.log(seed: 3)])
    let profile = try #require(r.profile)
    let curved = curvedVertices(profile.polygon)
    let largest = try #require(r.estimates.filter(\.inRange).map(\.boundSigma).max())
    var straight = 0
    var widened = 0
    for (i, v) in profile.contour.enumerated() where (v.sigma ?? 0) > 0 && !curved[i] {
      straight += 1
      if (v.sigma ?? 0) > largest + 1e-9 { widened += 1 }
    }
    #expect(straight > 20, "\(straight)")
    #expect(widened == 0, "\(widened) of \(straight) straight vertices exceed the largest point bound \(largest)")
  }

  /// A point inserted between a widened vertex and a straight one takes the larger sigma, so it carries the widened
  /// bound; its flag must say so. No vertex carrying a bound above the largest point bound counts as straight.
  @Test func noVertexCarryingAWidenedBoundCountsAsStraight() throws {
    let log = try ObserverRig.log(seed: 3)
    let r = try reduceObserverLogs([log])
    let (vertices, curved) = try measuredContour(
      start: log.header.start, estimates: contourEstimates(r.estimates), panelWidth: log.header.key.panelWidth,
      panelHeight: log.header.key.panelHeight)
    let largest = try #require(r.estimates.filter(\.inRange).map(\.boundSigma).max())
    #expect(vertices.count == curved.count)
    var widened = 0
    var unflagged = 0
    for (v, isCurved) in zip(vertices, curved) where (v.sigma ?? 0) > 0 {
      if (v.sigma ?? 0) > largest + 1e-9 {
        widened += 1
        if !isCurved { unflagged += 1 }
      }
    }
    #expect(widened > 0, "no vertex carries a widened bound")
    #expect(unflagged == 0, "\(unflagged) of \(widened) vertices above the largest point bound count as straight")
  }

  /// A point inserted between two vertices takes the larger sigma and is flagged when either is; a vertex that was
  /// there is flagged as given, so a flagged vertex beside a long gap keeps its flag across the points inserted.
  @Test func subdivideFlagsAnInsertedPointWhenEitherNeighbourIsFlagged() {
    // a closed contour of three vertices; only the gap from the first to the second is long
    let v = [
      ContourVertex(x: 0, y: 0, sigma: 0.5), ContourVertex(x: 3, y: 0, sigma: 0.1),
      ContourVertex(x: 3, y: 0.1, sigma: 0.1),
    ]
    let (out, flags, measured) = subdivide(v, corners: [true, false, false], measured: [true, true, true])
    #expect(out.count == flags.count && out.count == measured.count)
    #expect(out.count > v.count, "no point was inserted")
    // the inserted points lie strictly between the first and second vertex
    let inserted = out.indices.filter { out[$0].x > 0 && out[$0].x < 3 && out[$0].y == 0 }
    #expect(!inserted.isEmpty)
    for i in inserted {
      #expect(flags[i], "inserted point \(i) beside a flagged vertex is straight")
      #expect(out[i].sigma == 0.5)
    }
    // the first vertex keeps its flag, the others theirs
    #expect(flags[0] && !flags[out.firstIndex { $0.x == 3 && $0.y == 0 }!])
  }

  /// When the contour's curvature cannot be computed (fewer than four vertices), a vertex is widened when either
  /// sample point beside it along the arc is a corner or shoulder point, never left unwidened.
  @Test func widenedVerticesFallBackToTheNeighbouringPoints() {
    let contour = (0..<3).map { Point<PanelPixels>(x: Double($0), y: 1) }
    let flags = widenedVertices(
      contour: contour, vertexArcs: [1.0, 2.5, nil], pointArcs: [0, 2, 3, 4], pointCurved: [false, true, false, false])
    // 1.0 lies between points 0 and 2 (one curved); 2.5 between points 2 and 3 (one curved); nil is a border vertex
    #expect(flags == [true, true, false])
    let none = widenedVertices(
      contour: contour, vertexArcs: [3.5, 5.0], pointArcs: [0, 2, 3, 4], pointCurved: [false, true, false, false])
    #expect(none == [false, false])
  }

  /// Pooling sessions keeps the larger half of each session's interval: a layout-made asymmetric interval is not
  /// narrowed to its mean. A pooled point's bound is the standard error of the sigma-weighted mean, taking each
  /// session's larger half as its standard error: sqrt(sum w²b²) / sum w. Where the sessions' bound-to-sigma ratios
  /// differ this is wider than the inverse-variance combination of the bounds alone (sigma 1, 1 and bound 2, 1:
  /// 1.118 against 0.894).
  @Test func pooledBoundKeepsTheLargerHalf() throws {
    let a = try reduceObserverLogs([try ObserverRig.log(seed: 3)])
    let b = try reduceObserverLogs([try ObserverRig.log(seed: 4)])
    let both = try reduceObserverLogs([try ObserverRig.log(seed: 3), try ObserverRig.log(seed: 4)])
    var checked = 0
    var asymmetric = 0
    var wider = 0
    for p in both.estimates where p.inRange {
      guard let x = a.estimates.first(where: { $0.point.id == p.point.id && $0.inRange }),
        let y = b.estimates.first(where: { $0.point.id == p.point.id && $0.inRange })
      else { continue }
      let wx = 1 / (x.sigma * x.sigma)
      let wy = 1 / (y.sigma * y.sigma)
      let expected =
        ((wx * x.boundSigma) * (wx * x.boundSigma) + (wy * y.boundSigma) * (wy * y.boundSigma))
        .squareRoot() / (wx + wy)
      let narrower = 1 / (1 / (x.boundSigma * x.boundSigma) + 1 / (y.boundSigma * y.boundSigma)).squareRoot()
      if expected - narrower > 1e-3 { wider += 1 }
      #expect(abs(p.boundSigma - expected) < 1e-9, "\(p.point.id): \(p.boundSigma), expected \(expected)")
      checked += 1
      if x.boundSigma > x.sigma + 0.005 || y.boundSigma > y.sigma + 0.005 { asymmetric += 1 }
    }
    #expect(checked > 50, "\(checked)")
    #expect(asymmetric > 0, "no pooled point had an asymmetric session interval")
    #expect(wider > 0, "no pooled point where the standard error of the mean exceeds the combined bounds")
  }

  /// A clean observer over several sessions: the 95th percentile of each quantity's error within the expected bound.
  @Test func cleanObserverWithinExpectedBounds() throws {
    var all = SessionErrors(width: 0, centre: 0, sides: [], bottom: [], bottomMiddle: [], corners: [])
    var widths: [Double] = []
    var centres: [Double] = []
    for seed in 1...12 as ClosedRange<UInt64> {
      let r = try reduceObserverLogs([try ObserverRig.log(seed: seed)])
      let blockingFailures = r.checks.filter { $0.blocking && !$0.passed }.map(\.name)
      #expect(blockingFailures.isEmpty, "\(blockingFailures)")
      #expect(r.checks.first { $0.name == "fatigue" }?.passed == true)
      let e = try errors(r)
      widths.append(e.width)
      centres.append(e.centre)
      all.sides += e.sides
      all.bottom += e.bottom
      all.bottomMiddle += e.bottomMiddle
      all.corners += e.corners
    }
    print(
      "observer bounds: width \(p95(widths)), centre \(p95(centres)), sides \(p95(all.sides)), bottom near corners \(p95(all.bottom)), bottom middle \(p95(all.bottomMiddle)), corners and shoulders \(p95(all.corners))"
    )
    // with vernier spread growing with the windows' gap, and the light cut by RGB stripes: 12 sessions give width
    // 0.33, centre 0.21, sides 0.43, bottom near the corners 0.31, bottom middle 0.23, corners and shoulders 0.43
    // (docs/measuring.md). The seeded sessions repeat exactly, so each bound is the documented figure plus the 0.01
    // its rounding and float drift across platforms allow.
    #expect(p95(widths) <= 0.34, "width \(p95(widths))")
    #expect(p95(centres) <= 0.22, "centre \(p95(centres))")
    #expect(p95(all.sides) <= 0.44, "sides \(p95(all.sides))")
    #expect(p95(all.bottom) <= 0.32, "bottom near the corners \(p95(all.bottom))")
    #expect(p95(all.bottomMiddle) <= 0.24, "bottom middle \(p95(all.bottomMiddle))")
    #expect(p95(all.corners) <= 0.44, "corners and shoulders \(p95(all.corners))")
  }

  @Test func calibrationRemovesAKnownObserverBias() throws {
    let r = try reduceObserverLogs([
      try ObserverRig.log(seed: 3) {
        $0.vernierBias = 0.3
        $0.matchingBias = 0.06
      }
    ])
    let raw = r.estimates.filter { $0.point.task == .vernier }.map {
      $0.fit.function.mu - ObserverRig.orthographicOffset($0.point)
    }
    #expect(raw.reduce(0, +) / Double(raw.count) > 0.2, "uncorrected, the bias shows")
    let e = try errors(r)
    #expect(p95(e.sides) <= 0.5 && p95(e.bottom) <= 0.4, "sides \(p95(e.sides)), bottom \(p95(e.bottom))")
    #expect(p95(e.corners) <= 0.55, "corners \(p95(e.corners))")
    // twelve V0 points, each from 70 trials at its own gap: their mean finds the bias, each within its interval
    let biases = r.summary.vernier.map(\.bias)
    let meanBias: Double = biases.map(\.value).reduce(0, +) / Double(biases.count)
    #expect(abs(meanBias - 0.3) < 0.08)
    #expect(biases.filter { $0.lower <= 0.3 && 0.3 <= $0.upper }.count >= 10, "\(biases)")
  }

  /// The eye 30 mm right of every ring: both sides move the same way, so the width holds and the centre moves by
  /// d·tanθ = 5 px × 300 / 5000 = 0.3 px, away from the eye. Exactly, through the stripes, at the observer's true
  /// answers mapped by the reduction's conversion; and over three simulated sessions, the width within its scatter.
  @Test func widthIsInvariantToALateralHeadOffset() throws {
    let header = try ObserverRig.header(seed: 5)
    let run = try ObserverRun(header: header)
    var schedule: [String: Int] = [:]
    var r = run
    while let t = r.next() {
      if schedule[t.point.id] == nil { schedule[t.point.id] = t.block }
      r.record(.positive, milliseconds: 0)
    }
    func edges(_ offset: Double) -> (left: Double, right: Double) {
      var o = ObserverRig.observer(seed: 5)
      o.alignmentError = 0
      o.headOffset = Vector(dx: offset, dy: 0)
      var left: [Double] = []
      var right: [Double] = []
      for p in header.plan where p.task == .vernier && p.segment != .bottom {
        o.align(to: run.ring(block: schedule[p.id]!))
        let e = vernierEdge(fromRendered: o.truePSE(p), p, layout: header.subpixels)
        if p.segment == .sideLeft { left.append(p.point.x - e) } else { right.append(p.point.x + e) }
      }
      return (left.reduce(0, +) / Double(left.count), right.reduce(0, +) / Double(right.count))
    }
    let a = edges(0)
    let b = edges(300)
    #expect(abs((b.right - b.left) - (a.right - a.left)) < 0.02, "width \(a) then \(b)")
    #expect(abs((b.right + b.left) / 2 - (a.right + a.left) / 2 + 0.3) < 0.03, "centre \(a) then \(b)")

    func session(_ seed: UInt64, _ offset: Double) throws -> SessionErrors {
      try errors(
        try reduceObserverLogs([
          try ObserverRig.log(seed: seed) {
            $0.alignmentError = 0
            $0.headOffset = Vector(dx: offset, dy: 0)
          }
        ]))
    }
    var dw: [Double] = []
    var dc: [Double] = []
    for seed in [5, 15, 25] as [UInt64] {
      let aligned = try session(seed, 0)
      let moved = try session(seed, 300)
      dw.append(moved.width - aligned.width)
      dc.append(moved.centre - aligned.centre)
    }
    #expect(abs(dw.reduce(0, +) / 3) < 0.15, "width moved \(dw)")
    #expect(dc.reduce(0, +) / 3 < 0, "centre moved \(dc), not away from the eye")
  }

  /// Without reflection alignment, intervals widen by the parallax a fixed head position could carry.
  @Test func fixedAlignmentWidensIntervals() throws {
    let log = try ObserverRig.log(seed: 9)
    var header = log.header
    header.alignment = .fixed
    var o = ObserverRig.observer(seed: 9 ^ 0xabcdef)
    let fixed = try TrialLog.parse(try simulateSession(header: header, observer: &o).logBytes())
    let a = try reduceObserverLogs([log])
    let b = try reduceObserverLogs([fixed])
    let side = "V-side-left-1"
    let wa = a.estimates.first { $0.point.id == side }!
    let wb = b.estimates.first { $0.point.id == side }!
    #expect(wb.upper - wb.lower > wa.upper - wa.lower + 0.05, "\(wa.upper - wa.lower) then \(wb.upper - wb.lower)")
    #expect(b.profile?.alignment == .fixed)
  }

  @Test func fatigueTripsItsCheck() throws {
    let r = try reduceObserverLogs([try ObserverRig.log(seed: 6) { $0.lapseGrowth = 0.0002 }])
    #expect(r.checks.first { $0.name == "fatigue" }?.passed == false)
    #expect(r.lapseByBlock.last! > r.lapseByBlock.first! + 0.2, "\(r.lapseByBlock)")
    #expect(r.summary.canCorroborate == false)
  }

  @Test func dimmingBiasTripsItsCheck() throws {
    let r = try reduceObserverLogs([try ObserverRig.log(seed: 7) { $0.referenceGain = 1.3 }])
    #expect(r.checks.first { $0.name == "matching-bias" }?.passed == false)
    #expect(r.profile == nil, "corner data cannot count")
  }

  @Test func unknownTransferCurveTripsItsCheck() throws {
    let r = try reduceObserverLogs([try ObserverRig.log(seed: 8) { $0.transfer = { pow($0, 2.2) } }])
    let failed = r.checks.filter { !$0.passed }.map(\.name)
    #expect(failed.contains("matching-bias") || failed.contains("matching-transfer"), "\(failed)")
    #expect(r.profile == nil)
  }

  /// Logs that started from different contours measure different normals, so their points cannot be pooled.
  @Test func logsFromDifferentStartsAreRefused() throws {
    var o = ObserverRig.observer(seed: 31)
    let bytes = try simulateSession(header: try ObserverRig.header(seed: 31), observer: &o).logBytes()
    let a = try TrialLog.parse(bytes)
    var moved = try ObserverRig.header(seed: 31)
    moved.start = moved.start.map { Point(x: $0.x, y: $0.y + 0.5) }
    let trialLines = bytes[(try #require(bytes.firstIndex(of: 0x0a)) + 1)...]
    let b = try TrialLog.parse(try ObserverRun(header: moved).logBytes() + trialLines)
    #expect(b.header.plan == a.header.plan && b.header.start != a.header.start)
    #expect(throws: NotchedError.self) { try reduceObserverLogs([a, b]) }
  }

  @Test func twoSessionsOnDifferentDaysCorroborate() throws {
    let a = try ObserverRig.log(seed: 21, date: "2026-11-03")
    let b = try ObserverRig.log(seed: 22, date: "2026-11-05")
    let r = try reduceObserverLogs([a, b])
    #expect(r.eligibleStatus == .corroborated, "\(r.checks.filter { !$0.passed })")
    #expect(r.profile?.status == .seed)
    let profile = try #require(r.profile)
    #expect(try validateProfile(bytes: try profile.fileBytes()).problems == [])
    let sameDay = try reduceObserverLogs([a, try ObserverRig.log(seed: 22, date: "2026-11-03")])
    #expect(sameDay.eligibleStatus == .measured)
  }
}

/// The share of a profile's measured vertices (sigma above 0, 1.5 px or more below the panel's top) within 1.96 sigma
/// of the truth, by the truth's segment kind at the nearest truth vertex.
/// A reduction of one log, and the widening flags the code gave its contour's vertices.
struct WidenedReduction: Sendable {
  var report: ObserverReport
  var widened: [Bool]
}

func widenedReduction(of log: TrialLog) throws -> WidenedReduction {
  let report = try reduceObserverLogs([log])
  let contour = try measuredContour(
    start: log.header.start, estimates: contourEstimates(report.estimates), panelWidth: log.header.key.panelWidth,
    panelHeight: log.header.key.panelHeight)
  return WidenedReduction(report: report, widened: contour.curved)
}

func vertexTally(_ p: Profile) -> [String: (inside: Int, total: Int)] {
  var tally: [String: (inside: Int, total: Int)] = [:]
  let truth = ObserverRig.truth
  for v in p.contour where (v.sigma ?? 0) > 0 && v.y >= 1.5 {
    let i = truth.indices.min { truth[$0].distance(to: v.point) < truth[$1].distance(to: v.point) }!
    guard let kind = truthShape.vertexSegments[i]?.kind else { continue }
    tally[kind.rawValue, default: (0, 0)].total += 1
    if abs(signedDistance(v.point, truth)) <= 1.96 * (v.sigma ?? 0) {
      tally[kind.rawValue, default: (0, 0)].inside += 1
    }
  }
  return tally
}

/// Interval coverage over 50 simulated sessions: for each task and segment, the share of in-range points whose true
/// orthographic offset lies inside the reported 95% interval, and for each segment kind the share of the contour's
/// measured vertices within 1.96 sigma of the truth. Intervals carry the fit's scaled bootstrap interval, the
/// observer's calibration, the stripe layout's stretch, the straight-edge model's error on curves, and the parallax
/// alignment leaves.
@Suite struct IntervalCoverageTests {
  @Test func ninetyFivePercentIntervalsCoverAtLeastNinetyThree() async throws {
    let seeds = Array(1001...1050) as [UInt64]
    let runs = try await withThrowingTaskGroup(of: WidenedReduction.self) { g in
      for s in seeds { g.addTask { try widenedReduction(of: try ObserverRig.log(seed: s)) } }
      var out: [WidenedReduction] = []
      for try await r in g { out.append(r) }
      return out
    }
    let reports = runs.map(\.report)
    #expect(reports.count == 50)
    var tally: [String: (inside: Int, total: Int)] = [:]
    var vertices: [String: (inside: Int, total: Int)] = [:]
    for r in reports {
      for e in r.estimates where !e.point.task.isCalibration && e.inRange {
        let truth = ObserverRig.orthographicOffset(e.point)
        let key = "\(e.point.task.rawValue) \(e.point.segment.rawValue)"
        tally[key, default: (0, 0)].total += 1
        if truth >= e.lower && truth <= e.upper { tally[key, default: (0, 0)].inside += 1 }
      }
      for (kind, c) in vertexTally(try #require(r.profile)) {
        vertices[kind, default: (0, 0)].total += c.total
        vertices[kind, default: (0, 0)].inside += c.inside
      }
    }
    #expect(tally.count == 10, "\(tally.keys.sorted())")
    var lines: [String] = []
    for key in tally.keys.sorted() {
      let (inside, total) = tally[key]!
      let share = Double(inside) / Double(total)
      lines.append(String(format: "%@ %.3f of %d", key, share, total))
      // docs/measuring.md states 93%, compared in integers; 94% is measured on macOS
      #expect(inside * 100 >= 93 * total, "\(key): \(inside) of \(total)")
    }
    print("interval coverage: " + lines.joined(separator: "; "))
    #expect(vertices.keys.sorted() == ["bottom", "corner", "shoulder", "side"], "\(vertices.keys.sorted())")
    var vertexLines: [String] = []
    for kind in vertices.keys.sorted() {
      let (inside, total) = vertices[kind]!
      vertexLines.append(String(format: "%@ %.3f of %d", kind, Double(inside) / Double(total), total))
      // docs/measuring.md states at least 95% of vertices within their bound, per segment kind
      #expect(inside * 100 >= 95 * total, "vertices on \(kind): \(inside) of \(total)")
    }
    print("vertex coverage, probe start: " + vertexLines.joined(separator: "; "))
    // the error figures are the 95th percentile of the vertices' bounds, so a class's vertices lie within its
    // figure at least 95% of the time (nearest rank)
    var within = 0
    var count = 0
    for run in runs {
      let p = try #require(run.report.profile)
      let curved = run.widened
      #expect(curved.count == p.contour.count)
      for (i, v) in p.contour.enumerated() where (v.sigma ?? 0) > 0 && v.y >= 1.5 {
        let figure = (curved[i] ? p.error.contourMax95Corner : p.error.contourMax95Straight) ?? 0
        count += 1
        if abs(signedDistance(v.point, ObserverRig.truth)) <= figure { within += 1 }
      }
    }
    #expect(within * 100 >= 95 * count, "within the error figures: \(within) of \(count)")
  }

  /// A rough hand-fit start, whose right corner is up to 2.2 px off the truth, gives vertex bounds that hold per
  /// segment kind: the smoothing cannot follow such a corner past the stimulus range, so the bound is inflated.
  @Test func handFitStartVerticesCover() async throws {
    let seeds = Array(1...8) as [UInt64]
    let profiles = try await withThrowingTaskGroup(of: Profile.self) { g in
      for s in seeds {
        g.addTask {
          let r = try reduceObserverLogs([try ObserverRig.log(seed: s, start: ObserverRig.roughStart)])
          return try #require(r.profile)
        }
      }
      var out: [Profile] = []
      for try await p in g { out.append(p) }
      return out
    }
    var vertices: [String: (inside: Int, total: Int)] = [:]
    for p in profiles {
      for (kind, c) in vertexTally(p) {
        vertices[kind, default: (0, 0)].total += c.total
        vertices[kind, default: (0, 0)].inside += c.inside
      }
    }
    #expect(vertices.keys.sorted() == ["bottom", "corner", "shoulder", "side"], "\(vertices.keys.sorted())")
    var lines: [String] = []
    for kind in vertices.keys.sorted() {
      let (inside, total) = vertices[kind]!
      lines.append(String(format: "%@ %.3f of %d", kind, Double(inside) / Double(total), total))
      #expect(inside * 100 >= 95 * total, "vertices on \(kind): \(inside) of \(total)")
    }
    print("vertex coverage, rough start: " + lines.joined(separator: "; "))
  }

  /// The error figures of an observer profile are computed over its measured vertices, split by the same corner
  /// rule the camera's are.
  @Test func observerFiguresComeFromVertices() throws {
    let run = try widenedReduction(of: try ObserverRig.log(seed: 1001))
    let p = try #require(run.report.profile)
    let curved = run.widened
    #expect(curved.count == p.contour.count)
    let measured = p.contour.indices.filter { (p.contour[$0].sigma ?? 0) > 0 }
    // a profile stores each figure to 0.001 px
    let straight = try #require(percentile95(measured.filter { !curved[$0] }.map { 1.96 * (p.contour[$0].sigma ?? 0) }))
    let corner = try #require(percentile95(measured.filter { curved[$0] }.map { 1.96 * (p.contour[$0].sigma ?? 0) }))
    #expect(abs((p.error.contourMax95Straight ?? .nan) - straight) < 0.001)
    #expect(abs((p.error.contourMax95Corner ?? .nan) - corner) < 0.001)
  }

  /// A profile names the tool version of its log and, where it differs, the library version that reduced it.
  @Test func observerProfileNamesTheReducerVersion() throws {
    let current = try ObserverRig.log(seed: 1001)
    #expect(current.header.tool == Notched.version)
    let same = try #require(try reduceObserverLogs([current]).profile)
    #expect(Set(same.measurements.map(\.version)) == [Notched.version])
    #expect(same.measurements.count == 2)
    let old = try ObserverRig.log(seed: 1001, tool: "0.0.0")
    let reduced = try #require(try reduceObserverLogs([old]).profile)
    #expect(Set(reduced.measurements.map(\.version)) == ["0.0.0", Notched.version])
    #expect(reduced.measurements.count == 4)
    #expect(
      reduced.measurements.filter { $0.version == Notched.version }.map(\.method).sorted { $0.rawValue < $1.rawValue }
        == [.observerMatching, .observerVernier])
  }
}

/// The cap that holds an observer profile at seed until a photo verifies the panel's subpixel layout. The logs are
/// synthetic sessions with the header's `simulated` flag cleared, standing for a real session; no panel is measured.
@Suite(.serialized) struct SubpixelLayoutCapTests {
  static let photo = SHA256.hash(Array("synthetic photo".utf8)).prefixed
  static let log = try! ObserverRig.log(seed: 41, simulated: false)

  static func panel(_ name: String, verification: SubpixelVerification) -> PanelConstruction {
    PanelConstruction(technology: .lcd, subpixelLayout: PanelSubpixelLayout(name: name, verification: verification))
  }
  static let verified = panel("rgb-stripe", verification: .photo(digest: photo))

  @Test func unverifiedLayoutCapsAtSeed() throws {
    let variants: [PanelConstruction?] = [
      nil, PanelConstruction(technology: .lcd), Self.panel("rgb-stripe", verification: .none),
    ]
    for panel in variants {
      let r = try reduceObserverLogs([Self.log], panel: panel)
      let p = try #require(r.profile)
      #expect(p.status == .seed && r.eligibleStatus == .measured)
      #expect(r.statusCaps.map(\.reason) == [.subpixelLayoutUnverified], "\(String(describing: panel))")
      #expect(r.statusCaps.map(\.reason.rawValue) == ["subpixel-layout-unverified"])
      #expect(r.statusCaps.allSatisfy { $0.status == .seed && !$0.detail.isEmpty })
      #expect(try validateProfile(bytes: try p.fileBytes()).problems == [])
    }
  }

  @Test func photoVerifiedLayoutGivesMeasured() throws {
    let r = try reduceObserverLogs([Self.log], panel: Self.verified)
    let p = try #require(r.profile)
    #expect(p.status == .measured && r.statusCaps.isEmpty)
    #expect(p.panel == Self.verified && p.schema == "0.4")
    #expect(try validateProfile(bytes: try p.fileBytes()).problems == [])
    #expect(p.evidenceDigest != Self.log.digest)
    let expectedDigest = try evidenceDigest(
      items: [Array(Self.log.digest.utf8)],
      parameters: .object([
        "technology": .string("lcd"),
        "subpixelLayout": .object([
          "name": .string("rgb-stripe"), "verification": .string("photo"), "photoDigest": .string(Self.photo),
        ]),
      ]))
    #expect(p.evidenceDigest == expectedDigest)
    let unverified = try #require(try reduceObserverLogs([Self.log]).profile)
    #expect(unverified.id != p.id && unverified.evidenceDigest == Self.log.digest)
  }

  /// The panel block is part of the evidence digest: the same logs and photo under another layout name, or without
  /// the verification, are another profile.
  @Test func panelDescriptionIsPartOfTheEvidenceIdentity() throws {
    let photo = SubpixelVerification.photo(digest: Self.photo)
    let variants: [PanelConstruction?] = [
      nil, PanelConstruction(technology: .lcd), Self.panel("rgb-stripe", verification: .none),
      Self.panel("rgb-stripe", verification: photo), Self.panel("bgr-stripe", verification: photo),
      Self.panel("bgr-stripe", verification: .none),
    ]
    let profiles = try variants.map { try #require(try reduceObserverLogs([Self.log], panel: $0).profile) }
    #expect(Set(profiles.compactMap(\.evidenceDigest)).count == variants.count)
    #expect(Set(profiles.map(\.id)).count == variants.count)
    #expect(profiles[0].evidenceDigest == Self.log.digest, "no panel keeps the log's digest")
    let a = try ObserverRig.log(seed: 21, date: "2026-11-03", simulated: false)
    let b = try ObserverRig.log(seed: 22, date: "2026-11-05", simulated: false)
    #expect(
      try reduceObserverLogs([a, b]).profile?.evidenceDigest
        == (try evidenceDigest(items: [a, b].map { Array($0.digest.utf8) }, parameters: .null)),
      "no panel keeps the digest of a corroborated reduction")
  }

  @Test func mismatchedLayoutCapsAtSeed() throws {
    for name in ["bgr-stripe", "pentile", "uniform"] {
      let r = try reduceObserverLogs([Self.log], panel: Self.panel(name, verification: .photo(digest: Self.photo)))
      #expect(r.profile?.status == .seed && r.statusCaps.map(\.reason) == [.subpixelLayoutMismatch], "\(name)")
    }
    // a log with no named layout (evenly lit pixel) is always capped, whatever name a verified panel gives, `uniform`
    // included
    let uniform = try ObserverRig.log(seed: 1, simulated: false, subpixels: .uniform)
    for name in ["rgb-stripe", "bgr-stripe", "uniform"] {
      let r = try reduceObserverLogs([uniform], panel: Self.panel(name, verification: .photo(digest: Self.photo)))
      #expect(r.statusCaps.map(\.reason) == [.subpixelLayoutMismatch], "\(name)")
      #expect(try #require(r.profile, "\(name)").status == .seed, "\(name)")
    }
  }

  @Test func matchingBGRLayoutLiftsTheCap() throws {
    let bgr = SubpixelLayout(
      order: .bgr, weights: SubpixelLayout.assumed.weights, apertureWidth: 0.8, apertureHeight: 0.9, verified: false)
    let bgrLog = try ObserverRig.log(seed: 41, simulated: false, subpixels: bgr)
    let match = try reduceObserverLogs(
      [bgrLog], panel: Self.panel("bgr-stripe", verification: .photo(digest: Self.photo)))
    #expect(match.statusCaps.isEmpty)
    #expect(try #require(match.profile).status == .measured)
  }

  @Test func verifiedLayoutAllowsCorroboration() throws {
    let a = try ObserverRig.log(seed: 21, date: "2026-11-03", simulated: false)
    let b = try ObserverRig.log(seed: 22, date: "2026-11-05", simulated: false)
    let r = try reduceObserverLogs([a, b], panel: Self.verified)
    #expect(r.eligibleStatus == .corroborated && r.profile?.status == .corroborated && r.statusCaps.isEmpty)
    #expect(try validateProfile(bytes: try #require(r.profile).fileBytes()).problems == [])
    let without = try reduceObserverLogs([a, b])
    #expect(without.profile?.status == .seed && without.eligibleStatus == .corroborated)
  }

  @Test func simulatedCapIsIndependent() throws {
    let simulated = try ObserverRig.log(seed: 41)
    let with = try reduceObserverLogs([simulated], panel: Self.verified)
    #expect(with.profile?.status == .seed && with.statusCaps.map(\.reason) == [.simulatedObserver])
    let without = try reduceObserverLogs([simulated])
    #expect(without.statusCaps.map(\.reason) == [.simulatedObserver, .subpixelLayoutUnverified])
  }

  /// A wrong stripe order moves a side edge's estimate by a systematic amount (docs/measuring.md, Subpixel layout).
  @Test func wrongStripeOrderBiasMatchesTheAnalysis() throws {
    let bgr = SubpixelLayout(
      order: .bgr, weights: SubpixelLayout.assumed.weights, apertureWidth: 0.8, apertureHeight: 0.9, verified: false)
    let centre = Point<PanelPixels>(x: 100.5, y: 100.5)
    func worst(_ normal: Vector<PanelPixels>, shown: SubpixelLayout, assumed: SubpixelLayout) -> Double {
      (0...200).map { k in
        let delta = Double(k) / 200 - 0.5
        let f = visibleFraction(at: centre, normal: normal, delta: delta, layout: shown)
        return abs(offsetForFraction(f, at: centre, normal: normal, layout: assumed) - delta)
      }.max()!
    }
    let side = Vector<PanelPixels>(dx: 1, dy: 0)
    let wrong = worst(side, shown: bgr, assumed: .assumed)
    #expect(wrong > 0.23 && wrong < 0.26, "worst side-edge error \(wrong) px")
    // the same layout leaves only the black matrix's flat range: half the 0.2 gap between stripes' apertures
    #expect(worst(side, shown: .assumed, assumed: .assumed) < 0.04)
    // the bottom edge crosses every stripe alike: the order changes nothing there
    let bottom = Vector<PanelPixels>(dx: 0, dy: 1)
    let alike = worst(bottom, shown: bgr, assumed: .assumed) - worst(bottom, shown: .assumed, assumed: .assumed)
    #expect(abs(alike) < 1e-6)
  }

  @Test func panelDescriptionFileIsChecked() throws {
    func decode(_ text: String) throws -> PanelConstruction {
      try PanelConstruction.decodeFile(Array(text.utf8))
    }
    let good =
      #"{"technology":"lcd","subpixelLayout":{"name":"rgb-stripe","verification":"photo","photoDigest":"\#(Self.photo)"}}"#
    #expect(try decode(good) == Self.verified)
    #expect(try decode(#"{"technology":"oled"}"#) == PanelConstruction(technology: .oled))
    // each input with the text a violation must carry
    let bad: [(text: String, names: String)] = [
      (#"{"technology":"lcd","subpixelLayout":{"name":"rgb-stripe","verification":"photo"}}"#, "/subpixelLayout"),
      (#"{"technology":"lcd","extra":1}"#, "unknown key extra"),
      (#"{"technology":"lcd","subpixelLayout":{"name":"x","verification":"none","note":"y"}}"#, "subpixelLayout.note"),
      (
        #"{"technology":"lcd","subpixelLayout":{"name":"x","verification":"photo","photoDigest":"sha256:abc"}}"#,
        "subpixelLayout.photoDigest"
      ),
      (#"{"technology":"lcd","subpixelLayout":{"name":"RGB stripe","verification":"none"}}"#, "subpixelLayout.name"),
      (#"{"technology":"lcd","subpixelLayout":{"name":"","verification":"none"}}"#, "subpixelLayout.name"),
      (#"{"technology":"crt"}"#, "/technology"), ("not json", "not JSON"),
    ]
    for (text, names) in bad {
      do {
        _ = try decode(text)
        Issue.record("accepted: \(text)")
      } catch let e as NotchedError {
        #expect(e.code == .file, "\(text)")
        #expect(e.message.hasPrefix("panel description: "), "\(text)")
        #expect(e.message.contains(names), "\(text): \(e.message)")
      }
    }
  }
}
