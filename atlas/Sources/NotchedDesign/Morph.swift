// Morph families: several closed shapes resampled to the same number of points, with matching features at matching
// indices, so interpolating point by point moves each feature to its counterpart.
//
// Anchors are support points: for each of `anchors` directions, starting straight up and turning the same way as the
// loops run, the point of each shape furthest in that direction (the middle of a flat run when several tie). The
// points between consecutive anchors are spread evenly by arc length, the same number in every shape.
import Foundation
import NotchedCore

public struct MorphFamily<Space: CoordinateSpace>: Sendable {
  /// The shapes, resampled: each has the same number of points, and anchor k at `anchorIndices[k]` in every one.
  public let shapes: [Loop<Space>]
  public let anchorIndices: [Int]
  /// The largest distance between a source shape and its resampled form (symmetric Hausdorff).
  public let maxDeviation: Double

  /// - Parameters:
  ///   - sources: closed loops of positive area, in the order the family runs.
  ///   - count: points per shape.
  ///   - anchors: support directions, at least 3.
  public init(_ sources: [Loop<Space>], count: Int, anchors: Int = 8) throws {
    guard sources.count >= 1, count >= 3 * anchors, anchors >= 3 else {
      throw NotchedError(
        .usage, "a morph family needs one or more shapes, three or more anchors, and three points per anchor")
    }
    for s in sources where s.count < 3 || signedArea(s) <= 0 {
      throw NotchedError(.usage, "each shape must be one closed loop of positive area")
    }
    // anchor positions by arc length, per shape
    var positions: [[Double]] = []
    var cumulative: [[Double]] = []
    for s in sources {
      var cum: [Double] = [0]
      for i in s.indices { cum.append(cum.last! + s[i].distance(to: s[(i + 1) % s.count])) }
      cumulative.append(cum)
      let total = cum.last!
      var pos: [Double] = []
      for k in 0..<anchors {
        let phi = -Double.pi / 2 + 2 * Double.pi * Double(k) / Double(anchors)
        pos.append(supportPosition(s, cum, dx: cos(phi), dy: sin(phi)))
      }
      // unwrap so the anchors increase from the first
      var unwrapped = [pos[0]]
      for p in pos.dropFirst() {
        var q = p
        while q < unwrapped.last! - 1e-9 { q += total }
        unwrapped.append(q)
      }
      guard unwrapped.last! < pos[0] + total + 1e-9 else {
        throw NotchedError(.usage, "a shape's support points are out of order; it is too far from convex to anchor")
      }
      positions.append(unwrapped)
    }
    // points per arc: the arc's mean share of each shape's length
    var share = [Double](repeating: 0, count: anchors)
    for (s, pos) in positions.enumerated() {
      let total = cumulative[s].last!
      for k in 0..<anchors {
        let end = k + 1 < anchors ? pos[k + 1] : pos[0] + total
        share[k] += (end - pos[k]) / total / Double(sources.count)
      }
    }
    var per = share.map { max(1, Int((Double(count) * $0).rounded())) }
    while per.reduce(0, +) > count, let k = per.indices.max(by: { per[$0] < per[$1] }) { per[k] -= 1 }
    while per.reduce(0, +) < count,
      let k = per.indices.max(by: {
        share[$0] - Double(per[$0]) / Double(count) < share[$1] - Double(per[$1]) / Double(count)
      })
    {
      per[k] += 1
    }
    var indices: [Int] = []
    var acc = 0
    for k in 0..<anchors {
      indices.append(acc)
      acc += per[k]
    }
    anchorIndices = indices
    var out: [Loop<Space>] = []
    for (s, src) in sources.enumerated() {
      let cum = cumulative[s]
      let total = cum.last!
      let pos = positions[s]
      var loop: [Point<Space>] = []
      for k in 0..<anchors {
        let a = pos[k]
        let b = k + 1 < anchors ? pos[k + 1] : pos[0] + total
        for j in 0..<per[k] { loop.append(pointAt(src, cum, a + (b - a) * Double(j) / Double(per[k]))) }
      }
      out.append(loop)
    }
    shapes = out
    maxDeviation = zip(sources, out).map { hausdorff([$0.0], [$0.1]) }.max() ?? 0
  }

  /// The shape at `t`, from 0 (the first) to `shapes.count − 1` (the last), interpolated point by point.
  public func shape(at t: Double) -> Loop<Space> {
    let tt = min(Double(shapes.count - 1), max(0, t))
    let i = min(shapes.count - 2, Int(tt.rounded(.down)))
    guard shapes.count > 1, i >= 0 else { return shapes[0] }
    let u = tt - Double(i)
    return zip(shapes[i], shapes[i + 1]).map { Point(x: $0.x + ($1.x - $0.x) * u, y: $0.y + ($1.y - $0.y) * u) }
  }
}

/// The arc-length position of the loop's support point in direction (dx, dy): the middle of the longest run of
/// vertices within 1e-6 px of the furthest.
func supportPosition<S>(_ s: [Point<S>], _ cum: [Double], dx: Double, dy: Double) -> Double {
  let dots = s.map { $0.x * dx + $0.y * dy }
  let top = dots.max()!
  let near = dots.map { $0 >= top - 1e-6 }
  let n = s.count
  // the longest cyclic run of near vertices
  var bestStart = dots.firstIndex(of: top)!
  var bestLength = 1
  for start in 0..<n where near[start] && !near[(start + n - 1) % n] {
    var len = 1
    while len < n, near[(start + len) % n] { len += 1 }
    if len > bestLength {
      bestLength = len
      bestStart = start
    }
  }
  let total = cum.last!
  let first = cum[bestStart]
  var last = cum[(bestStart + bestLength - 1) % n]
  if last < first { last += total }
  return ((first + last) / 2).truncatingRemainder(dividingBy: total)
}

/// The point at arc-length position `p` (taken modulo the length) along a closed loop.
func pointAt<S>(_ s: [Point<S>], _ cum: [Double], _ p: Double) -> Point<S> {
  let total = cum.last!
  var q = p.truncatingRemainder(dividingBy: total)
  if q < 0 { q += total }
  var lo = 0
  var hi = s.count
  while hi - lo > 1 {
    let mid = (lo + hi) / 2
    if cum[mid] <= q { lo = mid } else { hi = mid }
  }
  let seg = cum[lo + 1] - cum[lo]
  let u = seg > 0 ? (q - cum[lo]) / seg : 0
  let a = s[lo]
  let b = s[(lo + 1) % s.count]
  return Point(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u)
}
