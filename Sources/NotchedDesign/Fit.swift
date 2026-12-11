// Fits of simple models to a contour: a superellipse-cornered outline, a two-radius outline, and cubic Bézier
// curves. Each reports how far it departs from the contour. A fit describes the contour; it never replaces it, and
// nothing in the library derives geometry from a fit.
import Foundation
import NotchedCore

/// A rectangle hanging from the panel's top edge, its lower corners superellipses and its upper corners flared into
/// the top edge along concave quarter circles.
public struct NotchModel: Equatable, Sendable {
  public var left: Double
  public var right: Double
  public var depth: Double
  /// Lower corner radius, px.
  public var cornerRadius: Double
  /// Lower corner superellipse exponent: 2 is a circle; larger is squarer.
  public var exponent: Double
  /// Shoulder radius, px; 0 for a square join with the top edge.
  public var shoulderRadius: Double

  public init(
    left: Double, right: Double, depth: Double, cornerRadius: Double, exponent: Double = 2, shoulderRadius: Double = 0
  ) {
    self.left = left
    self.right = right
    self.depth = depth
    self.cornerRadius = cornerRadius
    self.exponent = exponent
    self.shoulderRadius = shoulderRadius
  }

  /// The model as a closed contour, vertices at most 0.25 px apart.
  public var outline: Loop<PanelPixels> {
    notchOutline(
      x: left, width: right - left, height: depth, radius: cornerRadius, exponent: exponent, shoulder: shoulderRadius)
  }

  var valid: Bool {
    let w = right - left
    return w > 0 && depth > 0 && cornerRadius >= 0.5 && cornerRadius <= min(w / 2, depth - shoulderRadius)
      && exponent >= 1.2 && exponent <= 10 && shoulderRadius >= 0 && shoulderRadius <= depth / 2
      && left - shoulderRadius >= 0
  }

  var json: JSONValue {
    .object([
      "left": .number(left), "right": .number(right), "depth": .number(depth), "cornerRadius": .number(cornerRadius),
      "exponent": .number(exponent), "shoulderRadius": .number(shoulderRadius),
    ])
  }
}

/// A model fitted to a contour.
public struct ModelFit: Sendable {
  public enum Kind: String, Sendable, CaseIterable {
    /// Superellipse lower corners: the exponent is fitted.
    case superellipse
    /// Circular lower corners and circular shoulders: two radii.
    case twoRadius = "two-radius"
  }

  public let kind: Kind
  public let model: NotchModel
  /// The symmetric Hausdorff distance between the model and the contour, top edges left out, px.
  public let maxDeviation: Double
  /// Root mean square distance from the contour's vertices to the model, px.
  public let rms: Double
  public let status: ProfileStatus
  public let derivation: Derivation
}

/// A circle or stadium fitted to a closed contour inside the panel.
public struct HoleModelFit: Sendable {
  public enum Kind: String, Sendable, CaseIterable {
    /// A circle: centre and radius.
    case circle
    /// Two semicircles joined by straight sides: centre, half-length, radius and angle. A stadium whose fitted
    /// half-length is under `HoleModel.outlineTolerance` is a circle, and `model` says so with `.circle`.
    case stadium
  }

  public let kind: Kind
  public let model: HoleModel
  /// The symmetric Hausdorff distance between the model's outline and the contour, px.
  public let maxDeviation: Double
  /// Root mean square distance from the contour's vertices to the model, px.
  public let rms: Double
  public let status: ProfileStatus
  public let derivation: Derivation
}

extension HoleModel {
  var json: JSONValue {
    switch self {
    case .circle(let c, let r):
      .object(["centre": numbers(c), "radius": .number(r)])
    case .stadium(let c, let l, let r, let angle):
      .object([
        "centre": numbers(c), "halfLength": .number(l), "radius": .number(r), "angle": .number(angle),
      ])
    }
  }
}

/// A cubic Bézier curve.
public struct CubicBezier<Space: CoordinateSpace>: Equatable, Sendable {
  public var p0: Point<Space>
  public var c1: Point<Space>
  public var c2: Point<Space>
  public var p3: Point<Space>

  public func point(at t: Double) -> Point<Space> {
    let s = 1 - t
    let a = s * s * s
    let b = 3 * s * s * t
    let c = 3 * s * t * t
    let d = t * t * t
    return Point(x: a * p0.x + b * c1.x + c * c2.x + d * p3.x, y: a * p0.y + b * c1.y + c * c2.y + d * p3.y)
  }
}

/// Cubic Béziers through the contour off the top edge, joined with matching tangents.
public struct BezierFit: Sendable {
  public let curves: [CubicBezier<PanelPixels>]
  public let tolerance: Double
  /// The symmetric Hausdorff distance between the curves and the contour, px.
  public let maxDeviation: Double
  public let status: ProfileStatus
  public let derivation: Derivation

  /// The curves, closed along the panel's top edge (or back to the start on a closed contour).
  public var path: DesignPath<PanelPixels> {
    guard let first = curves.first else { return DesignPath(elements: []) }
    var e: [DesignPath<PanelPixels>.Element] = [.move(first.p0)]
    for c in curves { e.append(.cubic(c.c1, c.c2, c.p3)) }
    e.append(.close)
    return DesignPath(elements: e)
  }
}

extension NotchContour {
  /// The superellipse model closest to the contour by least squares, or the two-radius model (exponent fixed at 2).
  ///
  /// - Throws: a `profile` error when the contour does not meet the top edge, or the profile's cut-out is a hole, which
  ///   has its own models (`fitHole`).
  public func fitModel(_ kind: ModelFit.Kind) throws -> ModelFit {
    guard let top = topEdge else { throw NotchedError(.profile, "the model needs a contour that meets the top edge") }
    guard profile.resolvedCutout.kind != .hole else {
      throw NotchedError(.profile, "the model needs a notch; a hole's contour has its own models")
    }
    let corners = segments.filter { $0.kind == .corner }
    let shoulders = segments.filter { $0.kind == .shoulder }
    let sides = segments.filter { $0.kind == .side }
    let d = depth
    var left = curve.filter { $0.y > d * 0.3 && $0.y < d * 0.6 }.map(\.x).min() ?? top.lowerBound
    var right = curve.filter { $0.y > d * 0.3 && $0.y < d * 0.6 }.map(\.x).max() ?? top.upperBound
    if sides.count == 2 {
      left = point(at: (sides[1].range.lowerBound + sides[1].range.upperBound) / 2).x
      right = point(at: (sides[0].range.lowerBound + sides[0].range.upperBound) / 2).x
      if left > right { swap(&left, &right) }
    }
    let r0 =
      corners.isEmpty
      ? min(d / 4, (right - left) / 4)
      : corners.map { 1 / max($0.meanCurvature, 1e-3) }.reduce(0, +) / Double(corners.count)
    let s0 =
      shoulders.isEmpty ? 0 : shoulders.map { 1 / max(-$0.meanCurvature, 1e-3) }.reduce(0, +) / Double(shoulders.count)
    let data = curve
    func model(_ v: [Double]) -> NotchModel {
      NotchModel(
        left: v[0], right: v[1], depth: v[2], cornerRadius: v[3], exponent: kind == .superellipse ? v[4] : 2,
        shoulderRadius: max(0, kind == .superellipse ? v[5] : v[4]))
    }
    func cost(_ v: [Double]) -> Double {
      let m = model(v)
      guard m.valid else { return .infinity }
      let open = (try? splitAtTopEdge(m.outline).open) ?? []
      guard open.count >= 2 else { return .infinity }
      let index = Boundary(loops: [open], closed: false, cell: 2)
      var sum = 0.0
      for p in data {
        let n = index.nearest(p.x, p.y).distance
        sum += n * n
      }
      return sum / Double(data.count)
    }
    let starts: [[Double]]
    let steps: [Double]
    switch kind {
    case .superellipse:
      starts = [[left, right, d, min(r0, d * 0.9), 2, s0], [left, right, d, min(r0, d * 0.9), 4, s0]]
      steps = [0.5, 0.5, 0.5, 1, 0.3, 0.5]
    case .twoRadius:
      starts = [[left, right, d, min(r0, d * 0.9), s0]]
      steps = [0.5, 0.5, 0.5, 1, 0.5]
    }
    var best: (v: [Double], f: Double)?
    for s in starts {
      var r = nelderMead(cost, start: s, steps: steps)
      r = nelderMead(cost, start: r.v, steps: steps.map { $0 / 10 })
      if best == nil || r.f < best!.f { best = r }
    }
    guard let fit = best, fit.f.isFinite else {
      throw NotchedError(.profile, "no \(kind.rawValue) model fits this contour")
    }
    let m = model(fit.v)
    let open = try splitAtTopEdge(m.outline).open
    return ModelFit(
      kind: kind, model: m, maxDeviation: hausdorff([open], [curve], closed: false), rms: fit.f.squareRoot(),
      status: status, derivation: derivation("fit-\(kind.rawValue)/1", ["model": m.json]))
  }

  /// The circle, or the stadium, closest to the contour's vertices by least squares of the distance to the model.
  ///
  /// The circle starts from the vertices' mean and their mean distance to it. The stadium starts from the contour's
  /// area centroid and principal axis. Simplex search refines both.
  ///
  /// A hole that touches the panel's top edge (attachment `top-edge`) is fitted on its whole contour, the run along
  /// the edge included.
  ///
  /// - Throws: a `profile` error when the contour meets the panel's top edge and the profile's cut-out is not a hole,
  ///   or when no model fits.
  public func fitHole(_ kind: HoleModelFit.Kind) throws -> HoleModelFit {
    guard isClosed || profile.resolvedCutout.kind == .hole else {
      throw NotchedError(.profile, "a hole model needs a closed contour that does not meet the top edge")
    }
    let data = isClosed ? curve : profile.polygon
    let n = Double(data.count)
    let mx = data.reduce(0) { $0 + $1.x } / n
    let my = data.reduce(0) { $0 + $1.y } / n
    let circleStart = [mx, my, data.reduce(0) { $0 + hypot($1.x - mx, $1.y - my) } / n]
    func model(_ v: [Double]) -> HoleModel {
      switch kind {
      case .circle: .circle(centre: Point(x: v[0], y: v[1]), radius: v[2])
      case .stadium: .stadium(centre: Point(x: v[0], y: v[1]), halfLength: abs(v[2]), radius: v[3], angle: v[4])
      }
    }
    func cost(_ v: [Double]) -> Double {
      guard v.allSatisfy(\.isFinite), v[kind == .circle ? 2 : 3] > 0.5 else { return .infinity }
      let m = model(v)
      var sum = 0.0
      for p in data {
        let d = m.distance(to: p)
        sum += d * d
      }
      return sum / n
    }
    let start: [Double]
    let steps: [Double]
    switch kind {
    case .circle:
      start = circleStart
      steps = [0.5, 0.5, 0.5]
    case .stadium:
      start = stadiumStart(data, centre: areaCentroid(data) ?? Point(x: mx, y: my))
      steps = [0.5, 0.5, 0.5, 0.5, 0.02]
    }
    let best = nelderMead(cost, start: start, steps: steps)
    guard best.f.isFinite else { throw NotchedError(.profile, "no \(kind.rawValue) model fits this contour") }
    var fitted = model(best.v)
    if case .stadium(let c, let l, let r, let angle) = fitted {
      if l < HoleModel.outlineTolerance {
        fitted = .circle(centre: c, radius: r)
      } else {
        // the stadium looks the same turned half a revolution: report the angle in (-pi/2, pi/2]
        let turned = angle - ((angle - Double.pi / 2) / Double.pi).rounded(.up) * Double.pi
        fitted = .stadium(centre: c, halfLength: l, radius: r, angle: turned)
      }
    }
    let outline = try fitted.outline()
    return HoleModelFit(
      kind: kind, model: fitted, maxDeviation: hausdorff([outline], [data], closed: true), rms: best.f.squareRoot(),
      status: status, derivation: derivation("fit-\(kind.rawValue)/1", ["model": fitted.json]))
  }

  /// Cubic Béziers within `tolerance` px of the contour's vertices (Schneider's method), split at segment boundaries
  /// with the spline's tangents there, so the curves join smoothly.
  public func fitBezier(tolerance: Double = 0.05) throws -> BezierFit {
    guard tolerance > 0 else { throw NotchedError(.usage, "tolerance must be positive") }
    let pts = isClosed ? curve + [curve[0]] : curve
    var cum: [Double] = [0]
    for i in 1..<pts.count { cum.append(cum[i - 1] + pts[i].distance(to: pts[i - 1])) }
    // breaks at segment boundaries, by nearest vertex
    var breaks = Set([0, pts.count - 1])
    for seg in segments {
      for s in [seg.range.lowerBound, seg.range.upperBound] {
        let q = isClosed ? s.truncatingRemainder(dividingBy: length) : s
        if let i = cum.indices.min(by: { abs(cum[$0] - q) < abs(cum[$1] - q) }), i > 0, i < pts.count - 1 {
          breaks.insert(i)
        }
      }
    }
    let order = breaks.sorted()
    func tangentAt(_ i: Int) -> (Double, Double) {
      let t = tangent(at: cum[i])
      return (t.dx, t.dy)
    }
    var curves: [CubicBezier<PanelPixels>] = []
    let xy = pts.map { ($0.x, $0.y) }
    for k in 0..<(order.count - 1) {
      let a = order[k]
      let b = order[k + 1]
      let t1 = tangentAt(a)
      let t2 = tangentAt(b)
      fitCubic(xy, a, b, t1, (-t2.0, -t2.1), tolerance * tolerance, tangentAt, &curves)
    }
    // the true deviation, both ways
    var samples: [Point<PanelPixels>] = []
    for c in curves {
      for j in 0..<64 { samples.append(c.point(at: Double(j) / 64)) }
    }
    if let last = curves.last { samples.append(last.p3) }
    let dev = hausdorff([samples], [pts], closed: false)
    return BezierFit(
      curves: curves, tolerance: tolerance, maxDeviation: dev, status: status,
      derivation: derivation("fit-bezier/1", ["tolerance": .number(tolerance)]))
  }
}

/// The area centroid of a closed polygon, nil when its area is 0.
private func areaCentroid(_ p: [Point<PanelPixels>]) -> Point<PanelPixels>? {
  var a = 0.0
  var cx = 0.0
  var cy = 0.0
  for i in p.indices {
    let q = p[i]
    let r = p[(i + 1) % p.count]
    let w = q.x * r.y - r.x * q.y
    a += w
    cx += (q.x + r.x) * w
    cy += (q.y + r.y) * w
  }
  guard abs(a) > 1e-12 else { return nil }
  return Point(x: cx / (3 * a), y: cy / (3 * a))
}

/// A stadium's starting values (centre x, y, half-length, radius, angle): the principal axis of the vertices'
/// scatter about `centre`, the half width across it as the radius, and what the half extent along it has beyond the
/// radius as the half-length.
private func stadiumStart(_ p: [Point<PanelPixels>], centre c: Point<PanelPixels>) -> [Double] {
  var sxx = 0.0
  var sxy = 0.0
  var syy = 0.0
  for q in p {
    let dx = q.x - c.x
    let dy = q.y - c.y
    sxx += dx * dx
    sxy += dx * dy
    syy += dy * dy
  }
  let angle = 0.5 * atan2(2 * sxy, sxx - syy)
  var along = 0.0
  var across = 0.0
  for q in p {
    let dx = q.x - c.x
    let dy = q.y - c.y
    along = max(along, abs(dx * cos(angle) + dy * sin(angle)))
    across = max(across, abs(-dx * sin(angle) + dy * cos(angle)))
  }
  return [c.x, c.y, max(0, along - across), across, angle]
}

/// Fits points first...last with cubics, appending them to `out`. `t1` points forwards from the first point, `t2`
/// backwards from the last; `tangentAt` gives the forward tangent at a split.
func fitCubic(
  _ d: [(Double, Double)], _ first: Int, _ last: Int, _ t1: (Double, Double), _ t2: (Double, Double),
  _ error2: Double, _ tangentAt: (Int) -> (Double, Double), _ out: inout [CubicBezier<PanelPixels>]
) {
  func pt(_ p: (Double, Double)) -> Point<PanelPixels> { Point(x: p.0, y: p.1) }
  let p0 = d[first]
  let p3 = d[last]
  let dist = hypot(p3.0 - p0.0, p3.1 - p0.1)
  if last - first == 1 {
    let a = dist / 3
    out.append(
      CubicBezier(
        p0: pt(p0), c1: pt((p0.0 + t1.0 * a, p0.1 + t1.1 * a)), c2: pt((p3.0 + t2.0 * a, p3.1 + t2.1 * a)), p3: pt(p3)))
    return
  }
  // chord-length parameters
  var u: [Double] = [0]
  for i in (first + 1)...last { u.append(u.last! + hypot(d[i].0 - d[i - 1].0, d[i].1 - d[i - 1].1)) }
  let total = u.last!
  u = u.map { $0 / total }
  func generate(_ u: [Double]) -> ((Double, Double), (Double, Double)) {
    var c00 = 0.0
    var c01 = 0.0
    var c11 = 0.0
    var x0 = 0.0
    var x1 = 0.0
    for (k, t) in u.enumerated() {
      let s = 1 - t
      let b0 = s * s * s
      let b1 = 3 * s * s * t
      let b2 = 3 * s * t * t
      let b3 = t * t * t
      let a1 = (t1.0 * b1, t1.1 * b1)
      let a2 = (t2.0 * b2, t2.1 * b2)
      c00 += a1.0 * a1.0 + a1.1 * a1.1
      c01 += a1.0 * a2.0 + a1.1 * a2.1
      c11 += a2.0 * a2.0 + a2.1 * a2.1
      let p = d[first + k]
      let tx = p.0 - (p0.0 * (b0 + b1) + p3.0 * (b2 + b3))
      let ty = p.1 - (p0.1 * (b0 + b1) + p3.1 * (b2 + b3))
      x0 += a1.0 * tx + a1.1 * ty
      x1 += a2.0 * tx + a2.1 * ty
    }
    let det = c00 * c11 - c01 * c01
    var alpha1 = det != 0 ? (x0 * c11 - c01 * x1) / det : 0
    var alpha2 = det != 0 ? (c00 * x1 - x0 * c01) / det : 0
    // short, nearly straight pieces make the system ill-conditioned: handles longer than the chord are refused
    let eps = 1e-6 * dist
    if !(alpha1 >= eps && alpha2 >= eps && alpha1 <= dist && alpha2 <= dist) {
      alpha1 = dist / 3
      alpha2 = dist / 3
    }
    return ((p0.0 + t1.0 * alpha1, p0.1 + t1.1 * alpha1), (p3.0 + t2.0 * alpha2, p3.1 + t2.1 * alpha2))
  }
  func bez(_ t: Double, _ c1: (Double, Double), _ c2: (Double, Double)) -> (Double, Double) {
    let s = 1 - t
    return (
      s * s * s * p0.0 + 3 * s * s * t * c1.0 + 3 * s * t * t * c2.0 + t * t * t * p3.0,
      s * s * s * p0.1 + 3 * s * s * t * c1.1 + 3 * s * t * t * c2.1 + t * t * t * p3.1
    )
  }
  func maxError(_ u: [Double], _ c: ((Double, Double), (Double, Double))) -> (Double, Int) {
    var worst = 0.0
    var at = (first + last) / 2
    for i in (first + 1)..<last {
      let q = bez(u[i - first], c.0, c.1)
      let e = (q.0 - d[i].0) * (q.0 - d[i].0) + (q.1 - d[i].1) * (q.1 - d[i].1)
      if e >= worst {
        worst = e
        at = i
      }
    }
    return (worst, at)
  }
  /// One Newton step towards each point's closest parameter.
  func reparameterise(_ u: [Double], _ c: ((Double, Double), (Double, Double))) -> [Double] {
    let (c1, c2) = c
    let q1 = [
      (3 * (c1.0 - p0.0), 3 * (c1.1 - p0.1)), (3 * (c2.0 - c1.0), 3 * (c2.1 - c1.1)),
      (3 * (p3.0 - c2.0), 3 * (p3.1 - c2.1)),
    ]
    let q2 = [(2 * (q1[1].0 - q1[0].0), 2 * (q1[1].1 - q1[0].1)), (2 * (q1[2].0 - q1[1].0), 2 * (q1[2].1 - q1[1].1))]
    return u.enumerated().map { k, t in
      let p = d[first + k]
      let q = bez(t, c1, c2)
      let s = 1 - t
      let d1 = (
        s * s * q1[0].0 + 2 * s * t * q1[1].0 + t * t * q1[2].0, s * s * q1[0].1 + 2 * s * t * q1[1].1 + t * t * q1[2].1
      )
      let d2 = (s * q2[0].0 + t * q2[1].0, s * q2[0].1 + t * q2[1].1)
      let num = (q.0 - p.0) * d1.0 + (q.1 - p.1) * d1.1
      let den = d1.0 * d1.0 + d1.1 * d1.1 + (q.0 - p.0) * d2.0 + (q.1 - p.1) * d2.1
      guard den != 0 else { return t }
      return min(1, max(0, t - num / den))
    }
  }
  var c = generate(u)
  var (err, split) = maxError(u, c)
  if err < error2 {
    out.append(CubicBezier(p0: pt(p0), c1: pt(c.0), c2: pt(c.1), p3: pt(p3)))
    return
  }
  if err < error2 * 16 {
    for _ in 0..<20 {
      u = reparameterise(u, c)
      c = generate(u)
      (err, split) = maxError(u, c)
      if err < error2 {
        out.append(CubicBezier(p0: pt(p0), c1: pt(c.0), c2: pt(c.1), p3: pt(p3)))
        return
      }
    }
  }
  split = min(last - 1, max(first + 1, split))
  let tc = tangentAt(split)
  fitCubic(d, first, split, t1, (-tc.0, -tc.1), error2, tangentAt, &out)
  fitCubic(d, split, last, tc, t2, error2, tangentAt, &out)
}

/// Nelder–Mead simplex minimisation.
func nelderMead(_ f: ([Double]) -> Double, start: [Double], steps: [Double], iterations: Int = 3000)
  -> (v: [Double], f: Double)
{
  let n = start.count
  var simplex = [start]
  for i in 0..<n {
    var v = start
    v[i] += steps[i]
    simplex.append(v)
  }
  var values = simplex.map(f)
  for _ in 0..<iterations {
    let order = values.indices.sorted { values[$0] < values[$1] }
    simplex = order.map { simplex[$0] }
    values = order.map { values[$0] }
    if abs(values[n] - values[0]) <= 1e-14 * max(1, abs(values[0])) { break }
    var centroid = [Double](repeating: 0, count: n)
    for v in simplex.dropLast() { for i in 0..<n { centroid[i] += v[i] / Double(n) } }
    func along(_ t: Double) -> [Double] { (0..<n).map { centroid[$0] + t * (simplex[n][$0] - centroid[$0]) } }
    let r = along(-1)
    let fr = f(r)
    if fr < values[0] {
      let e = along(-2)
      let fe = f(e)
      if fe < fr {
        simplex[n] = e
        values[n] = fe
      } else {
        simplex[n] = r
        values[n] = fr
      }
    } else if fr < values[n - 1] {
      simplex[n] = r
      values[n] = fr
    } else {
      let c = fr < values[n] ? along(-0.5) : along(0.5)
      let fc = f(c)
      if fc < min(fr, values[n]) {
        simplex[n] = c
        values[n] = fc
      } else {
        for k in 1...n {
          simplex[k] = (0..<n).map { simplex[0][$0] + 0.5 * (simplex[k][$0] - simplex[0][$0]) }
          values[k] = f(simplex[k])
        }
      }
    }
  }
  let best = values.indices.min { values[$0] < values[$1] }!
  return (simplex[best], values[best])
}
