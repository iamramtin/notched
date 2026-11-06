// Polygon offset by winding numbers. The raw offset curve is each edge moved along its outward normal by the
// distance, joined at every vertex by an arc of that radius about the vertex (swept backwards at a reflex vertex).
// This curve is the convolution of the boundary with a circle, and the offset region is exactly the set of points it
// winds around a positive number of times (Guibas, Ramshaw, and Stolfi 1983; Chen and McMains 2005). The curve is
// split where it crosses itself, each piece's winding found by carrying the winding along the curve across each
// crossing, and the pieces with the region on their left and nothing on their right are chained into loops.
import Foundation
import NotchedCore

/// Offsets closed loops by `r` px (positive grows the region), with arcs flattened to within `arcTolerance`. Loops
/// with positive area are outer boundaries; holes have negative area. Exactly collinear, overlapping offset edges (a
/// staircase's steps, for one) leave the crossings undefined; then the loops are moved by a fixed pseudo-random jitter
/// of at most 1e-7 px and offset again, a change the caller's deviation check includes.
func polygonOffset<S>(_ loops: [[Point<S>]], by r: Double, arcTolerance: Double) throws -> [[Point<S>]] {
  do {
    return try rawPolygonOffset(loops, by: r, arcTolerance: arcTolerance)
  } catch {
    var rng = SplitMix64(seed: 0x6e6f_7463_6865_64)
    let jittered = loops.map { loop in
      loop.map { p in
        Point<S>(
          x: p.x + 1e-7 * (Double(rng.next() % 2_000_001) / 1_000_000 - 1),
          y: p.y + 1e-7 * (Double(rng.next() % 2_000_001) / 1_000_000 - 1))
      }
    }
    return try rawPolygonOffset(jittered, by: r, arcTolerance: arcTolerance)
  }
}

func rawPolygonOffset<S>(_ loops: [[Point<S>]], by r: Double, arcTolerance: Double) throws -> [[Point<S>]] {
  guard r != 0 else { return loops }
  // the raw offset curve, one loop per input loop
  var raw: [[(Double, Double)]] = []
  let step = 2 * acos(max(-1, 1 - arcTolerance / abs(r)))
  for loop in loops where loop.count >= 3 {
    var pts: [(Double, Double)] = []
    func add(_ x: Double, _ y: Double) {
      if let l = pts.last, abs(l.0 - x) < 1e-12, abs(l.1 - y) < 1e-12 { return }
      pts.append((x, y))
    }
    let m = loop.count
    var normals: [(Double, Double)] = []
    for k in 0..<m {
      let a = loop[k]
      let b = loop[(k + 1) % m]
      let dx = b.x - a.x
      let dy = b.y - a.y
      let l = (dx * dx + dy * dy).squareRoot()
      normals.append(l > 0 ? (dy / l, -dx / l) : (0, 0))
    }
    for k in 0..<m {
      let p = loop[k]
      let n0 = normals[(k + m - 1) % m]
      let n1 = normals[k]
      let theta = atan2(cross(n0.0, n0.1, n1.0, n1.1), n0.0 * n1.0 + n0.1 * n1.1)
      add(p.x + r * n0.0, p.y + r * n0.1)
      let steps = Int((abs(theta) / step).rounded(.up))
      if steps >= 2 {
        for j in 1..<steps {
          let a = theta * Double(j) / Double(steps)
          let c = cos(a)
          let s = sin(a)
          add(p.x + r * (n0.0 * c - n0.1 * s), p.y + r * (n0.0 * s + n0.1 * c))
        }
      }
      add(p.x + r * n1.0, p.y + r * n1.1)
    }
    while pts.count > 1, abs(pts[0].0 - pts.last!.0) < 1e-12, abs(pts[0].1 - pts.last!.1) < 1e-12 { pts.removeLast() }
    if pts.count >= 3 { raw.append(pts) }
  }
  let result = try windingRegion(raw)
  return result.map { $0.map { Point(x: $0.0, y: $0.1) } }
}

/// The boundary of the set of points that the closed curves wind around a positive number of times.
func windingRegion(_ curves: [[(Double, Double)]]) throws -> [[(Double, Double)]] {
  // flatten edges
  var ex0: [Double] = []
  var ey0: [Double] = []
  var ex1: [Double] = []
  var ey1: [Double] = []
  var loopOf: [Int] = []
  var firstEdge: [Int] = []
  for (li, c) in curves.enumerated() {
    firstEdge.append(ex0.count)
    for k in c.indices {
      let a = c[k]
      let b = c[(k + 1) % c.count]
      ex0.append(a.0)
      ey0.append(a.1)
      ex1.append(b.0)
      ey1.append(b.1)
      loopOf.append(li)
    }
  }
  firstEdge.append(ex0.count)
  let edgeCount = ex0.count
  guard edgeCount > 0 else { return [] }
  func adjacent(_ i: Int, _ j: Int) -> Bool {
    guard loopOf[i] == loopOf[j] else { return false }
    let n = firstEdge[loopOf[i] + 1] - firstEdge[loopOf[i]]
    let a = i - firstEdge[loopOf[i]]
    let b = j - firstEdge[loopOf[i]]
    return (a + 1) % n == b || (b + 1) % n == a
  }

  // crossings, found by bucketing edges on a grid
  let index = Boundary(
    ax: ex0, ay: ey0, bx: ex1, by: ey1, prev: [Int](repeating: -1, count: edgeCount),
    next: [Int](repeating: -1, count: edgeCount), cell: 2)
  struct Hit {
    var t: Double
    var node: Int
    var other: Int
  }
  var hits = [[Hit]](repeating: [], count: edgeCount)
  var nodeX: [Double] = []
  var nodeY: [Double] = []
  // raw vertices are nodes 0..<edgeCount: edge e starts at node e
  nodeX = ex0
  nodeY = ey0
  var tested = Set<UInt64>()
  for c in 0..<(index.start.count - 1) {
    let lo = index.start[c]
    let hi = index.start[c + 1]
    guard hi - lo >= 2 else { continue }
    for p in lo..<hi {
      for q in (p + 1)..<hi {
        let i = min(index.items[p], index.items[q])
        let j = max(index.items[p], index.items[q])
        guard i != j, !adjacent(i, j) else { continue }
        guard tested.insert(UInt64(i) << 32 | UInt64(j)).inserted else { continue }
        let d1x = ex1[i] - ex0[i]
        let d1y = ey1[i] - ey0[i]
        let d2x = ex1[j] - ex0[j]
        let d2y = ey1[j] - ey0[j]
        let denom = cross(d1x, d1y, d2x, d2y)
        guard denom != 0 else { continue }
        let wx = ex0[j] - ex0[i]
        let wy = ey0[j] - ey0[i]
        let t = cross(wx, wy, d2x, d2y) / denom
        let u = cross(wx, wy, d1x, d1y) / denom
        guard t >= 0, t < 1, u >= 0, u < 1 else { continue }
        let node = nodeX.count
        nodeX.append(ex0[i] + t * d1x)
        nodeY.append(ey0[i] + t * d1y)
        hits[i].append(Hit(t: t, node: node, other: j))
        hits[j].append(Hit(t: u, node: node, other: i))
      }
    }
  }

  // pieces of edges between crossings, with the change in winding on the right after each crossing
  struct Piece {
    var from: Int
    var to: Int
    var edge: Int
    var wind: Int
  }
  var pieces: [Piece] = []
  var loopPieces: [[Int]] = []
  var deltas: [Int] = []  // the change in right-hand winding at each piece's start
  for li in curves.indices {
    var list: [Int] = []
    for e in firstEdge[li]..<firstEdge[li + 1] {
      let next = e + 1 == firstEdge[li + 1] ? firstEdge[li] : e + 1
      let sorted = hits[e].sorted { $0.t < $1.t }
      var from = e
      var delta = 0
      let dx = ex1[e] - ex0[e]
      let dy = ey1[e] - ey0[e]
      for h in sorted {
        list.append(pieces.count)
        pieces.append(Piece(from: from, to: h.node, edge: e, wind: 0))
        deltas.append(delta)
        let o = h.other
        let c = cross(ex1[o] - ex0[o], ey1[o] - ey0[o], dx, dy)
        delta = c > 0 ? 1 : (c < 0 ? -1 : 0)
        from = h.node
      }
      list.append(pieces.count)
      pieces.append(Piece(from: from, to: next, edge: e, wind: 0))
      deltas.append(delta)
    }
    loopPieces.append(list)
  }

  // winding just right of a piece, by a ray from its midpoint along its right normal
  func rayWinding(_ p: Int) -> Int {
    let pc = pieces[p]
    let ax = nodeX[pc.from]
    let ay = nodeY[pc.from]
    let bx = nodeX[pc.to]
    let by = nodeY[pc.to]
    let mx = (ax + bx) / 2
    let my = (ay + by) / 2
    let l = ((bx - ax) * (bx - ax) + (by - ay) * (by - ay)).squareRoot()
    let vx = (by - ay) / l
    let vy = -(bx - ax) / l
    var w = 0
    for e in 0..<edgeCount where e != pc.edge {
      // the edge in a frame with the ray along +x from the origin
      let cx = (ex0[e] - mx) * vx + (ey0[e] - my) * vy
      let cy = -(ex0[e] - mx) * vy + (ey0[e] - my) * vx
      let dx = (ex1[e] - mx) * vx + (ey1[e] - my) * vy
      let dy = -(ex1[e] - mx) * vy + (ey1[e] - my) * vx
      let isLeft = cross(dx - cx, dy - cy, -cx, -cy)
      if cy <= 0 {
        if dy > 0, isLeft > 0 { w += 1 }
      } else if dy <= 0, isLeft < 0 {
        w -= 1
      }
    }
    return w
  }

  for list in loopPieces where !list.isEmpty {
    // start from the longest piece, then carry the winding round the loop
    let startK = list.indices.max { a, b in
      let pa = pieces[list[a]]
      let pb = pieces[list[b]]
      let la = hypot(nodeX[pa.to] - nodeX[pa.from], nodeY[pa.to] - nodeY[pa.from])
      let lb = hypot(nodeX[pb.to] - nodeX[pb.from], nodeY[pb.to] - nodeY[pb.from])
      return la < lb
    }!
    var w = rayWinding(list[startK])
    pieces[list[startK]].wind = w
    for step in 1...list.count {
      let k = (startK + step) % list.count
      w += deltas[list[k]]
      if step == list.count {
        guard w == pieces[list[startK]].wind else {
          throw NotchedError(.profile, "the offset curve's winding does not close; the contour is degenerate here")
        }
      } else {
        pieces[list[k]].wind = w
      }
    }
  }

  // chain the boundary pieces: region on the left, winding 0 on the right
  var outgoing: [Int: [Int]] = [:]
  for (i, p) in pieces.enumerated() where p.wind == 0 { outgoing[p.from, default: []].append(i) }
  var used = Set<Int>()
  var loops: [[(Double, Double)]] = []
  for (i, p) in pieces.enumerated() where p.wind == 0 && !used.contains(i) {
    var loop: [(Double, Double)] = []
    var cur = i
    let startNode = p.from
    var guardCount = 0
    while true {
      used.insert(cur)
      let pc = pieces[cur]
      loop.append((nodeX[pc.from], nodeY[pc.from]))
      if pc.to == startNode { break }
      let inX = nodeX[pc.to] - nodeX[pc.from]
      let inY = nodeY[pc.to] - nodeY[pc.from]
      let candidates = (outgoing[pc.to] ?? []).filter { !used.contains($0) }
      guard
        let nextPiece = candidates.min(by: { a, b in
          func turn(_ q: Int) -> Double {
            let o = pieces[q]
            let ox = nodeX[o.to] - nodeX[o.from]
            let oy = nodeY[o.to] - nodeY[o.from]
            return atan2(cross(inX, inY, ox, oy), inX * ox + inY * oy)
          }
          return turn(a) < turn(b)
        })
      else { throw NotchedError(.profile, "the offset boundary does not close; the contour is degenerate here") }
      cur = nextPiece
      guardCount += 1
      if guardCount > pieces.count { throw NotchedError(.profile, "the offset boundary does not close") }
    }
    if loop.count >= 3 { loops.append(loop) }
  }
  return loops.filter { l in
    var a = 0.0
    for k in l.indices {
      let p = l[k]
      let q = l[(k + 1) % l.count]
      a += p.0 * q.1 - q.0 * p.1
    }
    return abs(a / 2) > 1e-10
  }
}
