// Reduction of observer trial logs: a pure function of the logs and the tool version.
//
// 1. Each sample point's trials are fitted: a cumulative Gaussian with a lapse rate by maximum likelihood, and the
//    95% interval of its point of subjective equality by a seeded bootstrap.
// 2. The calibration points give the observer's bias: for vernier, one V0 point per vertex point, with its window
//    geometry and gap; for matching, a linear map from matched to known visible fraction (M0). Both are applied and
//    recorded.
// 3. Each point becomes an edge offset along its normal, through the subpixel layout the session header records:
//    vernier by the straight edge whose light the matched boundary gives, matching through the test bar's visible
//    share of light.
// 4. Vernier is primary on the sides and near the bottom's corners, matching on the bottom's middle, the corners,
//    and the shoulders. A smoothing spline
//    of the offsets along the start contour's arc length, weighted by their intervals, moves the start contour to the
//    measured one. There is no symmetry constraint; a symmetry test is reported.
// A start contour that meets no part of the panel's top edge is a hole's: its contour is rebuilt closed, by a periodic
//    smoothing spline, with no top run; the profile states cutout kind hole, and the notch's monotonic and
//    reported-rectangle checks are not made.
// 5. Checks: monotonic insets, a simple closed curve, agreement with the rectangle macOS reports within one point,
//    observer precision, matching bias and transfer, fatigue, and agreement of the two tasks on straight edges.
import Foundation

/// One point's result.
public struct PointEstimate: Sendable {
  public let point: SamplePoint
  public let fit: PsychometricFit
  public let cantTell: Int
  /// The edge's offset from the point along its normal, after calibration, px; for calibration points, the raw
  /// point of subjective equality.
  public let offset: Double
  public let lower: Double
  public let upper: Double
  /// Whether the point's match lies within the stimulus range: a matching bar the edge does not cross, or a vernier
  /// offset at the end of its range, gives no position.
  public let inRange: Bool
  /// Standard error of `offset`, calibration uncertainty included: the interval's mean half-width over 1.96. Weights
  /// the spline and the checks, which treat an asymmetric interval by its mean. For a point pooled from several
  /// sessions the interval is built from the sessions' larger halves, so `sigma` there is the larger-half figure:
  /// multi-session spline weights are lower, and the symmetry check more lenient, than with a mean half-width.
  public var sigma: Double { (upper - lower) / 3.92 }
  /// The larger half of the 95% interval over 1.96, taken as a standard error, so an asymmetric interval is never
  /// narrowed. Bounds the contour's vertices and the error figures. A pooled interval of several sessions is
  /// symmetric and built from the sessions' larger halves, so there it equals `sigma`.
  public var boundSigma: Double { max(upper - offset, offset - lower) / 1.96 }

  @_spi(Testing) public init(
    point: SamplePoint, fit: PsychometricFit, cantTell: Int, offset: Double, lower: Double, upper: Double,
    inRange: Bool
  ) {
    self.point = point
    self.fit = fit
    self.cantTell = cantTell
    self.offset = offset
    self.lower = lower
    self.upper = upper
    self.inRange = inRange
  }
}

public struct ObserverCheck: Equatable, Sendable {
  public let name: String
  public let passed: Bool
  /// A failed blocking check stops a profile being made.
  public let blocking: Bool
  public let detail: String
}

public struct ObserverReport: Sendable {
  public let estimates: [PointEstimate]
  public let summary: ObserverSummary
  public let checks: [ObserverCheck]
  /// Per block: the estimated lapse rate.
  public let lapseByBlock: [Double]
  /// Symmetry about the measured centre: χ², degrees of freedom, and p-value.
  public let symmetry: (chi2: Double, dof: Int, p: Double)
  /// Whether the notch is centred on the panel: z-score and two-sided p-value.
  public let centred: (z: Double, p: Double)
  public let trials: Int
  /// The status the evidence supports. The profile's own status is this, held down by `statusCaps`.
  public let eligibleStatus: ProfileStatus
  /// Why the profile's status is below `eligibleStatus`: one entry per reason. Empty when nothing caps it.
  public let statusCaps: [StatusCap]
  /// The profile; nil when a blocking check failed.
  public let profile: Profile?
}

/// Seeds for the bootstrap: the first 8 bytes of SHA-256 of the point's id.
func bootstrapSeed(_ id: String) -> UInt64 {
  SHA256.hash(Array(id.utf8)).bytes.prefix(8).reduce(0) { $0 << 8 | UInt64($1) }
}

/// Fits every sample point of one log.
func fitPoints(_ log: TrialLog, rejectBlocks: Set<Int>, options: FitOptions) -> [String: (PsychometricFit, Int)] {
  var byPoint: [String: [TrialRecord]] = [:]
  for t in log.trials where !rejectBlocks.contains(t.block) { byPoint[t.point, default: []].append(t) }
  var out: [String: (PsychometricFit, Int)] = [:]
  for p in log.header.plan {
    let trials = byPoint[p.id] ?? []
    let data = trials.filter { $0.answer != .cantTell }.map { Judgement(x: $0.x, positive: $0.answer == .positive) }
    let xs = data.map(\.x).sorted()
    let start = Psychometric(mu: xs.isEmpty ? 0 : xs[xs.count / 2], sigma: p.task.isVernier ? 0.3 : 0.1, lapse: 0.02)
    out[p.id] = (
      fitWithInterval(data, start: start, seed: bootstrapSeed(p.id), options: options), trials.count - data.count
    )
  }
  return out
}

/// The lapse rate of each block, estimated jointly with the points: each point has its own μ; matching has one
/// spread σ shared by all its points, and vernier one σ(g) = √(σ₀² + (w·g)²) at each point's gap g, σ₀ and w shared
/// (the observer's precision, not the point's); each block has one lapse rate. They are fitted in turn, a few rounds
/// of one-dimensional searches. With the spreads shared, a block's lapses cannot be absorbed into a wider σ for the
/// points measured in it. "Can't tell" answers add their share to their block's rate.
func lapseByBlock(_ log: TrialLog) -> [Double] {
  let blocks = max(1, log.header.blocks)
  var lapse = [Double](repeating: 0.02, count: blocks)
  var byPoint: [String: [TrialRecord]] = [:]
  for t in log.trials where t.answer != .cantTell { byPoint[t.point, default: []].append(t) }
  // the points in the plan's order, so every sum runs the same way in every process
  let points: [(id: String, trials: [TrialRecord])] = log.header.plan.compactMap { p in
    byPoint[p.id].map { (p.id, $0) }
  }
  let vernier = Dictionary(uniqueKeysWithValues: log.header.plan.map { ($0.id, $0.task.isVernier) })
  let gaps = Dictionary(uniqueKeysWithValues: log.header.plan.map { ($0.id, vernierGap($0)) })
  var sigma = (vernier: 0.2, slope: 0.01, matching: 0.08)
  var mu: [String: Double] = [:]
  for (id, trials) in points {
    let xs = trials.map(\.x).sorted()
    mu[id] = xs[xs.count / 2]
  }
  func nll(_ t: TrialRecord, mu m: Double, sigma s: Double, lapse l: Double) -> Double {
    let q = min(1 - 1e-12, max(1e-12, l / 2 + (1 - l) * normalCDF((t.x - m) / s)))
    return t.answer == .positive ? -Foundation.log(q) : -Foundation.log(1 - q)
  }
  func golden(_ lo: Double, _ hi: Double, _ f: (Double) -> Double) -> Double {
    var a = lo
    var c = hi
    let g = (5.0.squareRoot() - 1) / 2
    for _ in 0..<40 {
      let x1 = c - g * (c - a)
      let x2 = a + g * (c - a)
      if f(x1) < f(x2) { c = x2 } else { a = x1 }
    }
    return (a + c) / 2
  }
  func blockLapse(_ t: TrialRecord) -> Double { lapse[min(blocks - 1, max(0, t.block - 1))] }
  func sigmaFor(_ id: String) -> Double {
    guard vernier[id] == true else { return sigma.matching }
    let g = gaps[id] ?? 0
    return (sigma.vernier * sigma.vernier + pow(sigma.slope * g, 2)).squareRoot()
  }
  for _ in 0..<5 {
    for (id, trials) in points {
      let xs = trials.map(\.x)
      let s = sigmaFor(id)
      mu[id] = golden(xs.min()! - 1, xs.max()! + 1) { m in
        trials.reduce(0) { $0 + nll($1, mu: m, sigma: s, lapse: blockLapse($1)) }
      }
    }
    let vTrials = points.filter { vernier[$0.id] == true }
    let mTrials = points.filter { vernier[$0.id] != true }
    func total(_ trials: [(id: String, trials: [TrialRecord])]) -> Double {
      trials.reduce(0) { acc, point in
        let sd = sigmaFor(point.id)
        return point.trials.reduce(acc) { $0 + nll($1, mu: mu[point.id]!, sigma: sd, lapse: blockLapse($1)) }
      }
    }
    sigma.vernier = exp(
      golden(-4.5, 0.5) { ls in
        let keep = sigma.vernier
        sigma.vernier = exp(ls)
        defer { sigma.vernier = keep }
        return total(vTrials)
      })
    sigma.slope = exp(
      golden(-9, -1) { ls in
        let keep = sigma.slope
        sigma.slope = exp(ls)
        defer { sigma.slope = keep }
        return total(vTrials)
      })
    sigma.matching = exp(
      golden(-5.5, 0.5) { ls in
        let keep = sigma.matching
        sigma.matching = exp(ls)
        defer { sigma.matching = keep }
        return total(mTrials)
      })
    for b in 0..<blocks {
      let trials = log.trials.filter { $0.block == b + 1 && $0.answer != .cantTell }
      lapse[b] = golden(0, 0.6) { l in
        trials.reduce(0) { $0 + nll($1, mu: mu[$1.point] ?? 0, sigma: sigmaFor($1.point), lapse: l) }
      }
    }
  }
  return (0..<blocks).map { b in
    let all = log.trials.filter { $0.block == b + 1 }
    let cant = all.filter { $0.answer == .cantTell }.count
    return min(1, lapse[b] + Double(cant) / Double(max(1, all.count)))
  }
}

public struct ObserverReductionOptions: Sendable {
  public var fit = FitOptions()
  /// Blocks whose lapse rate exceeds this are left out.
  public var rejectLapse = 0.15
  /// The fatigue check fails when any block's lapse rate exceeds this.
  public var fatigueLapse = 0.1
  /// Observer precision: a V0 spread for abutting windows (σ₀, fitted across the V0 gaps) above this means the
  /// observer cannot corroborate.
  public var vernierPrecision = 0.3
  /// Matching bias above this, in visible fraction, blocks the profile.
  public var matchingBias = 0.1
  /// Without reflection alignment the line of sight is not square at each point, so every point's interval is
  /// widened by the parallax d·tan θ it could carry: with the edge assumed at most `assumedDepth` px above the pixels
  /// (0.5 mm at a 0.1 mm pitch) and the eye `assumedDistance` px away (50 cm), over the cut-out's centre.
  public var assumedDepth = 5.0
  public var assumedDistance = 5000.0
  /// With reflection alignment, how far the eye may sit from the ring, px (5 mm at a 0.1 mm pitch). The ring is at
  /// its block's centroid, so each point is seen off-square by its distance from the ring plus this.
  public var alignmentTolerance = 50.0
  /// The bootstrap interval of a 35-trial adaptive fit runs narrow: in simulation the fitted μ scatters 10% to 15% more
  /// than the bootstrap says. Vertex points' fit intervals are scaled by this.
  public var fitIntervalScale = 1.15
  public init() {}
}

/// The corrected estimates of one log.
struct SessionEstimates {
  var log: TrialLog
  var estimates: [PointEstimate]
  var summary: ObserverSummary
  var checks: [ObserverCheck]
  var lapses: [Double]
}

/// The vernier points of a notch's two sides or a hole's two vertical edges, paired left with right. A hole's edges run
/// in opposite directions round the contour, so each edge's points are put in order of y and the k-th left point pairs
/// with the k-th right one: a pair then lies at one height, and its width is the horizontal distance between the
/// edges even when they are tilted. A notch's sides keep their contour order, which its pinned digests rest on.
@_spi(Testing) public func pairSidePoints(_ estimates: [PointEstimate]) -> [(left: PointEstimate, right: PointEstimate)]
{
  func side(_ segment: ContourSegment) -> [PointEstimate] {
    estimates.filter { $0.point.task == .vernier && $0.point.segment == segment }
  }
  func byY(_ pts: [PointEstimate]) -> [PointEstimate] {
    pts.enumerated().sorted { a, b in
      (a.element.point.point.y, a.offset) < (b.element.point.point.y, b.offset)
    }.map(\.element)
  }
  let notch = zip(side(.sideLeft), side(.sideRight)).map { (left: $0, right: $1) }
  let hole = zip(byY(side(.holeLeft)), byY(side(.holeRight))).map { (left: $0, right: $1) }
  return notch + hole
}

func estimateSession(_ log: TrialLog, options o: ObserverReductionOptions) -> SessionEstimates {
  let lapses = lapseByBlock(log)
  let rejected = Set(lapses.indices.filter { lapses[$0] > o.rejectLapse }.map { $0 + 1 })
  let fits = fitPoints(log, rejectBlocks: rejected, options: o.fit)
  let plan = log.header.plan
  func fit(_ id: String) -> PsychometricFit { fits[id]!.0 }

  let layout = log.header.subpixels
  // V0: bias per vertex point, at its window geometry
  var vernierCal: [String: VernierCalibration] = [:]
  var spreads: [(gap: Double, sigma: Double)] = []
  for p in plan where p.task == .vernierCalibration && fit(p.id).lower.isFinite && fit(p.id).upper.isFinite {
    let f = fit(p.id)
    // the bias in rendered units: the PSE against where an unbiased observer would put it, the cut's own light
    // through the layout. Kept in these units, so a cut through a dim stripe does not magnify the V0 point's noise.
    let seen = vernierEquivalent(p, occluder: nil, layout: layout, cut: virtualHousing(p))
    vernierCal[p.id] = VernierCalibration(
      configuration: p.id,
      bias: Interval(value: f.function.mu - seen, lower: f.lower - seen, upper: f.upper - seen),
      sigma: f.function.sigma)
    spreads.append((vernierGap(p), f.function.sigma))
  }
  let (sigma0, gapSlope) = gapSpread(spreads)
  // M0: known = offset + gain × matched
  let m0 = plan.filter { $0.task == .matchingCalibration && fit($0.id).upper.isFinite && fit($0.id).lower.isFinite }.map
  { p -> (matched: Double, known: Double, se: Double) in
    (
      fit(p.id).function.mu, visibleFraction(at: p.point, normal: p.normal, delta: p.known ?? 0, layout: layout),
      fit(p.id).standardError
    )
  }
  var gain = 1.0
  var offset = 0.0
  var residual = 0.0
  if m0.count >= 2 {
    let mx = m0.map(\.matched).reduce(0, +) / Double(m0.count)
    let my = m0.map(\.known).reduce(0, +) / Double(m0.count)
    let sxx = m0.reduce(0) { $0 + ($1.matched - mx) * ($1.matched - mx) }
    let sxy = m0.reduce(0) { $0 + ($1.matched - mx) * ($1.known - my) }
    if sxx > 1e-9 { gain = sxy / sxx }
    offset = my - gain * mx
    residual = (m0.reduce(0) { $0 + pow($1.known - (offset + gain * $1.matched), 2) } / Double(m0.count)).squareRoot()
  }
  let maxBias = m0.map { abs($0.matched - $0.known) }.max() ?? 0
  let matchingSE = (m0.map { $0.se * $0.se }.reduce(0, +) / Double(max(1, m0.count))).squareRoot()

  var estimates: [PointEstimate] = []
  for p in plan {
    let f = fit(p.id)
    let cant = fits[p.id]!.1
    switch p.task {
    case .vernierCalibration, .matchingCalibration:
      estimates.append(
        PointEstimate(
          point: p, fit: f, cantTell: cant, offset: f.function.mu, lower: f.lower, upper: f.upper, inRange: true))
    case .vernier:
      let cal = vernierCal["V0-" + p.id.dropFirst(2)]
      let bias = cal?.bias.value ?? 0
      let biasSE = cal.map { ($0.bias.upper - $0.bias.lower) / 3.92 } ?? 0
      // bias removed in rendered units, then the result and its interval's ends turned into straight-edge offsets
      // through the layout, once
      let c = f.function.mu - bias
      let se = (pow(o.fitIntervalScale * (f.upper - f.lower) / 3.92, 2) + biasSE * biasSE).squareRoot()
      let inRange = abs(f.function.mu) < 2.75 && f.lower.isFinite && f.upper.isFinite
      let v = vernierEdge(fromRendered: c, p, layout: layout)
      let lo = inRange ? vernierEdge(fromRendered: c - 1.96 * se, p, layout: layout) : v - 1.96 * se
      let hi = inRange ? vernierEdge(fromRendered: c + 1.96 * se, p, layout: layout) : v + 1.96 * se
      estimates.append(
        PointEstimate(point: p, fit: f, cantTell: cant, offset: v, lower: lo, upper: hi, inRange: inRange))
    case .matching:
      func corrected(_ m: Double) -> Double { min(1, max(0, offset + gain * m)) }
      // the uncertainty in visible fraction (the fit's, and the calibration's from the M0 residual and its points'
      // errors), then the interval's ends turned into offsets through the layout, which stretches it where a dim
      // stripe is being cut. The fraction falls as the edge moves out, so the ends swap.
      let c = corrected(f.function.mu)
      let fitSE = gain * o.fitIntervalScale * (f.upper - f.lower) / 3.92
      let se = (fitSE * fitSE + residual * residual + matchingSE * matchingSE).squareRoot()
      let d = offsetForFraction(c, at: p.point, normal: p.normal, layout: layout)
      let a = offsetForFraction(min(1, c + 1.96 * se), at: p.point, normal: p.normal, layout: layout)
      let b = offsetForFraction(max(0, c - 1.96 * se), at: p.point, normal: p.normal, layout: layout)
      let inRange = f.lower > 0.03 && f.upper < 0.97 && f.lower.isFinite && f.upper.isFinite
      estimates.append(
        PointEstimate(point: p, fit: f, cantTell: cant, offset: d, lower: min(a, d), upper: max(b, d), inRange: inRange)
      )
    }
  }

  // matching assumes a straight edge across the test bar; on a curve the edge leaves its tangent by up to
  // |κ|·r²/2 over the bar's half-length r = 1.5 px. Half that is added, in quadrature, as a standard error.
  if let shape = try? ContourCurvature(log.header.start, topTolerance: 0.05) {
    var cum: [Double] = [0]
    for k in 1..<shape.curve.count { cum.append(cum[k - 1] + shape.curve[k].distance(to: shape.curve[k - 1])) }
    estimates = estimates.map { e in
      guard e.point.task == .matching else { return e }
      let k = shape.curve.indices.min {
        shape.curve[$0].distance(to: e.point.point) < shape.curve[$1].distance(to: e.point.point)
      }!
      let kappa = abs(shape.curvature(at: cum[k]))
      let model = kappa * 1.5 * 1.5 / 4
      guard model > 0 else { return e }
      let grow = { (h: Double) in (h * h + pow(1.96 * model, 2)).squareRoot() }
      return PointEstimate(
        point: e.point, fit: e.fit, cantTell: e.cantTell, offset: e.offset, lower: e.offset - grow(e.offset - e.lower),
        upper: e.offset + grow(e.upper - e.offset), inRange: e.inRange)
    }
  }
  // with reflection alignment, the parallax left by the eye's distance from the block's ring; without it, the
  // parallax a fixed head position could carry
  if log.header.alignment == .reflection, let run = try? ObserverRun(header: log.header) {
    var blockOf: [String: [Int: Int]] = [:]
    for t in log.trials { blockOf[t.point, default: [:]][t.block, default: 0] += 1 }
    estimates = estimates.map { e in
      guard !e.point.task.isCalibration, let b = blockOf[e.point.id]?.max(by: { $0.value < $1.value })?.key else {
        return e
      }
      let off = e.point.point.distance(to: run.ring(block: b)) + o.alignmentTolerance
      let allowance = o.assumedDepth * off / o.assumedDistance
      let grow = { (h: Double) in (h * h + allowance * allowance).squareRoot() }
      return PointEstimate(
        point: e.point, fit: e.fit, cantTell: e.cantTell, offset: e.offset, lower: e.offset - grow(e.offset - e.lower),
        upper: e.offset + grow(e.upper - e.offset), inRange: e.inRange)
    }
  }
  if log.header.alignment != .reflection {
    let xs = log.header.start.map(\.x)
    let ys = log.header.start.map(\.y)
    let centre = Point<PanelPixels>(x: (xs.min()! + xs.max()!) / 2, y: (ys.min()! + ys.max()!) / 2)
    estimates = estimates.map { e in
      guard !e.point.task.isCalibration else { return e }
      let allowance = o.assumedDepth * e.point.point.distance(to: centre) / o.assumedDistance
      let half = (pow((e.upper - e.lower) / 2, 2) + allowance * allowance).squareRoot()
      return PointEstimate(
        point: e.point, fit: e.fit, cantTell: e.cantTell, offset: e.offset, lower: e.offset - half,
        upper: e.offset + half, inRange: e.inRange)
    }
  }
  // width and centre from paired vernier side points (a hole's vertical edges too)
  var width: Interval?
  var centre: Interval?
  let pairs = pairSidePoints(estimates).filter { $0.left.inRange && $0.right.inRange }
  if !pairs.isEmpty {
    var ws: [(Double, Double)] = []
    var cs: [(Double, Double)] = []
    for (l, r) in pairs {
      let xl = l.point.point.x - l.offset
      let xr = r.point.point.x + r.offset
      let se2 = l.sigma * l.sigma + r.sigma * r.sigma
      ws.append((xr - xl, se2))
      cs.append(((xl + xr) / 2, se2 / 4))
    }
    func combine(_ v: [(Double, Double)]) -> Interval {
      let w = v.map { 1 / max($0.1, 1e-12) }
      let m = zip(v, w).reduce(0) { $0 + $1.0.0 * $1.1 } / w.reduce(0, +)
      // the side points share the observer's calibration, so errors are not independent: use the mean variance
      let se = (v.map(\.1).reduce(0, +) / Double(v.count)).squareRoot()
      return Interval(value: m, lower: m - 1.96 * se, upper: m + 1.96 * se)
    }
    width = combine(ws)
    centre = combine(cs)
  }

  var checks: [ObserverCheck] = []
  let worstSigma = sigma0
  checks.append(
    ObserverCheck(
      name: "vernier-precision", passed: worstSigma <= o.vernierPrecision, blocking: false,
      detail: String(
        format: "V0 spread for abutting windows σ₀ %.3f px (limit %.2f), growing %.4f px per px of gap",
        worstSigma, o.vernierPrecision, gapSlope)))
  checks.append(
    ObserverCheck(
      name: "matching-bias", passed: maxBias <= o.matchingBias, blocking: true,
      detail: String(format: "M0 bias up to %.3f visible fraction (limit %.2f)", maxBias, o.matchingBias)))
  checks.append(
    ObserverCheck(
      name: "matching-transfer", passed: gain >= 0.8 && gain <= 1.25 && residual <= 0.05, blocking: true,
      detail: String(format: "M0 gain %.3f, residual %.3f", gain, residual)))
  let worstLapse = lapses.max() ?? 0
  checks.append(
    ObserverCheck(
      name: "fatigue", passed: worstLapse <= o.fatigueLapse, blocking: false,
      detail: String(format: "block lapse rates up to %.3f; %d block(s) left out", worstLapse, rejected.count)))
  let agreement = taskAgreement(estimates)
  checks.append(
    ObserverCheck(
      name: "task-agreement", passed: agreement.p >= 0.05, blocking: false,
      detail: agreement.dof == 0
        ? "no straight edge along a panel axis carries both tasks; corroboration needs one"
        : String(
          format: "V against M on %d straight points: χ² %.2f, p %.3f (agreement needs p ≥ 0.05)", agreement.dof,
          agreement.chi2, agreement.p)))
  let outOfRange = estimates.filter { !$0.inRange }.map(\.point.id)
  checks.append(
    ObserverCheck(
      name: "range", passed: outOfRange.isEmpty, blocking: false,
      detail: outOfRange.isEmpty
        ? "every point's match lies within its stimulus range"
        : "left out, the edge beyond the stimulus range: " + outOfRange.joined(separator: ", ")
          + "; plan the next session from this result"))
  let summary = ObserverSummary(
    handle: log.header.observer, vernier: vernierCal.values.sorted { $0.configuration < $1.configuration },
    matching: MatchingCalibration(offset: offset, gain: gain, maxBias: maxBias), width: width, centre: centre,
    canCorroborate: worstSigma <= o.vernierPrecision && worstLapse <= o.fatigueLapse)
  return SessionEstimates(log: log, estimates: estimates, summary: summary, checks: checks, lapses: lapses)
}

/// Whether vernier and matching agree on the straight points within their combined intervals: a χ² test of their
/// differences, each over its combined standard error, so the test does not fail by chance more often as points are
/// added.
func taskAgreement(_ estimates: [PointEstimate]) -> (chi2: Double, dof: Int, p: Double) {
  var chi2 = 0.0
  var n = 0
  for v in estimates where v.point.task == .vernier && v.inRange {
    let mid = v.point.id.replacingOccurrences(of: "V-", with: "M-")
    guard let m = estimates.first(where: { $0.point.id == mid }), m.inRange else { continue }
    // the matching offset is along the contour normal, the vernier offset along the axis
    let mAlong = m.offset * m.point.normal.dot(v.point.normal)
    chi2 += pow(v.offset - mAlong, 2) / max(1e-12, v.sigma * v.sigma + m.sigma * m.sigma)
    n += 1
  }
  return (chi2, n, n > 0 ? chiSquareTail(chi2, dof: n) : 0)
}

/// The estimates the contour uses: vernier where there is a vernier point, matching everywhere else (corners,
/// shoulders, and the bottom's middle).
@_spi(Testing) public func contourEstimates(_ e: [PointEstimate]) -> [PointEstimate] {
  let paired = Set(e.filter { $0.point.task == .vernier }.map { "M-" + $0.point.id.dropFirst(2) })
  return e.filter { p in
    guard p.inRange else { return false }
    switch p.point.task {
    case .vernier: return true
    case .matching: return !paired.contains(p.point.id)
    default: return false
    }
  }
}

/// σ₀ and w of σ(g) = √(σ₀² + (w·g)²) fitted to V0 spreads at their gaps, by least squares on σ² against g²; each
/// clamped at zero. With one gap, σ₀ is the spread and w is 0.
func gapSpread(_ v: [(gap: Double, sigma: Double)]) -> (Double, Double) {
  guard !v.isEmpty else { return (0, 0) }
  let x = v.map { $0.gap * $0.gap }
  let y = v.map { $0.sigma * $0.sigma }
  let mx = x.reduce(0, +) / Double(x.count)
  let my = y.reduce(0, +) / Double(y.count)
  let sxx = x.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
  guard sxx > 1e-12 else { return (my.squareRoot(), 0) }
  let slope = max(0, zip(x, y).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / sxx)
  let intercept = max(0, my - slope * mx)
  return (intercept.squareRoot(), slope.squareRoot())
}

/// The measured contour. The start contour is first smoothed along its arc (a moving average over ±2 px), which
/// keeps its shape but removes row-to-row steps a probe leaves. Each measured edge point gives an offset from that
/// smoothed shape along its normal; a smoothing spline of the offsets along the arc, weighted by their intervals,
/// moves the shape onto the measurements. Between sample points the shape comes from the start, corrected by the
/// interpolated offsets. The top border run is rebuilt along the border. A vertex's sigma is its 95% half-width over
/// 1.96, from `vertexHalfWidths`. Returns the vertices after subdivision and, per vertex, whether it carries the
/// corner widening (`curvedVertexInflation`): a vertex is flagged when it lies on a corner or shoulder of the rebuilt
/// contour, and a point inserted by subdivision is flagged when either neighbour is.
@_spi(Testing) public func measuredContour(
  start: [Point<PanelPixels>], estimates: [PointEstimate], panelWidth: Int, panelHeight: Int
)
  throws
  -> (vertices: [ContourVertex], curved: [Bool])
{
  let raw = resampleClosed(start, spacing: 0.2)
  let border = raw.map { $0.y < 0.05 }
  if startIsHole(start) {
    return try measuredHoleContour(
      start: start, estimates: estimates, panelWidth: panelWidth, panelHeight: panelHeight)
  }
  guard let firstBorder = border.firstIndex(of: true),
    let firstFree = (0..<raw.count).map({ (firstBorder + $0) % raw.count }).first(where: { !border[$0] })
  else { throw NotchedError(.profile, "the start contour does not meet the panel's top border") }
  let order = (0..<raw.count).map { (firstFree + $0) % raw.count }.filter { !border[$0] }
  // moving average along the free run, the window shrinking symmetrically near its ends
  var stations = raw
  let half = 10
  for (k, i) in order.enumerated() {
    let r = min(half, k, order.count - 1 - k)
    let window = order[(k - r)...(k + r)]
    stations[i] = Point(
      x: window.reduce(0) { $0 + raw[$1].x } / Double(window.count),
      y: window.reduce(0) { $0 + raw[$1].y } / Double(window.count))
  }
  let normals = outwardNormals(stations, span: 5)
  var arc: [Int: Double] = [:]
  var s = 0.0
  for (k, i) in order.enumerated() {
    if k > 0 { s += stations[i].distance(to: stations[order[k - 1]]) }
    arc[i] = s
  }
  var obs: [(s: Double, offset: Double, sigma: Double, boundSigma: Double, curved: Bool)] = []
  for e in estimates {
    let q = e.point.point + e.point.normal * e.offset
    let i = order.min { stations[$0].distance(to: q) < stations[$1].distance(to: q) }!
    obs.append((arc[i]!, (q - stations[i]).dot(normals[i]), e.sigma, e.boundSigma, e.point.segment.isCurved))
  }
  obs.sort { $0.s < $1.s }
  guard obs.count >= 3 else { throw NotchedError(.profile, "too few sample points for a contour") }
  let fitted = smoothingSpline(
    obs.map(\.s), obs.map(\.offset), weights: obs.map { 1 / max($0.sigma * $0.sigma, 1e-6) }, knotSpacing: 1)
  let widths = vertexHalfWidths(arcs: obs.map(\.s), boundSigmas: obs.map(\.boundSigma))
  let sFirst = obs.first!.s
  let sLast = obs.last!.s
  var moved: [EdgeStation] = []
  for i in stations.indices {
    guard !border[i] else {
      moved.append(EdgeStation(point: raw[i], normal: normals[i], spread: 0, fixed: true))
      continue
    }
    let q = stations[i] + normals[i] * fitted(min(sLast, max(sFirst, arc[i]!)))
    let clamped = Point<PanelPixels>(x: min(Double(panelWidth), max(0, q.x)), y: min(Double(panelHeight), max(0, q.y)))
    moved.append(EdgeStation(point: clamped, normal: normals[i], spread: 0, fixed: false))
  }
  let rebuilt = rebuildBorderRuns(moved, panelWidth: Double(panelWidth), panelHeight: Double(panelHeight))
  // a vertex is widened by its own segment kind: on a corner or shoulder of the rebuilt contour
  let curved = widenedVertices(
    contour: rebuilt.map(\.point), vertexArcs: rebuilt.indices.map { border[$0] ? nil : arc[$0] },
    pointArcs: obs.map(\.s), pointCurved: obs.map(\.curved))
  let vertices = rebuilt.indices.map { i in
    ContourVertex(
      x: rebuilt[i].point.x, y: rebuilt[i].point.y,
      sigma: border[i] ? 0 : widths(arc[i]!) / 1.96 * (curved[i] ? curvedVertexInflation : 1))
  }
  // the widening flags go through `subdivide`, so a point inserted next to a widened vertex, which takes its larger
  // sigma, is flagged with it
  let split = subdivide(vertices, corners: curved, measured: vertices.map { ($0.sigma ?? 0) > 0 })
  return (split.0, split.1)
}

/// Whether a start contour is a hole's: closed, and meeting no part of the panel's top edge, which a notch's does.
func startIsHole(_ start: [Point<PanelPixels>]) -> Bool {
  !meetsTopEdge(resampleClosed(start, spacing: 0.2))
}

/// The measured contour of a hole: the start contour is closed and meets no panel border, so it has no top run to
/// rebuild and no ends. As for a notch, the start is smoothed along its arc (a moving average over ±2 px, here wrapping
/// without shrinking), each measured point gives an offset along its normal, and a smoothing spline of the offsets
/// moves the shape onto them; the spline is periodic in the contour's length, so nothing marks where the arc starts. A
/// vertex's sigma is its 95% half-width over 1.96 from the points beside it round the contour, the last and the first
/// being neighbours, widened by `curvedVertexInflation` on a corner, a shoulder or an arc. Every vertex is measured.
func measuredHoleContour(
  start: [Point<PanelPixels>], estimates: [PointEstimate], panelWidth: Int, panelHeight: Int
) throws -> (vertices: [ContourVertex], curved: [Bool]) {
  let raw = resampleClosed(rotatedToTopmost(start), spacing: 0.2)
  let n = raw.count
  let half = 10
  let stations = raw.indices.map { i in
    let window = (-half...half).map { raw[(i + $0 + n) % n] }
    return Point<PanelPixels>(
      x: window.reduce(0) { $0 + $1.x } / Double(window.count), y: window.reduce(0) { $0 + $1.y } / Double(window.count)
    )
  }
  let normals = outwardNormals(stations, span: 5)
  var arc = [Double](repeating: 0, count: n)
  for i in 1..<n { arc[i] = arc[i - 1] + stations[i].distance(to: stations[i - 1]) }
  let period = arc[n - 1] + stations[n - 1].distance(to: stations[0])
  var obs: [(s: Double, offset: Double, sigma: Double, boundSigma: Double, curved: Bool)] = []
  for e in estimates {
    let q = e.point.point + e.point.normal * e.offset
    let i = stations.indices.min { stations[$0].distance(to: q) < stations[$1].distance(to: q) }!
    obs.append((arc[i], (q - stations[i]).dot(normals[i]), e.sigma, e.boundSigma, e.point.segment.isCurved))
  }
  obs.sort { $0.s < $1.s }
  guard obs.count >= 3 else { throw NotchedError(.profile, "too few sample points for a contour") }
  let fitted = smoothingSpline(
    obs.map(\.s), obs.map(\.offset), weights: obs.map { 1 / max($0.sigma * $0.sigma, 1e-6) }, knotSpacing: 1,
    period: period)
  let widths = periodicVertexHalfWidths(arcs: obs.map(\.s), boundSigmas: obs.map(\.boundSigma))
  let moved = stations.indices.map { i -> Point<PanelPixels> in
    let q = stations[i] + normals[i] * fitted(arc[i])
    return Point(x: min(Double(panelWidth), max(0, q.x)), y: min(Double(panelHeight), max(0, q.y)))
  }
  let curved = widenedVertices(
    contour: moved, vertexArcs: arc.map { Optional($0) }, pointArcs: obs.map(\.s), pointCurved: obs.map(\.curved))
  let vertices = moved.indices.map { i in
    ContourVertex(
      x: moved[i].x, y: moved[i].y, sigma: widths(arc[i]) / 1.96 * (curved[i] ? curvedVertexInflation : 1))
  }
  let split = subdivide(vertices, corners: curved, measured: vertices.map { _ in true })
  return (split.0, split.1)
}

/// `vertexHalfWidths` round a closed contour: 1.96 times the larger `boundSigma` of the two points either side of
/// arc position `s`, the last point and the first being neighbours across the seam.
@_spi(Testing) public func periodicVertexHalfWidths(arcs: [Double], boundSigmas: [Double]) -> (Double) -> Double {
  let n = arcs.count
  return { s in
    let j = arcs.firstIndex { $0 >= s } ?? n
    return 1.96 * max(boundSigmas[(j + n - 1) % n], boundSigmas[j % n])
  }
}

/// Which vertices of the rebuilt contour take the `curvedVertexInflation` widening. By the contour's own curvature
/// (a corner or shoulder by `ContourCurvature`'s definition) when it can be computed. When it cannot (a contour too
/// short to segment), a vertex is widened when either sample point beside it along the arc (`pointArcs`, ascending;
/// the end point alone beyond the ends) is a corner or shoulder point (`pointCurved`). Vertices without an arc
/// position (`vertexArcs` nil, the top border) are never widened.
@_spi(Testing) public func widenedVertices(
  contour: [Point<PanelPixels>], vertexArcs: [Double?], pointArcs: [Double], pointCurved: [Bool]
) -> [Bool] {
  if let shape = try? ContourCurvature(contour, topTolerance: 0.05) {
    return shape.vertexSegments.map { $0?.kind.isCurved ?? false }
  }
  let n = pointArcs.count
  return vertexArcs.map { arc in
    guard let s = arc, n > 0 else { return false }
    if s <= pointArcs[0] { return pointCurved[0] }
    if s >= pointArcs[n - 1] { return pointCurved[n - 1] }
    let j = pointArcs.firstIndex { $0 >= s }!
    return pointCurved[j - 1] || pointCurved[j]
  }
}

/// How much a vertex on a corner or shoulder (by the rebuilt contour's own curvature) widens its bound over its
/// points': the smallest factor, on a half-step grid, at which, over the seeded simulated sessions in the tests,
/// 95% of corner vertices lie within 1.96 sigma of the truth when the start is a rough hand-fit (circular corners
/// where the truth is squarer, up to 2.2 px off). The smoothing spline cannot follow such a
/// corner past the stimulus range, so its error is a bias the points' intervals do not carry; a factor is the
/// conservative stand-in for modelling it.
let curvedVertexInflation = 5.0

/// The 95% half-width of the contour at arc position `s`, from the sample points along the arc (`arcs`, ascending):
/// 1.96 times the larger `boundSigma` of the two points either side, or the end point's beyond the end points. Taking
/// the larger neighbour, not an interpolation, keeps a bound from narrowing between a wide point and a narrow one.
/// `measuredContour` widens it by `curvedVertexInflation` on vertices of the contour that lie on a corner or shoulder.
func vertexHalfWidths(arcs: [Double], boundSigmas: [Double]) -> (Double) -> Double {
  let n = arcs.count
  return { s in
    if s <= arcs[0] { return 1.96 * boundSigmas[0] }
    if s >= arcs[n - 1] { return 1.96 * boundSigmas[n - 1] }
    let j = arcs.firstIndex { $0 >= s }!
    return 1.96 * max(boundSigmas[j - 1], boundSigmas[j])
  }
}

/// A discrete smoothing spline in the plane: x and y as functions of the parameter, each a sequence of knot values
/// `knotSpacing` apart, linear between knots, minimising the weighted squared residual plus λ times the sum of squared
/// second differences. λ is chosen so the weighted sum of squared residuals along each point's normal equals the number
/// of points (each about one standard error from the curve), within the range available. Pentadiagonal, solved in
/// linear time. With `period`, the curve repeats every `period` in the parameter: the knots wrap, the second
/// differences run round the seam, and the system is solved by `solveCyclicBanded`; there are
/// `max(8, round(period / h))` knots and the parameters are taken modulo the period.
func smoothingCurve(
  _ t: [Double], _ p: [Point<PanelPixels>], normals: [Vector<PanelPixels>], weights w: [Double], knotSpacing h: Double,
  period: Double? = nil
) -> (Double) -> Point<PanelPixels> {
  let t0 = period == nil ? t.first! : 0
  let t1 = period ?? t.last!
  let k = period == nil ? max(4, Int(((t1 - t0) / h).rounded(.up)) + 1) : max(8, Int((t1 / h).rounded()))
  let step = period == nil ? (t1 - t0) / Double(k - 1) : t1 / Double(k)
  /// The knot after `j`: the next, or the first past the last when the curve is periodic.
  func after(_ j: Int) -> Int { period == nil ? j + 1 : (j + 1) % k }
  func basis(_ v: Double) -> (Int, Double) {
    if let period {
      var r = v.truncatingRemainder(dividingBy: period)
      if r < 0 { r += period }
      let u = r / step
      let j = min(k - 1, Int(u.rounded(.down)))
      return (j, u - Double(j))
    }
    let u = step > 0 ? (v - t0) / step : 0
    let j = min(k - 2, max(0, Int(u.rounded(.down))))
    return (j, u - Double(j))
  }
  // the normal equations' band: diagonal d, first off-diagonal e, second off-diagonal f
  var d0 = [Double](repeating: 0, count: k)
  var e0 = [Double](repeating: 0, count: k)
  var bx = [Double](repeating: 0, count: k)
  var by = [Double](repeating: 0, count: k)
  for i in t.indices {
    let (j, u) = basis(t[i])
    let j2 = after(j)
    d0[j] += w[i] * (1 - u) * (1 - u)
    d0[j2] += w[i] * u * u
    e0[j] += w[i] * (1 - u) * u
    bx[j] += w[i] * (1 - u) * p[i].x
    bx[j2] += w[i] * u * p[i].x
    by[j] += w[i] * (1 - u) * p[i].y
    by[j2] += w[i] * u * p[i].y
  }
  // DᵀD for second differences
  var dd = [Double](repeating: 0, count: k)
  var de = [Double](repeating: 0, count: k)
  var df = [Double](repeating: 0, count: k)
  for i in 0..<(period == nil ? k - 2 : k) {
    let c = [1.0, -2.0, 1.0]
    for a in 0..<3 {
      dd[(i + a) % k] += c[a] * c[a]
      if a < 2 { de[(i + a) % k] += c[a] * c[a + 1] }
    }
    df[i] += c[0] * c[2]
  }
  func solve(_ lambda: Double, _ rhs: [Double]) -> [Double] {
    let diag = (0..<k).map { d0[$0] + lambda * dd[$0] + 1e-9 }
    let off1 = (0..<k).map { e0[$0] + lambda * de[$0] }
    let off2 = (0..<k).map { lambda * df[$0] }
    if period != nil { return solveCyclicBanded(diag: diag, off1: off1, off2: off2, rhs: rhs) }
    return solveBanded(diag: diag, off1: off1, off2: off2, rhs: rhs)
  }
  func residual(_ zx: [Double], _ zy: [Double]) -> Double {
    t.indices.reduce(0) { acc, i in
      let (j, u) = basis(t[i])
      let j2 = after(j)
      let fx = zx[j] * (1 - u) + zx[j2] * u
      let fy = zy[j] * (1 - u) + zy[j2] * u
      let r = (p[i].x - fx) * normals[i].dx + (p[i].y - fy) * normals[i].dy
      return acc + w[i] * r * r
    }
  }
  let target = Double(t.count)
  var lo = -4.0
  var hi = 8.0
  var zx = solve(pow(10, hi), bx)
  var zy = solve(pow(10, hi), by)
  if residual(zx, zy) > target {
    for _ in 0..<40 {
      let mid = (lo + hi) / 2
      let cx = solve(pow(10, mid), bx)
      let cy = solve(pow(10, mid), by)
      if residual(cx, cy) > target {
        hi = mid
      } else {
        lo = mid
        zx = cx
        zy = cy
      }
    }
    if residual(zx, zy) > target {
      zx = solve(pow(10, lo), bx)
      zy = solve(pow(10, lo), by)
    }
  }
  let kx = zx
  let ky = zy
  return { v in
    let (j, u) = basis(v)
    let j2 = after(j)
    return Point(x: kx[j] * (1 - u) + kx[j2] * u, y: ky[j] * (1 - u) + ky[j2] * u)
  }
}

/// Solves a symmetric pentadiagonal system: `diag[i]` on the diagonal, `off1[i]` at (i, i+1) and (i+1, i),
/// `off2[i]` at (i, i+2) and (i+2, i). Gaussian elimination without pivoting, for positive definite systems.
public func solveBanded(diag: [Double], off1: [Double], off2: [Double], rhs: [Double]) -> [Double] {
  let n = diag.count
  // band[r][c - r + 2] holds element (r, c) for c in r - 2 ... r + 2
  var band = (0..<n).map { i -> [Double] in
    [i >= 2 ? off2[i - 2] : 0, i >= 1 ? off1[i - 1] : 0, diag[i], i + 1 < n ? off1[i] : 0, i + 2 < n ? off2[i] : 0]
  }
  var b = rhs
  for i in 0..<n {
    let pivot = band[i][2]
    guard abs(pivot) > 1e-300 else { continue }
    for r in (i + 1)..<min(i + 3, n) {
      let f = band[r][i - r + 2] / pivot
      guard f != 0 else { continue }
      for c in i..<min(i + 3, n) { band[r][c - r + 2] -= f * band[i][c - i + 2] }
      b[r] -= f * b[i]
    }
  }
  var x = [Double](repeating: 0, count: n)
  for i in stride(from: n - 1, through: 0, by: -1) {
    var v = b[i]
    if i + 1 < n { v -= band[i][3] * x[i + 1] }
    if i + 2 < n { v -= band[i][4] * x[i + 2] }
    x[i] = v / band[i][2]
  }
  return x
}

/// Solves a symmetric cyclic pentadiagonal system: `diag[i]` on the diagonal, `off1[i]` at (i, i+1 mod n) and its
/// mirror, `off2[i]` at (i, i+2 mod n) and its mirror, for `n >= 5`. The corner entries, which join the last rows to
/// the first, are a symmetric matrix on the four indices 0, 1, n-2 and n-1. With them replaced by a diagonal `d`
/// that keeps the banded part positive definite, the system is banded, and the replacement is undone by a rank-4
/// correction (Woodbury): five banded solves and a 4 by 4 one, linear in `n`.
public func solveCyclicBanded(diag: [Double], off1: [Double], off2: [Double], rhs: [Double]) -> [Double] {
  let n = diag.count
  let s = [0, 1, n - 2, n - 1]
  // the corner entries as a 4 by 4 matrix over `s`: (n-1, 0) is off1[n-1]; (n-2, 0) is off2[n-2]; (n-1, 1) is off2[n-1]
  var c = [[Double]](repeating: [Double](repeating: 0, count: 4), count: 4)
  func put(_ a: Int, _ b: Int, _ v: Double) {
    c[a][b] += v
    c[b][a] += v
  }
  put(0, 3, off1[n - 1])
  put(0, 2, off2[n - 2])
  put(1, 3, off2[n - 1])
  let d = 1.01 * c.map { $0.map(abs).reduce(0, +) }.max()! + 1e-12
  var lifted = diag
  for i in s { lifted[i] += d }
  let banded = { (b: [Double]) in solveBanded(diag: lifted, off1: off1, off2: off2, rhs: b) }
  // A = T + P W Pᵀ with T the lifted banded matrix and W = C - d I on the four indices
  var w = c
  for a in 0..<4 { w[a][a] -= d }
  let y = banded(rhs)
  // columns of T⁻¹P
  let z = s.map { i -> [Double] in
    var e = [Double](repeating: 0, count: n)
    e[i] = 1
    return banded(e)
  }
  // (W⁻¹ + Pᵀ T⁻¹ P) q = Pᵀ y
  var wInv = [[Double]](repeating: [Double](repeating: 0, count: 4), count: 4)
  for col in 0..<4 {
    var e = [Double](repeating: 0, count: 4)
    e[col] = 1
    let x = solveDense(w, e)
    for r in 0..<4 { wInv[r][col] = x[r] }
  }
  var m = wInv
  for a in 0..<4 { for b in 0..<4 { m[a][b] += z[b][s[a]] } }
  let q = solveDense(m, s.map { y[$0] })
  return (0..<n).map { i in y[i] - (0..<4).reduce(0) { $0 + z[$1][i] * q[$1] } }
}

/// Solves a small dense system by Gaussian elimination with partial pivoting.
func solveDense(_ a: [[Double]], _ b: [Double]) -> [Double] {
  let n = b.count
  var m = a
  var x = b
  for i in 0..<n {
    let p = (i..<n).max { abs(m[$0][i]) < abs(m[$1][i]) }!
    m.swapAt(i, p)
    x.swapAt(i, p)
    for r in (i + 1)..<max(n, i + 1) {
      let f = m[r][i] / m[i][i]
      for cIdx in i..<n { m[r][cIdx] -= f * m[i][cIdx] }
      x[r] -= f * x[i]
    }
  }
  for i in stride(from: n - 1, through: 0, by: -1) {
    var v = x[i]
    for cIdx in (i + 1)..<max(n, i + 1) { v -= m[i][cIdx] * x[cIdx] }
    x[i] = v / m[i][i]
  }
  return x
}

/// A discrete smoothing spline of one variable (kept for offsets along a curve): see `smoothingCurve`.
@_spi(Testing) public func smoothingSpline(
  _ x: [Double], _ y: [Double], weights w: [Double], knotSpacing h: Double, period: Double? = nil
)
  -> (Double) -> Double
{
  let c = smoothingCurve(
    x, y.map { Point(x: 0, y: $0) }, normals: x.map { _ in Vector(dx: 0, dy: 1) }, weights: w, knotSpacing: h,
    period: period)
  return { c($0).y }
}

/// ln Γ(x) for x > 0, by the Lanczos approximation (g = 7, nine coefficients): relative error below 1e-13.
func lnGamma(_ x: Double) -> Double {
  let c = [
    0.999_999_999_999_809_93, 676.520_368_121_885_1, -1259.139_216_722_402_8, 771.323_428_777_653_13,
    -176.615_029_162_140_59, 12.507_343_278_686_905, -0.138_571_095_265_720_12, 9.984_369_578_019_571_6e-6,
    1.505_632_735_149_311_6e-7,
  ]
  if x < 0.5 { return log(Double.pi / abs(sin(Double.pi * x))) - lnGamma(1 - x) }
  let z = x - 1
  var a = c[0]
  for i in 1..<9 { a += c[i] / (z + Double(i)) }
  let t = z + 7.5
  return 0.5 * log(2 * Double.pi) + (z + 0.5) * log(t) - t + log(a)
}

/// The upper tail of the χ² distribution with `k` degrees of freedom at `x`.
public func chiSquareTail(_ x: Double, dof k: Int) -> Double {
  let a = Double(k) / 2
  let z = x / 2
  guard z > 0 else { return 1 }
  let lg = lnGamma(a)
  if z < a + 1 {
    var sum = 1 / a
    var term = 1 / a
    var n = a
    for _ in 0..<500 {
      n += 1
      term *= z / n
      sum += term
      if term < sum * 1e-14 { break }
    }
    return max(0, 1 - sum * exp(-z + a * log(z) - lg))
  }
  var b = z + 1 - a
  var c = 1 / 1e-300
  var d = 1 / b
  var hval = d
  for i in 1...500 {
    let an = -Double(i) * (Double(i) - a)
    b += 2
    d = an * d + b
    if abs(d) < 1e-300 { d = 1e-300 }
    c = b + an / c
    if abs(c) < 1e-300 { c = 1e-300 }
    d = 1 / d
    let del = d * c
    hval *= del
    if abs(del - 1) < 1e-14 { break }
  }
  return exp(-z + a * log(z) - lg) * hval
}

/// Reduces one or more trial logs of the same display to a profile and its report. One log gives `measured`; two or
/// more on different dates give `corroborated` when the two tasks agree on the straight edges within their combined
/// intervals in every session and every observer may corroborate. The status is held at `seed`, with a named reason in
/// `statusCaps`, for a simulated log and unless `panel` states a subpixel layout, `rgb-stripe` or `bgr-stripe`, that a
/// photo verified and that every log assumed (`observerStatusCaps`). A panel description is carried
/// into the profile (schema 0.4) and its block joins the evidence digest, so reductions of the same logs with different
/// panel descriptions, or with and without one, never share an id.
public func reduceObserverLogs(
  _ logs: [TrialLog], panel: PanelConstruction? = nil, options o: ObserverReductionOptions = ObserverReductionOptions()
) throws
  -> ObserverReport
{
  guard let first = logs.first else { throw NotchedError(.usage, "no trial logs") }
  guard logs.allSatisfy({ $0.header.key == first.header.key }) else {
    throw NotchedError(.usage, "the trial logs are for different displays")
  }
  // each point's normal and gap come from the start contour and the plan, so pooling needs the same of both
  guard logs.allSatisfy({ $0.header.plan == first.header.plan && $0.header.start == first.header.start }) else {
    throw NotchedError(.usage, "the trial logs start from different seeds, so their points cannot be pooled")
  }
  let sessions = logs.map { estimateSession($0, options: o) }
  // pool each point across sessions, inverse-variance weighted
  let pooled = first.header.plan.map { p in
    pooledEstimate(point: p, sessions: sessions.compactMap { s in s.estimates.first { $0.point.id == p.id } })
  }
  var checks =
    sessions.count == 1
    ? sessions[0].checks
    : sessions.enumerated().flatMap { i, s in
      s.checks.map {
        ObserverCheck(
          name: "\($0.name) (session \(i + 1))", passed: $0.passed, blocking: $0.blocking, detail: $0.detail)
      }
    }
  let key = first.header.key
  let (vertices, curvedFlags) = try measuredContour(
    start: first.header.start, estimates: contourEstimates(pooled), panelWidth: key.panelWidth,
    panelHeight: key.panelHeight)
  let polygon = vertices.map(\.point)
  checks.append(
    ObserverCheck(
      name: "simple-curve", passed: firstCrossing(polygon) == nil && signedArea(polygon) > 0, blocking: true,
      detail: firstCrossing(polygon).map { "edges \($0.0) and \($0.1) cross" } ?? "closed, clockwise, no crossings"))
  // insets never shrink going down: each row's left edge moves right and right edge left, by more than the rows'
  // own 95% uncertainty
  var probe = try Profile(
    id: "check", key: key, fingerprint: first.header.fingerprint, contour: vertices, status: .seed, scope: .device,
    alignment: first.header.alignment
  ).sealed()
  // a hole is closed and clear of the top edge, or lies on it: then its plan has hole classes, a notch's none
  let closedHole = startIsHole(first.header.start)
  let isHole = closedHole || first.header.plan.contains { $0.segment.isHole }
  if !isHole {
    var monotonic = true
    var rowSigma: [Int: Double] = [:]
    for v in vertices {
      rowSigma[Int(v.y.rounded(.down)), default: 0] = max(rowSigma[Int(v.y.rounded(.down))] ?? 0, v.sigma ?? 0)
    }
    if let spans = try? rowSpans(probe) {
      for (a, b) in zip(spans.rows, spans.rows.dropFirst()) where b.rowCoverage > 0.999 {
        let tol = max(0.05, 1.96 * max(rowSigma[a.row] ?? 0, rowSigma[b.row] ?? 0))
        if b.left < a.left - tol || b.right > a.right + tol { monotonic = false }
      }
    } else {
      monotonic = false
    }
    checks.append(
      ObserverCheck(
        name: "monotonic", passed: monotonic, blocking: false,
        detail: monotonic ? "insets never shrink going down" : "an inset shrinks going down"))
  }
  let xs = polygon.map(\.x)
  let ys = polygon.map(\.y)
  if !isHole, let r = first.header.fingerprint.reportedNotch {
    let s = first.header.fingerprint.scale
    // the sides against the rectangle's sides, shoulders left out: their flare is not part of what macOS reports
    let shape = try? ContourCurvature(polygon, topTolerance: 0.05)
    let sideX = polygon.indices.filter { shape?.vertexSegments[$0].map { $0.kind != .shoulder } ?? (shape == nil) }.map
    {
      polygon[$0].x
    }
    let dl = abs((sideX.min() ?? xs.min()!) - r.x * s)
    let dr = abs((sideX.max() ?? xs.max()!) - r.maxX * s)
    let db = abs(ys.max()! - r.maxY * s)
    checks.append(
      ObserverCheck(
        name: "reported-rectangle", passed: max(dl, dr, db) <= s, blocking: false,
        detail: String(
          format: "sides left %.2f, right %.2f, bottom %.2f px from the reported rectangle (limit 1 pt, %.0f px)", dl,
          dr, db,
          s)))
  }
  // symmetry: each measured point mirrored about the measured centre, against the contour
  let centreX = sessions[0].summary.centre?.value ?? (xs.min()! + xs.max()!) / 2
  var chi2 = 0.0
  var dof = 0
  for e in contourEstimates(pooled) where ![.bottom, .holeTop, .holeBottom].contains(e.point.segment) {
    let moved = e.point.point + e.point.normal * e.offset
    let mirrored = Point<PanelPixels>(x: 2 * centreX - moved.x, y: moved.y)
    let d = abs(distanceToPolygon(mirrored, polygon))
    chi2 += d * d / max(2 * e.sigma * e.sigma, 1e-9)
    dof += 1
  }
  let symmetry = (chi2, dof, chiSquareTail(chi2, dof: max(1, dof)))
  var centred = (z: 0.0, p: 1.0)
  if let c = sessions[0].summary.centre {
    let se = (c.upper - c.lower) / 3.92
    let z = (c.value - Double(key.panelWidth) / 2) / max(se, 1e-9)
    centred = (z, 2 * (1 - normalCDF(abs(z))))
  }

  let dates = Set(logs.map(\.header.date))
  let agreeEverywhere = sessions.allSatisfy { s in s.checks.first { $0.name == "task-agreement" }?.passed ?? false }
  let canCorroborate = sessions.allSatisfy(\.summary.canCorroborate)
  var eligible: ProfileStatus = .measured
  if logs.count >= 2 && dates.count >= 2 && agreeEverywhere && canCorroborate { eligible = .corroborated }
  let statusCaps = observerStatusCaps(logs, panel: panel)
  let status = statusCaps.reduce(eligible) { min($0, $1.status) }
  let blocked = checks.contains { $0.blocking && !$0.passed }
  let measuredIndices = vertices.indices.filter { (vertices[$0].sigma ?? 0) > 0 }
  let straight = measuredIndices.filter { !curvedFlags[$0] }.map { 1.96 * (vertices[$0].sigma ?? 0) }
  let curved = measuredIndices.filter { curvedFlags[$0] }.map { 1.96 * (vertices[$0].sigma ?? 0) }
  var summary = sessions[0].summary
  summary.canCorroborate = canCorroborate
  if sessions.count > 1 {
    // width and centre pooled across sessions
    func pool(_ v: [Interval]) -> Interval? {
      guard !v.isEmpty else { return nil }
      let w = v.map { 1 / max(pow(($0.upper - $0.lower) / 3.92, 2), 1e-12) }
      let m = zip(v, w).reduce(0) { $0 + $1.0.value * $1.1 } / w.reduce(0, +)
      let se = 1 / w.reduce(0, +).squareRoot()
      return Interval(value: m, lower: m - 1.96 * se, upper: m + 1.96 * se)
    }
    summary.width = pool(sessions.compactMap(\.summary.width))
    summary.centre = pool(sessions.compactMap(\.summary.centre))
  }
  var profile: Profile?
  if !blocked {
    // the panel block (layout name, verification, photo digest) is a parameter of the digest, so one set of logs
    // under two layout names, or with and without a verification, gives two ids
    let evidence =
      logs.count == 1 && panel == nil
      ? first.digest
      : try evidenceDigest(items: logs.map { Array($0.digest.utf8) }, parameters: panel?.json ?? .null)
    // each log's tool version, and where this library's differs, its own: the same log reduced by another library
    // version gives other bounds, so the profile names both
    let measurements = logs.flatMap { l in
      [l.header.tool, Notched.version].reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.flatMap {
        version in
        [MeasurementMethod.observerVernier, .observerMatching].map {
          Measurement(method: $0, version: version, date: l.header.date, contributor: l.header.observer)
        }
      }
    }
    probe = try Profile(
      id: "\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight)-observer-\(evidence.dropFirst(7).prefix(12))",
      key: key,
      fingerprint: first.header.fingerprint, contour: vertices, status: status, scope: .device,
      error: ProfileError(
        contourMax95Straight: percentile95(straight) ?? 0, contourMax95Corner: percentile95(curved) ?? 0),
      measurements: measurements, evidenceDigest: evidence, observer: summary, alignment: first.header.alignment,
      instrumentVerification: .none, cutout: closedHole ? .hole(.interior) : (isHole ? .hole(.topEdge) : nil),
      panel: panel
    ).sealed()
    profile = probe
  }
  return ObserverReport(
    estimates: pooled, summary: summary, checks: checks, lapseByBlock: sessions.flatMap(\.lapses), symmetry: symmetry,
    centred: centred, trials: logs.reduce(0) { $0 + $1.trials.count }, eligibleStatus: eligible,
    statusCaps: statusCaps, profile: profile)
}

/// One point's estimates from several sessions as one. In-range estimates are pooled, or all of them when none is.
/// A single estimate keeps its own interval, which the subpixel layout can make asymmetric. Several give the
/// inverse-variance weighted mean (weights from the mean half-widths) and a symmetric interval whose half-width is
/// 1.96 times the standard error of that mean, taking each session's larger half as its standard error:
/// sqrt(sum w²b²) / sum w, for weights w and larger-half standard errors b. A session's layout-made asymmetry is
/// not narrowed away by pooling.
func pooledEstimate(point p: SamplePoint, sessions all: [PointEstimate]) -> PointEstimate {
  let usable = all.filter(\.inRange)
  let use = usable.isEmpty ? all : usable
  let cantTell = all.reduce(0) { $0 + $1.cantTell }
  if use.count == 1 {
    let e = use[0]
    return PointEstimate(
      point: p, fit: e.fit, cantTell: cantTell, offset: e.offset, lower: e.lower, upper: e.upper,
      inRange: !usable.isEmpty)
  }
  let w = use.map { 1 / max($0.sigma * $0.sigma, 1e-12) }
  let mean = zip(use, w).reduce(0) { $0 + $1.0.offset * $1.1 } / w.reduce(0, +)
  let se = zip(use, w).reduce(0) { $0 + pow($1.1 * $1.0.boundSigma, 2) }.squareRoot() / w.reduce(0, +)
  return PointEstimate(
    point: p, fit: use[0].fit, cantTell: cantTell, offset: mean, lower: mean - 1.96 * se, upper: mean + 1.96 * se,
    inRange: !usable.isEmpty)
}

/// Unsigned distance from `p` to the closed polygon.
func distanceToPolygon(_ p: Point<PanelPixels>, _ poly: [Point<PanelPixels>]) -> Double {
  var best = Double.infinity
  for i in poly.indices {
    let a = poly[i]
    let b = poly[(i + 1) % poly.count]
    let ab = b - a
    let ap = p - a
    let t = max(0, min(1, ap.dot(ab) / max(1e-12, ab.dot(ab))))
    best = min(best, p.distance(to: a + ab * t))
  }
  return best
}

/// One segment's figure for a report: the 95th percentile of the points' 95% half-intervals, and how many points.
public struct SegmentBound: Equatable, Sendable {
  public let segment: ContourSegment
  public let task: ObserverTask
  public let bound: Double
  public let points: Int
}

extension ObserverReport {
  /// Per segment and task, the 95th percentile of the in-range points' 95% half-intervals, px.
  public var segmentBounds: [SegmentBound] {
    var out: [SegmentBound] = []
    for segment in ContourSegment.allCases where segment != .calibration {
      for task in [ObserverTask.vernier, .matching] {
        let e = estimates.filter { $0.point.segment == segment && $0.point.task == task && $0.inRange }
        guard !e.isEmpty else { continue }
        out.append(
          SegmentBound(
            segment: segment, task: task, bound: percentile95(e.map { 1.96 * $0.boundSigma }) ?? 0, points: e.count))
      }
    }
    return out
  }
}
