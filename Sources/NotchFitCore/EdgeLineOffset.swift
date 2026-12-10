// The one-pixel inset of a closed loop, for the edge line: the region's boundary moved 1 px into the region. Joins that
// open a gap get round arcs; joins that overlap are cut where the offset edges cross. No dependency beyond NotchedCore.
import Foundation
import NotchedCore

private typealias XY = Point<PanelPixels>

/// The loop moved `distance` px toward its right-hand side, the side with normal (-dy, dx): the inside of a loop
/// traced clockwise on the panel (y down), and the visible side of a hole traced counter-clockwise. Returns an empty
/// loop when the inset leaves no region (the loop's orientation turns over or its area vanishes).
///
/// Each vertex gives its two offset points. Where the offset edges open a gap (a turn away from the offset side) an
/// arc of `distance` radius, flattened to within `arcTolerance`, joins them. Where they overlap, the two points form a
/// short backwards loop; it is removed by cutting the curve at the first crossing of an edge with an edge at most
/// `window` edges on. A feature thinner than 2 × `distance` is cut the same way, so a staircase of steps under
/// `distance` insets to its envelope.
func insetLoop(
  _ loop: [Point<PanelPixels>], by distance: Double, arcTolerance: Double = 0.001, window: Int = 160
) -> [Point<PanelPixels>] {
  var pts: [XY] = []
  for p in loop where pts.last.map({ $0.distance(to: p) > 1e-12 }) ?? true { pts.append(p) }
  while pts.count > 1, pts[0].distance(to: pts[pts.count - 1]) <= 1e-12 { pts.removeLast() }
  let m = pts.count
  guard m >= 3, distance > 0 else { return [] }

  // unit tangent and normal of each edge i: pts[i] to pts[i + 1]
  var tangents: [(Double, Double)] = []
  for i in 0..<m {
    let v = pts[(i + 1) % m] - pts[i]
    let l = v.length
    tangents.append((v.dx / l, v.dy / l))
  }
  let step = 2 * acos(max(-1, 1 - arcTolerance / distance))

  var raw: [XY] = []
  for i in 0..<m {
    let t1 = tangents[(i + m - 1) % m]
    let t2 = tangents[i]
    let n1 = (-t1.1, t1.0)
    let n2 = (-t2.1, t2.0)
    let p = pts[i]
    raw.append(XY(x: p.x + distance * n1.0, y: p.y + distance * n1.1))
    let turn = t1.0 * t2.1 - t1.1 * t2.0
    if turn < 0 {
      // the offset edges part: an arc about the vertex, swept away from the offset side
      let angle = acos(max(-1, min(1, n1.0 * n2.0 + n1.1 * n2.1)))
      let pieces = Int((angle / step).rounded(.up))
      if pieces > 1 {
        for k in 1..<pieces {
          let a = -angle * Double(k) / Double(pieces)
          let c = cos(a)
          let s = sin(a)
          raw.append(
            XY(
              x: p.x + distance * (c * n1.0 - s * n1.1),
              y: p.y + distance * (s * n1.0 + c * n1.1)))
        }
      }
    }
    raw.append(XY(x: p.x + distance * n2.0, y: p.y + distance * n2.1))
  }

  // start in the middle of the longest edge, which no local loop can span, so the scan below never wraps
  var longest = 0
  var longestLength = -1.0
  for k in raw.indices {
    let l = raw[k].distance(to: raw[(k + 1) % raw.count])
    if l > longestLength {
      longestLength = l
      longest = k
    }
  }
  let a = raw[longest]
  let b = raw[(longest + 1) % raw.count]
  var curve = [XY(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)]
  for k in 1...raw.count { curve.append(raw[(longest + k) % raw.count]) }
  // curve ends at `a`; the closing edge runs from `a` to the midpoint

  var k = 0
  var cuts = 0
  let maxCuts = curve.count
  while k < curve.count - 2 {
    let last = min(k + window, curve.count - 1)
    var best: (t: Double, j: Int, at: XY)?
    let p0 = curve[k]
    let p1 = curve[k + 1]
    var j = k + 2
    while j <= last {
      if !(k == 0 && j == curve.count - 1) {
        let q0 = curve[j]
        let q1 = curve[(j + 1) % curve.count]
        if let hit = crossing(p0, p1, q0, q1), best == nil || hit.t < best!.t { best = (hit.t, j, hit.at) }
      }
      j += 1
    }
    if let cut = best, cuts < maxCuts {
      cuts += 1
      var next = Array(curve[0...k])
      next.append(cut.at)
      if cut.j + 1 < curve.count { next.append(contentsOf: curve[(cut.j + 1)...]) }
      curve = next
    } else {
      k += 1
    }
  }

  let before = signedArea(pts)
  let after = signedArea(curve)
  guard curve.count >= 3, abs(after) > 1e-9, (after > 0) == (before > 0) else { return [] }
  return curve
}

/// Where the open segments p0-p1 and q0-q1 cross strictly inside both, with the parameter along p0-p1.
private func crossing(_ p0: XY, _ p1: XY, _ q0: XY, _ q1: XY) -> (t: Double, at: XY)? {
  let rx = p1.x - p0.x
  let ry = p1.y - p0.y
  let sx = q1.x - q0.x
  let sy = q1.y - q0.y
  let den = rx * sy - ry * sx
  guard abs(den) > 1e-14 * (rx * rx + ry * ry).squareRoot() * (sx * sx + sy * sy).squareRoot() else { return nil }
  let qx = q0.x - p0.x
  let qy = q0.y - p0.y
  let t = (qx * sy - qy * sx) / den
  let u = (qx * ry - qy * rx) / den
  let eps = 1e-9
  guard t > eps, t < 1 - eps, u > eps, u < 1 - eps else { return nil }
  return (t, XY(x: p0.x + t * rx, y: p0.y + t * ry))
}

/// The shoelace area of a closed loop; positive for a loop traced clockwise on the panel (y down).
func signedArea(_ loop: [Point<PanelPixels>]) -> Double {
  var sum = 0.0
  for i in loop.indices {
    let p = loop[i]
    let q = loop[(i + 1) % loop.count]
    sum += p.x * q.y - q.x * p.y
  }
  return sum / 2
}
