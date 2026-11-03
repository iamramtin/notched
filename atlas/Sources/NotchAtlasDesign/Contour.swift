// NotchContour: a profile's contour prepared for design work. It carries the profile (and so its status), the region
// the design operations work on, and a smoothing spline through the contour for arc length, tangent, normal, and
// curvature. Named segments come from the spline's curvature.
import Foundation
import NotchAtlasCore

/// How far the smoothing spline sits from the contour's own vertices, in panel pixels.
public struct SplineResidual: Equatable, Sendable {
  public let rms: Double
  public let max: Double
}

/// A stretch of the contour of one character, found from the spline's curvature.
public struct ContourSegment: Equatable, Sendable {
  public enum Kind: String, Sendable, CaseIterable {
    /// Concave: the outline curves away from the cut-out, as where it meets the panel's top edge.
    case shoulder
    /// Straight and mostly vertical.
    case side
    /// Convex.
    case corner
    /// Straight, mostly horizontal, and lowest.
    case bottom
    /// Straight, any other direction.
    case straight
  }

  /// The kind, prefixed by `left` or `right` when the segment lies clearly to one side, such as `left-corner`.
  public let name: String
  public let kind: Kind
  /// Spline parameter range. On a closed contour it can run past `length`, wrapping to the start.
  public let range: ClosedRange<Double>
  /// Mean curvature, px⁻¹: positive where the cut-out is convex.
  public let meanCurvature: Double
  /// The curvature of largest magnitude in the segment, px⁻¹.
  public let peakCurvature: Double
}

/// A profile's contour with its smoothing spline and segments. Every result derived from it names the profile by id
/// and digest, and carries its status: a `seed` stays a seed through every design operation.
public struct NotchContour: Sendable {
  public static let defaultSmoothing = 6.0
  public static let defaultCurvatureThreshold = 0.015
  public static let defaultExtension = 64.0

  public let profile: Profile
  public var status: ProfileStatus { profile.status }
  /// The panel, in panel pixels.
  public let panel: Rect<PanelPixels>
  /// The x range of the contour's run along the panel's top edge, or nil when it does not touch the edge.
  public let topEdge: ClosedRange<Double>?
  /// The contour's vertices off the panel's top edge, in contour order, from the right end of the top edge to its
  /// left end; all of them when the contour does not touch the edge.
  public let curve: [Point<PanelPixels>]
  /// Whether the spline is periodic: the contour does not touch the panel's top edge.
  public var isClosed: Bool { topEdge == nil }
  /// The region the design operations work on: the cut-out, continued `extensionHeight` px above the panel's top
  /// edge, since the housing continues there. Inner offsets therefore run up to the panel's edge. Results are clipped
  /// to the panel.
  public let region: Loop<PanelPixels>
  public let extensionHeight: Double
  /// The length scale the spline averages over, px: features shorter than it are attenuated by half or more.
  public let smoothingLength: Double
  public let curvatureThreshold: Double
  public let residual: SplineResidual
  public let segments: [ContourSegment]
  /// The spline's parameter range: the arc length of the contour's own polyline off the top edge.
  public var length: Double { spline.length }

  let spline: CurveSpline
  let boundary: Boundary

  /// Prepares `profile`, which must be sealed.
  /// - Parameters:
  ///   - smoothing: the smoothing spline's length scale, px.
  ///   - curvatureThreshold: |curvature| above which a stretch counts as a corner or shoulder, px⁻¹.
  ///   - extensionHeight: how far the region continues above the panel; inner offsets must stay smaller.
  public init(
    profile: Profile, smoothing: Double = defaultSmoothing, curvatureThreshold: Double = defaultCurvatureThreshold,
    extensionHeight: Double = defaultExtension
  ) throws {
    guard try profile.computedDigest() == profile.digest else {
      throw AtlasError(.profile, "profile \(profile.id): digest does not match its content; seal it before deriving")
    }
    guard smoothing > 0, curvatureThreshold > 0, extensionHeight > 0 else {
      throw AtlasError(.usage, "smoothing, curvature threshold, and extension must be positive")
    }
    self.profile = profile
    panel = Rect(x: 0, y: 0, width: Double(profile.key.panelWidth), height: Double(profile.key.panelHeight))
    smoothingLength = smoothing
    self.curvatureThreshold = curvatureThreshold
    self.extensionHeight = extensionHeight
    let pts = profile.polygon
    guard pts.count >= 4 else { throw AtlasError(.profile, "the contour has fewer than four vertices") }

    let (open, top) = try splitTopEdge(pts)
    topEdge = top
    curve = open
    var region = open
    if let top {
      region.append(Point(x: top.lowerBound, y: -extensionHeight))
      region.append(Point(x: top.upperBound, y: -extensionHeight))
    }
    self.region = region
    boundary = Boundary(loops: [region])
    spline = CurveSpline(curve, closed: topEdge == nil, smoothing: smoothing)
    residual = spline.residual(curve)
    segments = findSegments(spline, threshold: curvatureThreshold, minimumLength: smoothing)
  }

  // MARK: differential geometry

  public func point(at s: Double) -> Point<PanelPixels> {
    let (x, y) = spline.value(s)
    return Point(x: x, y: y)
  }

  /// The unit tangent, in contour order.
  public func tangent(at s: Double) -> Vector<PanelPixels> {
    let (dx, dy, _, _) = spline.derivatives(s)
    return Vector(dx: dx, dy: dy).unit
  }

  /// The unit normal pointing out of the cut-out.
  public func normal(at s: Double) -> Vector<PanelPixels> {
    let t = tangent(at: s)
    return Vector(dx: t.dy, dy: -t.dx)
  }

  /// Curvature, px⁻¹: positive where the cut-out is convex, negative where concave.
  public func curvature(at s: Double) -> Double {
    let (dx, dy, ddx, ddy) = spline.derivatives(s)
    let speed = (dx * dx + dy * dy).squareRoot()
    return speed > 0 ? cross(dx, dy, ddx, ddy) / (speed * speed * speed) : 0
  }

  /// The spline's arc length between two parameters, by five-point Gauss–Legendre quadrature per spline interval.
  public func arcLength(from a: Double, to b: Double) -> Double {
    guard b > a else { return a > b ? -arcLength(from: b, to: a) : 0 }
    let gx = [-0.906_179_845_938_664, -0.538_469_310_105_683, 0, 0.538_469_310_105_683, 0.906_179_845_938_664]
    let gw = [
      0.236_926_885_056_189, 0.478_628_670_499_366, 0.568_888_888_888_889, 0.478_628_670_499_366, 0.236_926_885_056_189,
    ]
    let h = spline.h
    var total = 0.0
    // whole spline intervals between a and b, split at the interval boundaries
    var cuts = [a]
    var k = (a / h).rounded(.down) + 1
    while k * h < b {
      if k * h > a { cuts.append(k * h) }
      k += 1
    }
    cuts.append(b)
    for (s0, s1) in zip(cuts, cuts.dropFirst()) {
      let mid = (s0 + s1) / 2
      let half = (s1 - s0) / 2
      for k in 0..<5 {
        let (dx, dy, _, _) = spline.derivatives(mid + half * gx[k])
        total += gw[k] * half * (dx * dx + dy * dy).squareRoot()
      }
    }
    return total
  }

  /// The derivation record for a result of `operation` from this contour.
  func derivation(_ operation: String, _ parameters: [String: JSONValue]) -> Derivation {
    var p = parameters
    p["smoothing"] = .number(smoothingLength)
    p["extension"] = .number(extensionHeight)
    return Derivation(profile: profile, operation: operation, parameters: p)
  }
}

/// Splits a contour at its run along the panel's top edge (y 0): the vertices off the edge, from the run's right end
/// round to its left end, and the run's x range. A contour that does not touch the edge is returned whole, with no
/// range.
func splitTopEdge(_ pts: [Point<PanelPixels>]) throws -> (open: [Point<PanelPixels>], top: ClosedRange<Double>?) {
  let onTop = pts.map { $0.y <= 1e-9 }
  if onTop.allSatisfy({ $0 }) { throw AtlasError(.profile, "every contour vertex lies on the panel's top edge") }
  let runStarts = pts.indices.filter { onTop[$0] && !onTop[($0 + pts.count - 1) % pts.count] }
  guard !runStarts.isEmpty else { return (pts, nil) }
  guard runStarts.count == 1 else {
    throw AtlasError(.profile, "the contour meets the panel's top edge in \(runStarts.count) separate runs")
  }
  let s = runStarts[0]
  var e = s
  while onTop[(e + 1) % pts.count] { e = (e + 1) % pts.count }
  guard e != s, pts[e].x > pts[s].x else {
    throw AtlasError(.profile, "the contour's top-edge run does not run left to right")
  }
  var open: [Point<PanelPixels>] = []
  var i = e
  while true {
    open.append(pts[i])
    if i == s { break }
    i = (i + 1) % pts.count
  }
  return (open, pts[s].x...pts[e].x)
}

// MARK: spline

/// A smoothing spline through a polyline: the polyline resampled every 0.25 px or less by arc length, smoothed by
/// penalised least squares on second differences (the discrete smoothing spline, Whittaker's smoother), then
/// interpolated by a cubic spline for continuous derivatives. A closed curve is padded by wrapping.
struct CurveSpline: Sendable {
  let h: Double
  let x: [Double]
  let y: [Double]
  let mx: [Double]
  let my: [Double]
  let pad: Int
  let count: Int
  let length: Double
  let closed: Bool

  init(_ pts: [Point<PanelPixels>], closed: Bool, smoothing: Double) {
    self.closed = closed
    var cum: [Double] = [0]
    let edges = closed ? pts.count : pts.count - 1
    for i in 0..<edges { cum.append(cum.last! + pts[i].distance(to: pts[(i + 1) % pts.count])) }
    length = cum.last!
    let n = max(4, Int((length / 0.25).rounded(.up)) + (closed ? 0 : 1))
    h = closed ? length / Double(n) : length / Double(n - 1)
    count = n
    var rx: [Double] = []
    var ry: [Double] = []
    var j = 0
    for k in 0..<n {
      let s = Double(k) * h
      while j < edges - 1, cum[j + 1] < s { j += 1 }
      let seg = cum[j + 1] - cum[j]
      let u = seg > 0 ? min(1, max(0, (s - cum[j]) / seg)) : 0
      let a = pts[j]
      let b = pts[(j + 1) % pts.count]
      rx.append(a.x + (b.x - a.x) * u)
      ry.append(a.y + (b.y - a.y) * u)
    }
    let lambda = pow(smoothing / (2 * Double.pi * h), 4)
    var padding = 0
    if closed {
      padding = min(n, max(16, Int((8 * pow(lambda, 0.25)).rounded(.up))))
      rx = Array(rx.suffix(padding)) + rx + Array(rx.prefix(padding))
      ry = Array(ry.suffix(padding)) + ry + Array(ry.prefix(padding))
    }
    pad = padding
    let zx = whittaker(rx, lambda: lambda)
    let zy = whittaker(ry, lambda: lambda)
    x = zx
    y = zy
    mx = naturalSecondDerivatives(zx, h: h)
    my = naturalSecondDerivatives(zy, h: h)
  }

  func locate(_ s: Double) -> (Int, Double) {
    var s = s
    if closed {
      s = s.truncatingRemainder(dividingBy: length)
      if s < 0 { s += length }
    } else {
      s = min(length, max(0, s))
    }
    let q = s / h + Double(pad)
    let i = min(x.count - 2, max(0, Int(q.rounded(.down))))
    return (i, (q - Double(i)) * h)
  }

  func value(_ s: Double) -> (Double, Double) {
    let (i, u) = locate(s)
    return (cubic(x, mx, i, u).0, cubic(y, my, i, u).0)
  }

  func derivatives(_ s: Double) -> (Double, Double, Double, Double) {
    let (i, u) = locate(s)
    let cx = cubic(x, mx, i, u)
    let cy = cubic(y, my, i, u)
    return (cx.1, cy.1, cx.2, cy.2)
  }

  /// Value, first, and second derivative of the cubic on interval `i` at offset `u`.
  func cubic(_ z: [Double], _ m: [Double], _ i: Int, _ u: Double) -> (Double, Double, Double) {
    let v = h - u
    let a = z[i] / h - m[i] * h / 6
    let b = z[i + 1] / h - m[i + 1] * h / 6
    let value = m[i] * v * v * v / (6 * h) + m[i + 1] * u * u * u / (6 * h) + a * v + b * u
    let first = -m[i] * v * v / (2 * h) + m[i + 1] * u * u / (2 * h) - a + b
    let second = (m[i] * v + m[i + 1] * u) / h
    return (value, first, second)
  }

  /// The smoothed nodes of the curve itself, without padding.
  var nodes: [Point<PanelPixels>] { (0..<count).map { Point(x: x[$0 + pad], y: y[$0 + pad]) } }

  func residual(_ pts: [Point<PanelPixels>]) -> SplineResidual {
    let index = Boundary(loops: [nodes], closed: closed, cell: 2)
    var sum = 0.0
    var worst = 0.0
    for p in pts {
      let d = index.nearest(p.x, p.y).distance
      sum += d * d
      worst = max(worst, d)
    }
    return SplineResidual(rms: (sum / Double(max(1, pts.count))).squareRoot(), max: worst)
  }
}

/// Penalised least squares: minimises Σ(z − y)² + λ Σ(Δ²z)², solving (I + λ DᵀD) z = y.
func whittaker(_ v: [Double], lambda: Double) -> [Double] {
  let n = v.count
  guard n >= 4, lambda > 0 else { return v }
  var diag = [Double](repeating: 6, count: n)
  diag[0] = 1
  diag[n - 1] = 1
  diag[1] = 5
  diag[n - 2] = 5
  var off1 = [Double](repeating: -4, count: n - 1)
  off1[0] = -2
  off1[n - 2] = -2
  let off2 = [Double](repeating: lambda, count: n - 2)
  return solveBanded(diag: diag.map { 1 + lambda * $0 }, off1: off1.map { lambda * $0 }, off2: off2, rhs: v)
}

/// Second derivatives of the natural cubic spline through equally spaced values.
func naturalSecondDerivatives(_ z: [Double], h: Double) -> [Double] {
  let n = z.count
  var m = [Double](repeating: 0, count: n)
  guard n >= 3 else { return m }
  // Thomas algorithm on M[i-1] + 4 M[i] + M[i+1] = 6 Δ²z[i] / h², M[0] = M[n-1] = 0
  var c = [Double](repeating: 0, count: n)
  var d = [Double](repeating: 0, count: n)
  for i in 1..<(n - 1) {
    let rhs = 6 * (z[i + 1] - 2 * z[i] + z[i - 1]) / (h * h)
    let denom = 4 - (i > 1 ? c[i - 1] : 0)
    c[i] = 1 / denom
    d[i] = (rhs - (i > 1 ? d[i - 1] : 0)) / denom
  }
  for i in stride(from: n - 2, through: 1, by: -1) { m[i] = d[i] - c[i] * m[i + 1] }
  return m
}

// MARK: segments

func findSegments(_ spline: CurveSpline, threshold: Double, minimumLength: Double) -> [ContourSegment] {
  let n = spline.count
  let h = spline.h
  var kappa: [Double] = []
  var tangents: [(Double, Double)] = []
  var points: [(Double, Double)] = []
  for i in 0..<n {
    let s = Double(i) * h
    let (dx, dy, ddx, ddy) = spline.derivatives(s)
    let speed = (dx * dx + dy * dy).squareRoot()
    kappa.append(speed > 0 ? cross(dx, dy, ddx, ddy) / (speed * speed * speed) : 0)
    tangents.append(speed > 0 ? (dx / speed, dy / speed) : (0, 0))
    points.append(spline.value(s))
  }
  let labels = kappa.map { $0 > threshold ? 1 : ($0 < -threshold ? -1 : 0) }
  // a closed curve starts at a label change, so no run straddles index 0
  var rotation = 0
  if spline.closed, let k = (0..<n).first(where: { labels[$0] != labels[($0 + n - 1) % n] }) { rotation = k }
  func at(_ i: Int) -> Int { (i + rotation) % n }

  struct Run {
    var label: Int
    var first: Int
    var last: Int
    var count: Int { last - first + 1 }
  }
  var runs: [Run] = []
  for i in 0..<n {
    let l = labels[at(i)]
    if let r = runs.last, r.label == l {
      runs[runs.count - 1].last = i
    } else {
      runs.append(Run(label: l, first: i, last: i))
    }
  }
  // absorb runs shorter than the smoothing length into the longer neighbour
  let minimum = max(2, Int((minimumLength / h).rounded(.up)))
  while runs.count > 1,
    let k = runs.indices.filter({ runs[$0].count < minimum }).min(by: { runs[$0].count < runs[$1].count })
  {
    let before = k > 0 ? runs[k - 1].count : -1
    let after = k < runs.count - 1 ? runs[k + 1].count : -1
    runs[k].label = before >= after ? runs[k - 1].label : runs[k + 1].label
    var merged: [Run] = []
    for r in runs {
      if let last = merged.last, last.label == r.label {
        merged[merged.count - 1].last = r.last
      } else {
        merged.append(r)
      }
    }
    runs = merged
  }

  let xs = points.map(\.0)
  let ys = points.map(\.1)
  let centre = (xs.min()! + xs.max()!) / 2
  let width = xs.max()! - xs.min()!
  let minY = ys.min()!
  let maxY = ys.max()!
  var found: [(kind: ContourSegment.Kind, side: String?, range: ClosedRange<Double>, mean: Double, peak: Double)] = []
  for r in runs {
    let idx = (r.first...r.last).map(at)
    let meanX = idx.reduce(0) { $0 + xs[$1] } / Double(idx.count)
    let meanY = idx.reduce(0) { $0 + ys[$1] } / Double(idx.count)
    let tx = idx.reduce(0) { $0 + abs(tangents[$1].0) }
    let ty = idx.reduce(0) { $0 + abs(tangents[$1].1) }
    let kind: ContourSegment.Kind
    switch r.label {
    case 1: kind = .corner
    case -1: kind = .shoulder
    default:
      if ty >= tx {
        kind = .side
      } else if meanY >= maxY - 0.25 * (maxY - minY) {
        kind = .bottom
      } else {
        kind = .straight
      }
    }
    let side: String? = meanX < centre - 0.15 * width ? "left" : (meanX > centre + 0.15 * width ? "right" : nil)
    let mean = idx.reduce(0) { $0 + kappa[$1] } / Double(idx.count)
    let peak = idx.map { kappa[$0] }.max { abs($0) < abs($1) }!
    let s0 = Double(r.first + rotation) * h
    let s1 = spline.closed ? Double(r.last + 1 + rotation) * h : Double(r.last) * h
    found.append((kind, side, s0...s1, mean, peak))
  }
  // names, numbered where two segments would share one
  let base = found.map { f in f.side.map { "\($0)-\(f.kind.rawValue)" } ?? f.kind.rawValue }
  var seen: [String: Int] = [:]
  return found.indices.map { i in
    var name = base[i]
    if base.filter({ $0 == name }).count > 1 {
      seen[name, default: 0] += 1
      name += "-\(seen[name]!)"
    }
    return ContourSegment(
      name: name, kind: found[i].kind, range: found[i].range, meanCurvature: found[i].mean,
      peakCurvature: found[i].peak)
  }
}
