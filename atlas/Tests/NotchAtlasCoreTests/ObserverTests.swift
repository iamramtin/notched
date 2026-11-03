// The observer engine against a simulated observer: fits, staircase, plan, stimuli, log, reduction, and the checks.
import Foundation
import NotchAtlasCore
import Testing

/// Errors of one reduced session against the truth, by quantity, px.
struct SessionErrors {
  var width: Double
  var centre: Double
  var sides: [Double]
  var bottom: [Double]
  var corners: [Double]
}

/// Measures a report against the rig's orthographic truth: vernier points on the sides and bottom, and the final
/// contour's vertices on the corners and shoulders (everything below the top 1.5 px and away from the straight runs).
func errors(_ r: ObserverReport) throws -> SessionErrors {
  let p = try #require(r.profile)
  var sides: [Double] = []
  var bottom: [Double] = []
  for e in r.estimates where e.point.task == .vernier && e.inRange {
    let err = e.offset - ObserverRig.orthographicOffset(e.point)
    if e.point.segment == .bottom { bottom.append(err) } else { sides.append(err) }
  }
  let xs = ObserverRig.truth.map(\.x)
  let left = xs.min()!
  let right = xs.max()!
  let corners = p.contour.filter { v in
    v.y >= 1.5 && (v.y > 64 - 26 || v.y < 8) && (v.x < left + 26 || v.x > right - 26)
  }.map { signedDistance($0.point, ObserverRig.truth) }
  let w = try #require(r.summary.width)
  let c = try #require(r.summary.centre)
  return SessionErrors(width: w.value - 368, centre: c.value - 1512, sides: sides, bottom: bottom, corners: corners)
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
    #expect(count(.vernier, .sideLeft) == 4 && count(.vernier, .sideRight) == 4 && count(.vernier, .bottom) == 5)
    #expect(count(.matching, .sideLeft) == 4 && count(.matching, .sideRight) == 4 && count(.matching, .bottom) == 5)
    #expect(count(.matching, .cornerLeft) == 9 && count(.matching, .cornerRight) == 9)
    #expect(count(.matching, .shoulderLeft) == 4 && count(.matching, .shoulderRight) == 4)
    #expect(plan.filter { $0.task.isCalibration }.count == 6)
    #expect(Set(plan.map(\.id)).count == plan.count)
    #expect(
      plan.allSatisfy {
        ($0.point.x * 16).rounded() == $0.point.x * 16 && ($0.point.y * 16).rounded() == $0.point.y * 16
      })
    #expect(plan.filter { $0.segment == .shoulderLeft || $0.segment == .shoulderRight }.allSatisfy { $0.point.y < 8 })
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
    #expect(log.trials.count == 52 * 35 + 6 * 70 && log.trials == run.records)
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

  /// A clean observer over several sessions: the 95th percentile of each quantity's error within the expected bound.
  @Test func cleanObserverWithinExpectedBounds() throws {
    var all = SessionErrors(width: 0, centre: 0, sides: [], bottom: [], corners: [])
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
      all.corners += e.corners
    }
    print(
      "observer bounds: width \(p95(widths)), centre \(p95(centres)), sides \(p95(all.sides)), bottom \(p95(all.bottom)), corners \(p95(all.corners))"
    )
    #expect(p95(widths) <= 0.25, "width \(p95(widths))")
    #expect(p95(all.sides) <= 0.4, "sides \(p95(all.sides))")
    #expect(p95(all.bottom) <= 0.4, "bottom \(p95(all.bottom))")
    #expect(p95(all.corners) <= 0.6, "corners \(p95(all.corners))")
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
    #expect(p95(e.sides) <= 0.4 && p95(e.bottom) <= 0.4, "sides \(p95(e.sides)), bottom \(p95(e.bottom))")
    #expect(p95(e.corners) <= 0.6, "corners \(p95(e.corners))")
    #expect(r.summary.vernier.allSatisfy { abs($0.bias.value - 0.3) < 0.15 })
  }

  /// The eye 30 mm right of every ring: both sides move the same way, so the width holds and the centre moves.
  @Test func widthIsInvariantToALateralHeadOffset() throws {
    func run(_ offset: Double) throws -> SessionErrors {
      try errors(
        try reduceObserverLogs([
          try ObserverRig.log(seed: 5) {
            $0.alignmentError = 0
            $0.headOffset = Vector(dx: offset, dy: 0)
          }
        ]))
    }
    let aligned = try run(0)
    let offset = try run(300)
    #expect(abs(offset.width - aligned.width) < 0.1, "width \(aligned.width) then \(offset.width)")
    // parallax d·tanθ = 5 px × 300 / 5000 = 0.3 px, away from the eye
    #expect(abs((offset.centre - aligned.centre) + 0.3) < 0.15, "centre \(aligned.centre) then \(offset.centre)")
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
