// Planar helpers shared by the design operations: segment distance, a bucketed boundary for nearest-point and
// signed-distance queries, polygon clipping, and loop measures.
//
// Loops are closed: the last vertex joins the first. An outer loop has positive signed area (clockwise as seen on the
// panel, y down), so its interior lies to the left of each edge in the coordinates' own algebra, and its outward
// normal for an edge (dx, dy) is (dy, -dx). A hole has negative area.
import Foundation
import NotchAtlasCore

/// A closed polygon in one space.
public typealias Loop<Space: CoordinateSpace> = [Point<Space>]

@inline(__always) func cross(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double { ax * by - ay * bx }

/// The squared distance from (px, py) to the segment (ax, ay) to (bx, by), and the closest point's parameter.
@inline(__always)
func segmentDistance2(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> (
  Double, Double
) {
  let dx = bx - ax
  let dy = by - ay
  let l2 = dx * dx + dy * dy
  var t = l2 > 0 ? ((px - ax) * dx + (py - ay) * dy) / l2 : 0
  t = min(1, max(0, t))
  let cx = ax + t * dx - px
  let cy = ay + t * dy - py
  return (cx * cx + cy * cy, t)
}

/// The nearest boundary point to a query.
struct Nearest {
  var distance: Double
  var segment: Int
  var t: Double
  var x: Double
  var y: Double
}

/// Segments bucketed on a uniform grid, for exact nearest-point queries. Built from closed loops it also answers
/// signed distance (negative inside); built from open polylines it answers distance only.
struct Boundary: Sendable {
  let ax: [Double]
  let ay: [Double]
  let bx: [Double]
  let by: [Double]
  /// The segment before and after each one in its loop, or -1 at an open end.
  let prev: [Int]
  let next: [Int]
  let cell: Double
  let ox: Double
  let oy: Double
  let cols: Int
  let rows: Int
  let start: [Int]
  let items: [Int]

  init<S>(loops: [[Point<S>]], closed: Bool = true, cell: Double = 4) {
    var ax: [Double] = []
    var ay: [Double] = []
    var bx: [Double] = []
    var by: [Double] = []
    var prev: [Int] = []
    var next: [Int] = []
    for loop in loops where loop.count >= 2 {
      let base = ax.count
      let m = closed ? loop.count : loop.count - 1
      for k in 0..<m {
        let a = loop[k]
        let b = loop[(k + 1) % loop.count]
        ax.append(a.x)
        ay.append(a.y)
        bx.append(b.x)
        by.append(b.y)
        prev.append(closed ? base + (k + m - 1) % m : (k == 0 ? -1 : base + k - 1))
        next.append(closed ? base + (k + 1) % m : (k == m - 1 ? -1 : base + k + 1))
      }
    }
    self.init(ax: ax, ay: ay, bx: bx, by: by, prev: prev, next: next, cell: cell)
  }

  init(ax: [Double], ay: [Double], bx: [Double], by: [Double], prev: [Int], next: [Int], cell: Double) {
    self.ax = ax
    self.ay = ay
    self.bx = bx
    self.by = by
    self.prev = prev
    self.next = next
    self.cell = cell
    let n = ax.count
    let minX = n == 0 ? 0 : min(ax.min()!, bx.min()!)
    let minY = n == 0 ? 0 : min(ay.min()!, by.min()!)
    let maxX = n == 0 ? 0 : max(ax.max()!, bx.max()!)
    let maxY = n == 0 ? 0 : max(ay.max()!, by.max()!)
    ox = minX - cell
    oy = minY - cell
    cols = Int(((maxX - ox) / cell).rounded(.down)) + 2
    rows = Int(((maxY - oy) / cell).rounded(.down)) + 2
    // each segment goes in every cell its pieces of at most half a cell touch
    var lists = [[Int]](repeating: [], count: cols * rows)
    for s in 0..<n {
      let len = ((bx[s] - ax[s]) * (bx[s] - ax[s]) + (by[s] - ay[s]) * (by[s] - ay[s])).squareRoot()
      let pieces = max(1, Int((len / (cell / 2)).rounded(.up)))
      var last = -1
      for p in 0..<pieces {
        let t0 = Double(p) / Double(pieces)
        let t1 = Double(p + 1) / Double(pieces)
        let x0 = ax[s] + (bx[s] - ax[s]) * t0
        let x1 = ax[s] + (bx[s] - ax[s]) * t1
        let y0 = ay[s] + (by[s] - ay[s]) * t0
        let y1 = ay[s] + (by[s] - ay[s]) * t1
        let c0 = Int(((min(x0, x1) - ox) / cell).rounded(.down))
        let c1 = Int(((max(x0, x1) - ox) / cell).rounded(.down))
        let r0 = Int(((min(y0, y1) - oy) / cell).rounded(.down))
        let r1 = Int(((max(y0, y1) - oy) / cell).rounded(.down))
        for r in r0...r1 {
          for c in c0...c1 {
            let i = r * cols + c
            if i != last, lists[i].last != s { lists[i].append(s) }
            last = i
          }
        }
      }
    }
    var start = [0]
    var items: [Int] = []
    for l in lists {
      items += l
      start.append(items.count)
    }
    self.start = start
    self.items = items
  }

  var count: Int { ax.count }

  /// The nearest boundary point to (x, y), searching rings of cells outwards until no closer one can exist.
  func nearest(_ x: Double, _ y: Double) -> Nearest {
    var best = Nearest(distance: .infinity, segment: -1, t: 0, x: 0, y: 0)
    var best2 = Double.infinity
    let cx = min(cols - 1, max(0, Int(((x - ox) / cell).rounded(.down))))
    let cy = min(rows - 1, max(0, Int(((y - oy) / cell).rounded(.down))))
    let maxRing = max(cols, rows)
    var k = 0
    while k <= maxRing {
      let bound = Double(k - 1) * cell
      if bound > 0, bound * bound >= best2 { break }
      let r0 = cy - k
      let r1 = cy + k
      let c0 = cx - k
      let c1 = cx + k
      for r in max(0, r0)...min(rows - 1, r1) {
        let edgeRow = r == r0 || r == r1
        var c = max(0, c0)
        while c <= min(cols - 1, c1) {
          let i = r * cols + c
          for j in start[i]..<start[i + 1] {
            let s = items[j]
            let (d2, t) = segmentDistance2(x, y, ax[s], ay[s], bx[s], by[s])
            if d2 < best2 {
              best2 = d2
              best.segment = s
              best.t = t
            }
          }
          // interior rows visit only the ring's two end columns
          c = edgeRow || c == c1 ? c + 1 : max(c + 1, c1)
        }
      }
      k += 1
    }
    guard best.segment >= 0 else { return best }
    let s = best.segment
    best.distance = best2.squareRoot()
    best.x = ax[s] + (bx[s] - ax[s]) * best.t
    best.y = ay[s] + (by[s] - ay[s]) * best.t
    return best
  }

  /// The outward unit normal of segment `s`.
  @inline(__always) func outward(_ s: Int) -> (Double, Double) {
    let dx = bx[s] - ax[s]
    let dy = by[s] - ay[s]
    let l = (dx * dx + dy * dy).squareRoot()
    return l > 0 ? (dy / l, -dx / l) : (0, 0)
  }

  /// Signed distance to the region the loops bound: negative inside. At a vertex the side is decided by the sum of
  /// the two edges' outward normals, which is exact for a point whose nearest boundary point is that vertex.
  func signedDistance(_ x: Double, _ y: Double) -> (distance: Double, nearest: Nearest) {
    let n = nearest(x, y)
    guard n.segment >= 0 else { return (.infinity, n) }
    let s = n.segment
    var (nx, ny) = outward(s)
    if n.t <= 0, prev[s] >= 0 {
      let (px, py) = outward(prev[s])
      nx += px
      ny += py
    } else if n.t >= 1, next[s] >= 0 {
      let (qx, qy) = outward(next[s])
      nx += qx
      ny += qy
    }
    let side = (x - n.x) * nx + (y - n.y) * ny
    return (side > 0 ? n.distance : -n.distance, n)
  }
}

/// Clips a loop to a rectangle (Sutherland–Hodgman). The result can be empty.
func clip<S>(_ loop: [Point<S>], to r: Rect<S>) -> [Point<S>] {
  var pts = loop
  let planes: [(Point<S>) -> Double] = [
    { $0.x - r.minX }, { r.maxX - $0.x }, { $0.y - r.minY }, { r.maxY - $0.y },
  ]
  for inside in planes {
    guard !pts.isEmpty else { break }
    var out: [Point<S>] = []
    for i in pts.indices {
      let a = pts[i]
      let b = pts[(i + 1) % pts.count]
      let da = inside(a)
      let db = inside(b)
      if da >= 0 { out.append(a) }
      if (da >= 0) != (db >= 0) {
        let t = da / (da - db)
        out.append(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
      }
    }
    pts = out
  }
  // drop repeats the clipping leaves behind
  var cleaned: [Point<S>] = []
  for p in pts where cleaned.last.map({ $0.distance(to: p) > 1e-12 }) ?? true { cleaned.append(p) }
  while cleaned.count > 1, cleaned[0].distance(to: cleaned[cleaned.count - 1]) <= 1e-12 { cleaned.removeLast() }
  return cleaned.count >= 3 ? cleaned : []
}

/// Whether `p` lies within `tolerance` of the rectangle's border.
func onBorder<S>(_ p: Point<S>, _ r: Rect<S>, tolerance: Double = 1e-9) -> Bool {
  abs(p.x - r.minX) <= tolerance || abs(p.x - r.maxX) <= tolerance || abs(p.y - r.minY) <= tolerance
    || abs(p.y - r.maxY) <= tolerance
}

/// The total signed area of several loops: holes subtract.
public func area<S>(_ loops: [Loop<S>]) -> Double { loops.reduce(0) { $0 + signedArea($1) } }

/// The nonzero winding number of `p` with respect to the loops.
public func winding<S>(_ p: Point<S>, _ loops: [Loop<S>]) -> Int {
  var w = 0
  for loop in loops {
    for i in loop.indices {
      let a = loop[i]
      let b = loop[(i + 1) % loop.count]
      let isLeft = cross(b.x - a.x, b.y - a.y, p.x - a.x, p.y - a.y)
      if a.y <= p.y {
        if b.y > p.y, isLeft > 0 { w += 1 }
      } else if b.y <= p.y, isLeft < 0 {
        w -= 1
      }
    }
  }
  return w
}

/// The largest distance from any vertex or edge midpoint of `a` to the nearest point of `b`, and back: the
/// symmetric Hausdorff distance between two sets of loops, sampled at vertices and midpoints.
public func hausdorff<S>(_ a: [Loop<S>], _ b: [Loop<S>], closed: Bool = true) -> Double {
  func oneWay(_ from: [Loop<S>], _ to: [Loop<S>]) -> Double {
    let index = Boundary(loops: to, closed: closed, cell: 2)
    guard index.count > 0 else { return from.isEmpty ? 0 : .infinity }
    var worst = 0.0
    for loop in from {
      let m = closed ? loop.count : loop.count - 1
      for i in loop.indices {
        worst = max(worst, index.nearest(loop[i].x, loop[i].y).distance)
        if i < m {
          let a = loop[i]
          let b = loop[(i + 1) % loop.count]
          worst = max(worst, index.nearest((a.x + b.x) / 2, (a.y + b.y) / 2).distance)
        }
      }
    }
    return worst
  }
  return max(oneWay(a, b), oneWay(b, a))
}
