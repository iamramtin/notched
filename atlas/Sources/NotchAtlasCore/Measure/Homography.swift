// Projective maps between planes: the panel seen by a camera.
import Foundation

/// Solves the square system `m x = v` by Gaussian elimination with partial pivoting; nil when singular.
public func solveLinear(_ m: [[Double]], _ v: [Double]) -> [Double]? {
  var a = m
  var b = v
  let n = b.count
  for col in 0..<n {
    guard let pivot = (col..<n).max(by: { abs(a[$0][col]) < abs(a[$1][col]) }), abs(a[pivot][col]) > 1e-12 else {
      return nil
    }
    a.swapAt(col, pivot)
    b.swapAt(col, pivot)
    for row in (col + 1)..<n {
      let f = a[row][col] / a[col][col]
      for k in col..<n { a[row][k] -= f * a[col][k] }
      b[row] -= f * b[col]
    }
  }
  var x = [Double](repeating: 0, count: n)
  for row in stride(from: n - 1, through: 0, by: -1) {
    var s = b[row]
    for k in (row + 1)..<n { s -= a[row][k] * x[k] }
    x[row] = s / a[row][row]
  }
  return x
}

/// 3×3 inverse, row-major; nil when singular.
func invert3(_ m: [Double]) -> [Double]? {
  let det = m[0] * (m[4] * m[8] - m[5] * m[7]) - m[1] * (m[3] * m[8] - m[5] * m[6]) + m[2] * (m[3] * m[7] - m[4] * m[6])
  guard abs(det) > 1e-18 else { return nil }
  return [
    (m[4] * m[8] - m[5] * m[7]) / det, (m[2] * m[7] - m[1] * m[8]) / det, (m[1] * m[5] - m[2] * m[4]) / det,
    (m[5] * m[6] - m[3] * m[8]) / det, (m[0] * m[8] - m[2] * m[6]) / det, (m[2] * m[3] - m[0] * m[5]) / det,
    (m[3] * m[7] - m[4] * m[6]) / det, (m[1] * m[6] - m[0] * m[7]) / det, (m[0] * m[4] - m[1] * m[3]) / det,
  ]
}

/// A homography from one plane to another, row-major 3×3.
public struct Homography<From: CoordinateSpace, To: CoordinateSpace>: Equatable, Sendable {
  public let m: [Double]

  public init(_ m: [Double]) {
    precondition(m.count == 9)
    self.m = m
  }

  public func apply(_ p: Point<From>) -> Point<To> {
    let w = m[6] * p.x + m[7] * p.y + m[8]
    return Point(x: (m[0] * p.x + m[1] * p.y + m[2]) / w, y: (m[3] * p.x + m[4] * p.y + m[5]) / w)
  }

  public var inverse: Homography<To, From>? { invert3(m).map(Homography<To, From>.init) }

  /// Normalised direct linear transform (Hartley): the homography taking `src` to `dst` in least squares; nil when
  /// the points do not fix one.
  public static func fit(from src: [Point<From>], to dst: [Point<To>]) -> Homography? {
    guard src.count == dst.count, src.count >= 4 else { return nil }
    func normalising(_ pts: [(Double, Double)]) -> (t: [Double], pts: [(Double, Double)]) {
      let mx = pts.reduce(0) { $0 + $1.0 } / Double(pts.count)
      let my = pts.reduce(0) { $0 + $1.1 } / Double(pts.count)
      let meanDistance = pts.reduce(0) { $0 + hypot($1.0 - mx, $1.1 - my) } / Double(pts.count)
      let s = meanDistance > 0 ? 2.0.squareRoot() / meanDistance : 1
      return ([s, 0, -s * mx, 0, s, -s * my, 0, 0, 1], pts.map { (s * ($0.0 - mx), s * ($0.1 - my)) })
    }
    let (ts, ps) = normalising(src.map { ($0.x, $0.y) })
    let (td, qs) = normalising(dst.map { ($0.x, $0.y) })
    var ata = [[Double]](repeating: [Double](repeating: 0, count: 8), count: 8)
    var atb = [Double](repeating: 0, count: 8)
    for (p, q) in zip(ps, qs) {
      let rows: [([Double], Double)] = [
        ([p.0, p.1, 1, 0, 0, 0, -q.0 * p.0, -q.0 * p.1], q.0),
        ([0, 0, 0, p.0, p.1, 1, -q.1 * p.0, -q.1 * p.1], q.1),
      ]
      for (a, b) in rows {
        for i in 0..<8 {
          atb[i] += a[i] * b
          for j in 0..<8 { ata[i][j] += a[i] * a[j] }
        }
      }
    }
    guard let h = solveLinear(ata, atb), let tdInv = invert3(td) else { return nil }
    let hn = h + [1]
    var out = [Double](repeating: 0, count: 9)
    for i in 0..<3 {
      for j in 0..<3 {
        var s = 0.0
        for k in 0..<3 { for l in 0..<3 { s += tdInv[i * 3 + k] * hn[k * 3 + l] * ts[l * 3 + j] } }
        out[i * 3 + j] = s
      }
    }
    return Homography(out)
  }

  /// RMS, in `From` units, of back-projecting `to` points onto the `from` points.
  public func reprojectionRMS(from: [Point<From>], to: [Point<To>]) -> Double {
    guard let inv = inverse else { return .infinity }
    let sum = zip(from, to).reduce(0.0) { total, pair in
      let back = inv.apply(pair.1)
      return total + pow(back.x - pair.0.x, 2) + pow(back.y - pair.0.y, 2)
    }
    return (sum / Double(from.count)).squareRoot()
  }

  /// The Jacobian's mean scale at `p`: how many `To` units one `From` unit spans there.
  public func localScale(at p: Point<From>) -> Double {
    let e = 0.5
    let a = apply(Point(x: p.x - e, y: p.y))
    let b = apply(Point(x: p.x + e, y: p.y))
    let c = apply(Point(x: p.x, y: p.y - e))
    let d = apply(Point(x: p.x, y: p.y + e))
    return (hypot(b.x - a.x, b.y - a.y) + hypot(d.x - c.x, d.y - c.y)) / 2
  }
}
