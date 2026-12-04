// One definition of a contour's segments, shared by the sample plan, the error figures, the camera reduction, and
// design geometry. A smoothing spline runs through the contour off the panel's top edge; where its curvature exceeds
// a threshold the contour is curved (convex: a corner; concave: a shoulder), elsewhere straight (mostly vertical: a
// side; mostly horizontal and lowest: the bottom). Stretches shorter than the smoothing length join their longer
// neighbour, and a curved stretch whose net turning is under 15° counts as straight, so noise and a probe's row
// steps do not split a segment.
import Foundation

/// How far the smoothing spline sits from the contour's own vertices, in panel pixels.
public struct SplineResidual: Equatable, Sendable {
  public let rms: Double
  public let max: Double
}

/// A stretch of the contour of one character, found from the spline's curvature.
public struct CurveSegment: Equatable, Sendable {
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

    /// Corners and shoulders: the stretches the corner error figure covers.
    public var isCurved: Bool { self == .corner || self == .shoulder }
  }

  public enum Side: String, Sendable {
    case left
    case right
  }

  /// The kind, then the side for sides, corners, and shoulders, such as `corner-left`; numbered when two segments
  /// would share a name.
  public let name: String
  public let kind: Kind
  /// Left or right of the contour's centre, for sides, corners, and shoulders.
  public let side: Side?
  /// Spline parameter range. On a closed contour it can run past the length, wrapping to the start.
  public let range: ClosedRange<Double>
  /// Mean curvature, px⁻¹: positive where the cut-out is convex.
  public let meanCurvature: Double
  /// The curvature of largest magnitude in the segment, px⁻¹.
  public let peakCurvature: Double
}

/// A contour's smoothing spline and its segments.
public struct ContourCurvature: Sendable {
  /// The smoothing spline's length scale, px.
  public static let defaultSmoothing = 6.0
  /// |curvature| above which a stretch is curved, px⁻¹: a radius under about 67 px.
  public static let defaultThreshold = 0.015

  /// The x range of the contour's run along the panel's top edge, or nil when it does not touch the edge.
  public let topEdge: ClosedRange<Double>?
  /// The contour's vertices off the top edge, from the right end of the top edge round to its left end; all of them
  /// when the contour does not touch the edge.
  public let curve: [Point<PanelPixels>]
  public let smoothingLength: Double
  public let threshold: Double
  public let residual: SplineResidual
  public let segments: [CurveSegment]
  /// Per vertex of the contour given: its segment, nil on the top edge.
  public let vertexSegments: [CurveSegment?]
  let spline: CurveSpline

  /// Whether the spline is periodic: the contour does not touch the panel's top edge.
  public var isClosed: Bool { topEdge == nil }
  /// The spline's parameter range: the arc length of the contour's own polyline off the top edge.
  public var length: Double { spline.length }

  /// - Parameters:
  ///   - polygon: a closed contour, clockwise on the panel.
  ///   - topTolerance: vertices with y at most this are on the panel's top edge.
  public init(
    _ polygon: [Point<PanelPixels>], smoothing: Double = defaultSmoothing, threshold: Double = defaultThreshold,
    topTolerance: Double = 1e-9
  ) throws {
    guard polygon.count >= 4 else { throw NotchedError(.profile, "the contour has fewer than four vertices") }
    guard smoothing > 0, threshold > 0 else { throw NotchedError(.usage, "smoothing and threshold must be positive") }
    smoothingLength = smoothing
    self.threshold = threshold
    let split = try splitAtTopEdge(polygon, tolerance: topTolerance)
    topEdge = split.top
    curve = split.open
    spline = CurveSpline(curve, closed: split.top == nil, smoothing: smoothing)
    residual = spline.residual(curve)
    let segs = findSegments(spline, threshold: threshold, minimumLength: smoothing)
    segments = segs
    // each vertex off the edge sits at its arc length along the curve
    var bySegment = [CurveSegment?](repeating: nil, count: polygon.count)
    var s = 0.0
    let length = spline.length
    for (k, i) in split.indices.enumerated() {
      if k > 0 { s += polygon[i].distance(to: polygon[split.indices[k - 1]]) }
      bySegment[i] = segmentAt(segs, s, length: length, closed: split.top == nil)
    }
    vertexSegments = bySegment
  }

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
    return speed > 0 ? (dx * ddy - dy * ddx) / (speed * speed * speed) : 0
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
}

/// Whether each vertex of a closed contour lies on a curved segment (a corner or a shoulder) by ContourCurvature's
/// definition; vertices on the panel's top edge, within `topTolerance`, do not. All false when the contour is too
/// short to segment.
public func curvedVertices(_ polygon: [Point<PanelPixels>], topTolerance: Double = 0.05) -> [Bool] {
  guard let shape = try? ContourCurvature(polygon, topTolerance: topTolerance) else {
    return polygon.map { _ in false }
  }
  return shape.vertexSegments.map { $0?.kind.isCurved ?? false }
}

func segmentAt(_ segments: [CurveSegment], _ s: Double, length: Double, closed: Bool) -> CurveSegment? {
  func gap(_ g: CurveSegment) -> Double {
    var best = Double.infinity
    for shift in closed ? [-length, 0, length] : [0] {
      let q = s + shift
      best = min(
        best, q < g.range.lowerBound ? g.range.lowerBound - q : (q > g.range.upperBound ? q - g.range.upperBound : 0))
    }
    return best
  }
  return segments.min { gap($0) < gap($1) }
}

/// How far from the panel's top edge, px, a vertex of a notch's contour or of a plan's stations still counts as on it.
let topEdgeTolerance = 0.05

/// Whether any vertex lies on the panel's top edge, within `topEdgeTolerance`: a notch's contour does, a hole's does
/// not. The sample plan and the reduction both tell the two apart by it.
func meetsTopEdge(_ pts: [Point<PanelPixels>]) -> Bool { pts.contains { $0.y <= topEdgeTolerance } }

/// Splits a contour at its run along the panel's top edge (y at most `tolerance`): the vertices off the edge, from the
/// run's right end round to its left end, their indices in `pts`, and the run's x range. A contour that does not
/// touch the edge is returned whole, with no range.
public func splitAtTopEdge(_ pts: [Point<PanelPixels>], tolerance: Double = 1e-9) throws -> (
  open: [Point<PanelPixels>], indices: [Int], top: ClosedRange<Double>?
) {
  let onTop = pts.map { $0.y <= tolerance }
  if onTop.allSatisfy({ $0 }) { throw NotchedError(.profile, "every contour vertex lies on the panel's top edge") }
  let runStarts = pts.indices.filter { onTop[$0] && !onTop[($0 + pts.count - 1) % pts.count] }
  guard !runStarts.isEmpty else { return (pts, Array(pts.indices), nil) }
  guard runStarts.count == 1 else {
    throw NotchedError(.profile, "the contour meets the panel's top edge in \(runStarts.count) separate runs")
  }
  let s = runStarts[0]
  var e = s
  while onTop[(e + 1) % pts.count] { e = (e + 1) % pts.count }
  guard e != s, pts[e].x > pts[s].x else {
    throw NotchedError(.profile, "the contour's top-edge run does not run left to right")
  }
  var open: [Point<PanelPixels>] = []
  var indices: [Int] = []
  var i = e
  while true {
    open.append(pts[i])
    indices.append(i)
    if i == s { break }
    i = (i + 1) % pts.count
  }
  return (open, indices, pts[s].x...pts[e].x)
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

  /// Distances from the curve's own vertices to the smoothed nodes' polyline: each vertex searched over the nodes
  /// within 10 px of arc of where it sits along the curve.
  func residual(_ pts: [Point<PanelPixels>]) -> SplineResidual {
    let nodes = self.nodes
    let n = nodes.count
    let window = Int((10 / h).rounded(.up))
    var sum = 0.0
    var worst = 0.0
    var s = 0.0
    for (k, p) in pts.enumerated() {
      if k > 0 { s += p.distance(to: pts[k - 1]) }
      let c = Int((s / h).rounded())
      var best = Double.infinity
      for j in (c - window)...(c + window) {
        let segs = closed ? [((j % n) + n) % n] : (j >= 0 && j < n - 1 ? [j] : [])
        for a in segs {
          let b = (a + 1) % n
          let d = nodes[b] - nodes[a]
          let l2 = d.dx * d.dx + d.dy * d.dy
          let t = l2 > 0 ? max(0, min(1, (p - nodes[a]).dot(d) / l2)) : 0
          best = min(best, p.distance(to: nodes[a] + d * t))
        }
      }
      if !best.isFinite { best = nodes.map { p.distance(to: $0) }.min() ?? 0 }
      sum += best * best
      worst = max(worst, best)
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

/// The smallest net turning a curved segment makes, radians: 15°.
public let minimumSegmentTurn = Double.pi / 12

func findSegments(
  _ spline: CurveSpline, threshold: Double, minimumLength: Double, minimumTurn: Double = minimumSegmentTurn
) -> [CurveSegment] {
  let n = spline.count
  let h = spline.h
  var kappa: [Double] = []
  var tangents: [(Double, Double)] = []
  var points: [(Double, Double)] = []
  for i in 0..<n {
    let s = Double(i) * h
    let (dx, dy, ddx, ddy) = spline.derivatives(s)
    let speed = (dx * dx + dy * dy).squareRoot()
    kappa.append(speed > 0 ? (dx * ddy - dy * ddx) / (speed * speed * speed) : 0)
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
  // a curved stretch must turn the outline: one whose curvature integrates to less than `minimumTurn` (a bump that
  // goes out and comes back, such as a probe's row step) is straight; otherwise its kind follows its net turning
  var changed = true
  while changed {
    changed = false
    for k in runs.indices where runs[k].label != 0 {
      let turning = (runs[k].first...runs[k].last).reduce(0) { $0 + kappa[at($1)] } * h
      let label = abs(turning) < minimumTurn ? 0 : (turning > 0 ? 1 : -1)
      if label != runs[k].label {
        runs[k].label = label
        changed = true
      }
    }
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
  let minY = ys.min()!
  let maxY = ys.max()!
  var found:
    [(kind: CurveSegment.Kind, side: CurveSegment.Side?, range: ClosedRange<Double>, mean: Double, peak: Double)] =
      []
  for r in runs {
    let idx = (r.first...r.last).map(at)
    let meanX = idx.reduce(0) { $0 + xs[$1] } / Double(idx.count)
    let meanY = idx.reduce(0) { $0 + ys[$1] } / Double(idx.count)
    let tx = idx.reduce(0) { $0 + abs(tangents[$1].0) }
    let ty = idx.reduce(0) { $0 + abs(tangents[$1].1) }
    let kind: CurveSegment.Kind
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
    let side: CurveSegment.Side? =
      kind == .bottom || kind == .straight ? nil : (meanX < centre ? .left : .right)
    let mean = idx.reduce(0) { $0 + kappa[$1] } / Double(idx.count)
    let peak = idx.map { kappa[$0] }.max { abs($0) < abs($1) }!
    let s0 = Double(r.first + rotation) * h
    let s1 = spline.closed ? Double(r.last + 1 + rotation) * h : Double(r.last) * h
    found.append((kind, side, s0...s1, mean, peak))
  }
  // names, numbered where two segments would share one
  let base = found.map { f in f.side.map { "\(f.kind.rawValue)-\($0.rawValue)" } ?? f.kind.rawValue }
  var seen: [String: Int] = [:]
  return found.indices.map { i in
    var name = base[i]
    if base.filter({ $0 == name }).count > 1 {
      seen[name, default: 0] += 1
      name += "-\(seen[name]!)"
    }
    return CurveSegment(
      name: name, kind: found[i].kind, side: found[i].side, range: found[i].range, meanCurvature: found[i].mean,
      peakCurvature: found[i].peak)
  }
}
