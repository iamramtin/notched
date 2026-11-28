// Reduction of a hole's observer logs: the periodic spline, the closed contour, the profile, and recovery of a known
// hole from simulated sessions.
import Foundation
@_spi(Testing) import NotchedCore
import NotchedDesign
import Testing

/// A symmetric cyclic pentadiagonal matrix as a dense one: `off1[i]` at (i, i+1 mod n), `off2[i]` at (i, i+2 mod n).
private func dense(diag: [Double], off1: [Double], off2: [Double]) -> [[Double]] {
  let n = diag.count
  var a = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
  for i in 0..<n {
    a[i][i] += diag[i]
    a[i][(i + 1) % n] += off1[i]
    a[(i + 1) % n][i] += off1[i]
    a[i][(i + 2) % n] += off2[i]
    a[(i + 2) % n][i] += off2[i]
  }
  return a
}

/// Gaussian elimination with partial pivoting, written out here so the test does not lean on the code it checks.
private func denseSolve(_ matrix: [[Double]], _ rhs: [Double]) -> [Double] {
  let n = rhs.count
  var m = matrix
  var b = rhs
  for i in 0..<n {
    let p = (i..<n).max { abs(m[$0][i]) < abs(m[$1][i]) }!
    m.swapAt(i, p)
    b.swapAt(i, p)
    for r in (i + 1)..<n where i + 1 < n {
      let f = m[r][i] / m[i][i]
      for c in i..<n { m[r][c] -= f * m[i][c] }
      b[r] -= f * b[i]
    }
  }
  var x = [Double](repeating: 0, count: n)
  for i in stride(from: n - 1, through: 0, by: -1) {
    x[i] = (b[i] - ((i + 1)..<n).reduce(0) { $0 + m[i][$1] * x[$1] }) / m[i][i]
  }
  return x
}

@Suite struct PeriodicSplineTests {
  /// The second-difference penalty round a ring, plus random positive weights: positive definite, with every corner
  /// entry non-zero.
  @Test func periodicSplineHasNoSeam() throws {
    var rng = SplitMix64(seed: 5)
    func unit() -> Double { Double(rng.next() % 10_000) / 10_000 }
    for k in [8, 13, 40] {
      let lambda = 30.0
      let diag = (0..<k).map { _ in 0.1 + unit() + 6 * lambda }
      let off1 = [Double](repeating: -4 * lambda, count: k)
      let off2 = [Double](repeating: lambda, count: k)
      let rhs = (0..<k).map { _ in unit() * 2 - 1 }
      let x = solveCyclicBanded(diag: diag, off1: off1, off2: off2, rhs: rhs)
      let want = denseSolve(dense(diag: diag, off1: off1, off2: off2), rhs)
      let worst = zip(x, want).map { abs($0 - $1) }.max()!
      #expect(worst < 1e-9, "k \(k): \(worst)")
    }
    // a periodic fit of a sine offset is continuous across the seam, in value and in slope
    let period = 120.0
    let s = stride(from: 0.0, to: period, by: 4.0).map { $0 }
    let y = s.map { 0.5 * sin(2 * Double.pi * $0 / period) + 0.2 }
    let fit = smoothingSpline(s, y, weights: s.map { _ in 1e4 }, knotSpacing: 1, period: period)
    let e = 1e-4
    #expect(abs(fit(e) - fit(period - e)) < 1e-3, "value across the seam")
    let slope0 = (fit(e) - fit(-e)) / (2 * e)
    let slopeMid = (fit(60 + e) - fit(60 - e)) / (2 * e)
    #expect(abs(slope0 - 0.5 * 2 * Double.pi / period) < 5e-3, "slope at the seam \(slope0)")
    #expect(abs(slopeMid + 0.5 * 2 * Double.pi / period) < 5e-3)
    for v in stride(from: -period, to: 2 * period, by: 7.0) { #expect(abs(fit(v) - fit(v + period)) < 1e-9) }
    #expect(abs(fit(30) - 0.7) < 0.02, "the peak of the sine: \(fit(30))")
  }
}

@Suite struct PeriodicWidthTests {
  /// Round a closed contour the last point and the first are neighbours: a vertex before the first or after the last
  /// takes the larger of those two bounds.
  @Test func vertexBoundsWrapAcrossTheSeam() {
    let width = periodicVertexHalfWidths(arcs: [10, 50, 90], boundSigmas: [1, 2, 3])
    #expect(width(5) == 1.96 * 3)
    #expect(width(10) == 1.96 * 3)
    #expect(width(30) == 1.96 * 2)
    #expect(width(70) == 1.96 * 3)
    #expect(width(95) == 1.96 * 3)
  }
}

@Suite(.serialized) struct HoleReductionTests {
  private func estimates(truth: HoleModel, start: HoleModel, sigma: Double) throws -> [PointEstimate] {
    let truthOutline = HoleRig.outline(truth)
    let fit = PsychometricFit(function: Psychometric(mu: 0, sigma: 0.1, lapse: 0.02), lower: 0, upper: 0, trials: 35)
    return try HoleRig.plan(start).filter { !$0.task.isCalibration && $0.task == .matching }.map { p in
      let d = try #require(crossingOffset(truthOutline, from: p.point, along: p.normal))
      return PointEstimate(
        point: p, fit: fit, cantTell: 0, offset: d, lower: d - 1.96 * sigma, upper: d + 1.96 * sigma, inRange: true)
    }
  }

  /// With the truth's own offsets at the plan's matching points, no observer in between. The spline stops within each
  /// point's standard error (the sum of squared weighted residuals equals the number of points), so the fit is as
  /// close as the sigma allows: bounds are for the exact offsets at 0.005 px and, as measured, at the 0.05 px of a
  /// good observer. The stadium's larger figures sit at the junctions of straights and arcs, where a start of another
  /// half length and radius leaves a kink in the offsets that a smoothing spline rounds off.
  @Test(arguments: [("circle", 0.005, 0.02), ("stadium", 0.005, 0.06), ("circle", 0.05, 0.1), ("stadium", 0.05, 0.25)])
  func exactEstimatesRebuildTheHole(name: String, sigma: Double, bound: Double) throws {
    let (truth, start) =
      name == "circle" ? (HoleRig.circleTruth, HoleRig.circleStart) : (HoleRig.stadiumTruth, HoleRig.stadiumStart)
    let e = try estimates(truth: truth, start: start, sigma: sigma)
    let (vertices, _) = try measuredContour(
      start: HoleRig.outline(start), estimates: e, panelWidth: 3024, panelHeight: 1964)
    let worst = vertices.map { abs(truth.distance(to: $0.point)) }.max()!
    print("HOLE exact", name, "sigma", sigma, "worst", worst)
    #expect(worst <= bound, "\(name) at sigma \(sigma): \(worst) px from the truth")
    #expect(vertices.allSatisfy { ($0.sigma ?? 0) > 0 }, "a hole has no fixed border vertices")
    let polygon = vertices.map(\.point)
    #expect(signedArea(polygon) > 0)
    #expect(polygon.allSatisfy { $0.y > 1 }, "no run along the top border")
    // the seam: neighbours across the first vertex are as close as any others
    let seam = polygon[0].distance(to: polygon.last!)
    #expect(seam < 0.25, "a gap of \(seam) px at the seam")
  }

  /// A bump of offsets centred on the seam, where the arc starts, with no sample point on it: the periodic spline
  /// carries it across, as it carries any other part of the contour.
  @Test func aFeatureAtTheSeamIsKept() throws {
    let start = HoleRig.circleStart
    guard case .circle(let c, let r) = start else { return }
    let fit = PsychometricFit(function: Psychometric(mu: 0, sigma: 0.1, lapse: 0.02), lower: 0, upper: 0, trials: 35)
    let e = try HoleRig.plan(start).filter { $0.task == .matching }.map { p -> PointEstimate in
      let angle = atan2(p.point.x - c.x, -(p.point.y - c.y))
      let d = r * angle
      let offset = 1.0 * exp(-d * d / (2 * 3 * 3))
      return PointEstimate(
        point: p, fit: fit, cantTell: 0, offset: offset, lower: offset - 0.01, upper: offset + 0.01, inRange: true)
    }
    let (vertices, _) = try measuredContour(
      start: HoleRig.outline(start), estimates: e, panelWidth: 3024, panelHeight: 1964)
    let top = vertices.min { $0.y < $1.y }!
    let expected = (c.y - r) - 1.0
    #expect(abs(top.y - expected) < 0.1, "the bump's peak at the seam is \(top.y), expected \(expected)")
  }

  /// Measured against the truth, per class, over three seeded sessions of each shape.
  @Test func simulatedHoleSessionsRecoverTheTruth() throws {
    for (name, truth) in [("circle", HoleRig.circleTruth), ("stadium", HoleRig.stadiumTruth)] {
      var inside = [false: 0, true: 0]
      var total = [false: 0, true: 0]
      var errors = [false: [Double](), true: [Double]()]
      for log in HoleRig.sessions[name]! {
        let report = try reduceObserverLogs([log])
        let profile = try #require(report.profile, "\(name): a blocking check failed")
        #expect(profile.schema == "0.4" && profile.cutout == .hole(.interior))
        #expect(try validateProfile(bytes: try profile.fileBytes()).problems == [])
        #expect(profile.status == .seed, "simulated evidence is held at seed")
        #expect(report.eligibleStatus == .measured)
        #expect(!report.checks.contains { $0.name == "monotonic" || $0.name == "reported-rectangle" })
        #expect(!report.checks.contains { $0.blocking && !$0.passed })
        let curved = curvedVertices(profile.polygon)
        for (i, v) in profile.contour.enumerated() {
          let d = abs(truth.distance(to: v.point))
          errors[curved[i], default: []].append(d)
          total[curved[i], default: 0] += 1
          if d <= 1.96 * (v.sigma ?? 0) { inside[curved[i], default: 0] += 1 }
        }
        // the contour is a hole the model fit finds again
        let shape = try NotchContour(profile: profile)
        #expect(shape.isClosed)
        if case .circle(let c, let r) = truth {
          guard case .circle(let fc, let fr) = try shape.fitHole(.circle).model else {
            Issue.record("not a circle")
            continue
          }
          // measured: the centre 0.25 to 0.32 px and the radius 0.12 to 0.17 px off. The start is 1 to 2 px off, so a
          // third of the circle's points lie beyond the matching bar's range and are left out, and the fit leans to
          // the start.
          print("HOLE fit circle centre", fc.distance(to: c), "radius", abs(fr - r))
          #expect(fc.distance(to: c) < 0.35 && abs(fr - r) < 0.25, "circle fit \(fc) \(fr)")
        } else if case .stadium(let c, let l, let r, _) = truth {
          guard case .stadium(let fc, let fl, let fr, _) = try shape.fitHole(.stadium).model else {
            Issue.record("not a stadium")
            continue
          }
          print("HOLE fit stadium centre", fc.distance(to: c), "half length", abs(fl - l), "radius", abs(fr - r))
          #expect(
            fc.distance(to: c) < 0.15 && abs(fl - l) < 0.15 && abs(fr - r) < 0.15, "stadium fit \(fc) \(fl) \(fr)")
        }
      }
      for curved in [false, true] where total[curved, default: 0] > 0 {
        let share = Double(inside[curved] ?? 0) / Double(total[curved]!)
        let p95 = percentile95(errors[curved]!) ?? .nan
        print(
          "HOLE", name, curved ? "curved" : "straight", "vertices", total[curved]!, "within 1.96 sigma", share, "p95",
          p95)
        #expect(share >= 0.90, "\(name) \(curved ? "curved" : "straight"): \(share) within 1.96 sigma")
        #expect(p95 <= (curved ? 0.55 : 0.50), "\(name) \(curved ? "curved" : "straight"): p95 \(p95) px")
      }
    }
  }

  /// A vertical stadium tilted 0.9 degrees (inside the 1 degree a vernier edge allows): the left edge runs up and the
  /// right edge down round the contour, and a pair is the two sides at one height, so the horizontal distance between
  /// the true edges is the same for every pair. Paired in contour order, a pair would join the bottom of one side to
  /// the top of the other and be off by up to dy * tan(0.9 degrees), about 1 px.
  @Test func sidePointsPairByHeight() throws {
    let truth = HoleModel.stadium(
      centre: Point(x: 1512, y: 120), halfLength: 50, radius: 18, angle: Double.pi / 2 + 0.9 * Double.pi / 180)
    let truthOutline = HoleRig.outline(truth)
    let fit = PsychometricFit(function: Psychometric(mu: 0, sigma: 0.1, lapse: 0.02), lower: 0, upper: 0, trials: 35)
    let estimates = try HoleRig.plan(truth).filter { $0.task == .vernier }.map { p in
      let d = try #require(crossingOffset(truthOutline, from: p.point, along: p.normal))
      return PointEstimate(point: p, fit: fit, cantTell: 0, offset: d, lower: d, upper: d, inRange: true)
    }
    let left = estimates.filter { $0.point.segment == .holeLeft }
    let right = estimates.filter { $0.point.segment == .holeRight }
    #expect(left.count >= 2 && left.count == right.count)
    let pairs = pairSidePoints(estimates)
    #expect(pairs.count == left.count)
    let ys = left.map(\.point.point.y)
    #expect((ys.max()! - ys.min()!) > 40, "the side points span the edge")
    let widths = pairs.map { ($0.right.point.point.x + $0.right.offset) - ($0.left.point.point.x - $0.left.offset) }
    for (pair, w) in zip(pairs, widths) {
      #expect(abs(pair.left.point.point.y - pair.right.point.point.y) < 5, "a pair at one height")
      #expect(abs(w - widths[0]) < 0.05, "pair width \(w) against \(widths[0])")
    }
  }

  @Test func holeReductionIsDeterministic() throws {
    let log = HoleRig.sessions["stadium"]![0]
    let a = try #require(try reduceObserverLogs([log]).profile)
    let b = try #require(try reduceObserverLogs([log]).profile)
    #expect(try a.fileBytes() == b.fileBytes())
  }

  @Test func holeLogRoundTrips() throws {
    let log = HoleRig.sessions["circle"]![0]
    let bytes = try ObserverRun(header: log.header).headerLine()
    let header = try TrialLog.parse(bytes).header
    #expect(try ObserverRun(header: header).headerLine() == bytes)
    #expect(header.plan.contains { $0.segment == .holeArcTop })
    let text = String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "hole-arc-top", with: "hole-arc-up")
    #expect(throws: NotchedError.self) { try TrialLog.parse(Array(text.utf8)) }
  }

  @Test func circleCannotCorroborate() throws {
    let logs = Array(HoleRig.sessions["circle"]!.prefix(2))
    #expect(Set(logs.map(\.header.date)).count == 2)
    let r = try reduceObserverLogs(logs)
    #expect(r.eligibleStatus == .measured, "a circle has no edge with both tasks")
    let agreement = r.checks.filter { $0.name.hasPrefix("task-agreement") }
    #expect(agreement.count == 2 && agreement.allSatisfy { !$0.passed })
    #expect(agreement.allSatisfy { $0.detail.contains("no straight edge along a panel axis carries both tasks") })
  }

  /// A stadium's straight edges along an axis carry a vernier point and its matching twin, so `task-agreement` is
  /// tested, and passes, on two simulated sessions on two dates (the profile still reaches `measured`).
  @Test func stadiumTestsTaskAgreement() throws {
    let logs = Array(HoleRig.sessions["stadium"]!.prefix(2))
    #expect(Set(logs.map(\.header.date)).count == 2)
    let r = try reduceObserverLogs(logs)
    let agreement = r.checks.filter { $0.name.hasPrefix("task-agreement") }
    #expect(!agreement.isEmpty && agreement.allSatisfy(\.passed), "\(agreement)")
    #expect(r.eligibleStatus == .measured)
    // Which gate holds it at `measured` (`canCorroborate`, with both sessions' task-agreement passed and two
    // dates): session 1's fatigue check fails (a block's lapse rate above the 0.1 limit); the vernier spread
    // passes in both. A seeded characterisation: the margin is small (0.106 against 0.1), so a change to the
    // lapse estimate can flip it.
    #expect(!r.summary.canCorroborate)
    func check(_ name: String, _ session: Int) -> ObserverCheck? {
      r.checks.first { $0.name == "\(name) (session \(session))" }
    }
    let fatigue1 = try #require(check("fatigue", 1))
    let fatigue2 = try #require(check("fatigue", 2))
    let vernier1 = try #require(check("vernier-precision", 1))
    let vernier2 = try #require(check("vernier-precision", 2))
    #expect(!fatigue1.passed, "\(fatigue1.detail)")
    #expect(fatigue2.passed)
    #expect(vernier1.passed && vernier2.passed)
    print("HOLE gates", fatigue1.detail, "|", vernier1.detail, "|", vernier2.detail)
  }
}
