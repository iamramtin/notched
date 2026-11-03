// Shapes as signed distance fields, smooth unions of them, and iso-contours by marching squares.
//
// The iso-contour samples the field on a square grid, finds each crossing on a grid edge by root finding on the exact
// field (not by interpolating the samples), and where the field's normals at a cell's two crossings differ by more
// than 30°, adds the corner where their tangent lines meet, so sharp corners are kept rather than cut.
import Foundation
import NotchAtlasCore

/// A shape in panel pixels as a field: negative inside, positive outside, zero on the boundary. Primitives return
/// the exact signed distance; combinations return a field whose zero set is the combined shape.
public protocol ShapeField: Sendable {
  func value(_ x: Double, _ y: Double) -> Double
  /// A rectangle holding every point where the value is negative.
  var bounds: Rect<PanelPixels> { get }
  /// The shape's description, for derivation records.
  var json: JSONValue { get }
}

extension ShapeField {
  public func value(at p: Point<PanelPixels>) -> Double { value(p.x, p.y) }

  /// The field's gradient by central differences.
  func gradient(_ x: Double, _ y: Double, step: Double = 1e-6) -> (Double, Double) {
    ((value(x + step, y) - value(x - step, y)) / (2 * step), (value(x, y + step) - value(x, y - step)) / (2 * step))
  }
}

/// The gradient of `f` by central differences.
func gradient(_ f: (Double, Double) -> Double, _ x: Double, _ y: Double, step: Double = 1e-6) -> (Double, Double) {
  ((f(x + step, y) - f(x - step, y)) / (2 * step), (f(x, y + step) - f(x, y - step)) / (2 * step))
}

func expand<S>(_ r: Rect<S>, by d: Double) -> Rect<S> {
  Rect(x: r.x - d, y: r.y - d, width: r.width + 2 * d, height: r.height + 2 * d)
}

func union<S>(_ a: Rect<S>, _ b: Rect<S>) -> Rect<S> {
  let x0 = min(a.minX, b.minX)
  let y0 = min(a.minY, b.minY)
  return Rect(x: x0, y: y0, width: max(a.maxX, b.maxX) - x0, height: max(a.maxY, b.maxY) - y0)
}

func numbers(_ p: Point<PanelPixels>) -> JSONValue { .array([.number(p.x), .number(p.y)]) }

/// A disc.
public struct Disc: ShapeField {
  public var centre: Point<PanelPixels>
  public var radius: Double
  public init(centre: Point<PanelPixels>, radius: Double) {
    self.centre = centre
    self.radius = radius
  }
  public func value(_ x: Double, _ y: Double) -> Double { hypot(x - centre.x, y - centre.y) - radius }
  public var bounds: Rect<PanelPixels> {
    Rect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius)
  }
  public var json: JSONValue {
    .object(["shape": .string("disc"), "centre": numbers(centre), "radius": .number(radius)])
  }
}

/// An axis-aligned rectangle with circular corners.
public struct RoundedRectangle: ShapeField {
  public var rect: Rect<PanelPixels>
  public var radius: Double
  public init(rect: Rect<PanelPixels>, radius: Double) {
    self.rect = rect
    self.radius = max(0, min(radius, min(rect.width, rect.height) / 2))
  }
  public func value(_ x: Double, _ y: Double) -> Double {
    let qx = abs(x - (rect.minX + rect.maxX) / 2) - (rect.width / 2 - radius)
    let qy = abs(y - (rect.minY + rect.maxY) / 2) - (rect.height / 2 - radius)
    return hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius
  }
  public var bounds: Rect<PanelPixels> { rect }
  public var json: JSONValue {
    .object([
      "shape": .string("rounded-rectangle"),
      "rect": .array([.number(rect.x), .number(rect.y), .number(rect.width), .number(rect.height)]),
      "radius": .number(radius),
    ])
  }
}

/// The points within `radius` of a segment.
public struct Capsule: ShapeField {
  public var from: Point<PanelPixels>
  public var to: Point<PanelPixels>
  public var radius: Double
  public init(from: Point<PanelPixels>, to: Point<PanelPixels>, radius: Double) {
    self.from = from
    self.to = to
    self.radius = radius
  }
  public func value(_ x: Double, _ y: Double) -> Double {
    segmentDistance2(x, y, from.x, from.y, to.x, to.y).0.squareRoot() - radius
  }
  public var bounds: Rect<PanelPixels> {
    expand(
      Rect(
        x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y)),
      by: radius)
  }
  public var json: JSONValue {
    .object(["shape": .string("capsule"), "from": numbers(from), "to": numbers(to), "radius": .number(radius)])
  }
}

/// A region bounded by closed loops (outer loops positive area, holes negative), as its exact signed distance.
public struct PolygonShape: ShapeField {
  let boundary: Boundary
  public let loops: [Loop<PanelPixels>]
  public let bounds: Rect<PanelPixels>
  let name: String

  public init(loops: [Loop<PanelPixels>]) {
    self.init(loops: loops, name: "polygon")
  }

  init(loops: [Loop<PanelPixels>], name: String) {
    self.loops = loops
    self.name = name
    boundary = Boundary(loops: loops)
    let all = loops.flatMap { $0 }
    let xs = all.map(\.x)
    let ys = all.map(\.y)
    bounds = Rect(
      x: xs.min() ?? 0, y: ys.min() ?? 0, width: (xs.max() ?? 0) - (xs.min() ?? 0),
      height: (ys.max() ?? 0) - (ys.min() ?? 0))
  }

  public func value(_ x: Double, _ y: Double) -> Double { boundary.signedDistance(x, y).distance }

  public var json: JSONValue {
    name == "polygon"
      ? .object(["shape": .string("polygon"), "vertices": .integer(loops.reduce(0) { $0 + $1.count })])
      : .object(["shape": .string(name)])
  }
}

/// The union of two shapes with the seam blended by the quadratic polynomial smooth minimum of radius `radius`:
/// min(a, b) − h²·radius/4 where h = max(radius − |a − b|, 0)/radius. Radius 0 is the plain union. Outside the
/// blend (|a − b| ≥ radius) the field is the exact distance to the union.
public struct SmoothUnion: ShapeField {
  public var a: any ShapeField
  public var b: any ShapeField
  public var radius: Double
  public init(_ a: any ShapeField, _ b: any ShapeField, radius: Double) {
    self.a = a
    self.b = b
    self.radius = max(0, radius)
  }
  public func value(_ x: Double, _ y: Double) -> Double {
    let va = a.value(x, y)
    let vb = b.value(x, y)
    guard radius > 0 else { return min(va, vb) }
    let h = max(radius - abs(va - vb), 0) / radius
    return min(va, vb) - h * h * radius / 4
  }
  public var bounds: Rect<PanelPixels> { expand(union(a.bounds, b.bounds), by: radius / 4) }
  public var json: JSONValue {
    .object(["operation": .string("smooth-union"), "a": a.json, "b": b.json, "radius": .number(radius)])
  }
}

/// A shape grown by `distance` (shrunk when negative): exact for a signed distance field.
public struct Grown: ShapeField {
  public var base: any ShapeField
  public var distance: Double
  public init(_ base: any ShapeField, by distance: Double) {
    self.base = base
    self.distance = distance
  }
  public func value(_ x: Double, _ y: Double) -> Double { base.value(x, y) - distance }
  public var bounds: Rect<PanelPixels> { expand(base.bounds, by: max(0, distance)) }
  public var json: JSONValue {
    .object(["operation": .string("grow"), "base": base.json, "distance": .number(distance)])
  }
}

/// A shape cut to a rectangle.
public struct Clipped: ShapeField {
  public var base: any ShapeField
  public var rect: Rect<PanelPixels>
  public init(_ base: any ShapeField, to rect: Rect<PanelPixels>) {
    self.base = base
    self.rect = rect
  }
  public func value(_ x: Double, _ y: Double) -> Double {
    max(base.value(x, y), rect.minX - x, x - rect.maxX, rect.minY - y, y - rect.maxY)
  }
  public var bounds: Rect<PanelPixels> {
    let b = base.bounds
    let x0 = max(b.minX, rect.minX)
    let y0 = max(b.minY, rect.minY)
    return Rect(x: x0, y: y0, width: max(0, min(b.maxX, rect.maxX) - x0), height: max(0, min(b.maxY, rect.maxY) - y0))
  }
  public var json: JSONValue { base.json }
}

// MARK: marching squares

/// An iso-contour: closed loops, region on the left (outer loops positive area), and the largest departure of the
/// loops from the field's zero set, estimated at each edge's midpoint as |value| / |gradient|.
public struct IsoContour: Sendable {
  public let loops: [Loop<PanelPixels>]
  public let maxDeviation: Double
}

/// The square grid an iso-contour samples on.
struct Grid {
  var x0: Double
  var y0: Double
  var h: Double
  var nx: Int
  var ny: Int

  /// A grid of spacing `h` covering `r` with two spacings to spare on every side.
  init(covering r: Rect<PanelPixels>, spacing h: Double) {
    self.h = h
    x0 = r.minX - 2 * h
    y0 = r.minY - 2 * h
    nx = Int(((r.width + 4 * h) / h).rounded(.up)) + 1
    ny = Int(((r.height + 4 * h) / h).rounded(.up)) + 1
  }

  func x(_ i: Int) -> Double { x0 + Double(i) * h }
  func y(_ j: Int) -> Double { y0 + Double(j) * h }
}

/// The zero set of `field` sampled every `spacing` px over its bounds.
public func isoContour(of field: any ShapeField, spacing: Double = 0.25) throws -> IsoContour {
  guard spacing > 0 else { throw AtlasError(.usage, "spacing must be positive") }
  let b = field.bounds
  guard b.width.isFinite, b.height.isFinite, b.width * b.height / (spacing * spacing) < 5e7 else {
    throw AtlasError(.usage, "the shape is too large to sample at \(spacing) px")
  }
  let grid = Grid(covering: b, spacing: spacing)
  var values = [Double](repeating: 0, count: grid.nx * grid.ny)
  for j in 0..<grid.ny {
    for i in 0..<grid.nx { values[j * grid.nx + i] = field.value(grid.x(i), grid.y(j)) }
  }
  return marchingSquares(field.value, gradient: { field.gradient($0, $1) }, grid: grid, values: values)
}

func marchingSquares(
  _ f: (Double, Double) -> Double, gradient: (Double, Double) -> (Double, Double), grid: Grid, values input: [Double]
) -> IsoContour {
  let nx = grid.nx
  let ny = grid.ny
  var v = input
  // the border is outside, so every loop closes
  for i in 0..<nx {
    v[i] = max(v[i], 1e-12)
    v[(ny - 1) * nx + i] = max(v[(ny - 1) * nx + i], 1e-12)
  }
  for j in 0..<ny {
    v[j * nx] = max(v[j * nx], 1e-12)
    v[j * nx + nx - 1] = max(v[j * nx + nx - 1], 1e-12)
  }
  let horizontal = (nx - 1) * ny
  var crossings: [Int: (Double, Double)] = [:]

  func node(_ i: Int, _ j: Int) -> (Double, Double, Double) { (grid.x(i), grid.y(j), v[j * nx + i]) }
  /// Grid edge id and its two nodes. Cell edge k joins cell corner k to corner k + 1, corners running (i, j),
  /// (i + 1, j), (i + 1, j + 1), (i, j + 1).
  func edge(_ k: Int, _ i: Int, _ j: Int) -> (Int, (Int, Int), (Int, Int)) {
    switch k {
    case 0: return (j * (nx - 1) + i, (i, j), (i + 1, j))
    case 1: return (horizontal + j * nx + i + 1, (i + 1, j), (i + 1, j + 1))
    case 2: return ((j + 1) * (nx - 1) + i, (i + 1, j + 1), (i, j + 1))
    default: return (horizontal + j * nx + i, (i, j + 1), (i, j))
    }
  }
  func crossing(_ k: Int, _ i: Int, _ j: Int) -> (Int, Double, Double) {
    let (id, n0, n1) = edge(k, i, j)
    if let c = crossings[id] { return (id, c.0, c.1) }
    let (ax, ay, va) = node(n0.0, n0.1)
    let (bx, by, vb) = node(n1.0, n1.1)
    // Illinois regula falsi on the exact field
    var lo = 0.0
    var hi = 1.0
    var flo = va
    var fhi = vb
    var t = va / (va - vb)
    var side = 0
    for _ in 0..<64 {
      t = (lo * fhi - hi * flo) / (fhi - flo)
      let ft = f(ax + (bx - ax) * t, ay + (by - ay) * t)
      if ft == 0 || abs(ft) < 1e-12 { break }
      if (ft < 0) == (flo < 0) {
        lo = t
        flo = ft
        if side == -1 { fhi /= 2 }
        side = -1
      } else {
        hi = t
        fhi = ft
        if side == 1 { flo /= 2 }
        side = 1
      }
      if hi - lo < 1e-13 { break }
    }
    let c = (ax + (bx - ax) * t, ay + (by - ay) * t)
    crossings[id] = c
    return (id, c.0, c.1)
  }

  var next: [Int: (to: Int, corner: (Double, Double)?)] = [:]
  var point: [Int: (Double, Double)] = [:]
  let cosLimit = cos(Double.pi / 6)
  for j in 0..<(ny - 1) {
    for i in 0..<(nx - 1) {
      let c = [v[j * nx + i], v[j * nx + i + 1], v[(j + 1) * nx + i + 1], v[(j + 1) * nx + i]]
      let inside = c.map { $0 < 0 }
      let edges = (0..<4).filter { inside[$0] != inside[($0 + 1) % 4] }
      guard !edges.isEmpty else { continue }
      let corners = [
        (grid.x(i), grid.y(j)), (grid.x(i + 1), grid.y(j)), (grid.x(i + 1), grid.y(j + 1)), (grid.x(i), grid.y(j + 1)),
      ]
      var pairs: [(Int, Int, Int)] = []  // (edge, edge, cut-off corner or -1 for a straight split)
      if edges.count == 2 {
        let (e0, e1) = (edges[0], edges[1])
        if (e0 + 1) % 4 == e1 {
          pairs.append((e0, e1, e1))
        } else if (e1 + 1) % 4 == e0 {
          pairs.append((e1, e0, e0))
        } else {
          pairs.append((e0, e1, -1))
        }
      } else {
        let centre = f(grid.x(i) + grid.h / 2, grid.y(j) + grid.h / 2) < 0
        // cut off the corners whose state differs from the centre's
        for k in 0..<4 where inside[k] != centre { pairs.append(((k + 3) % 4, k, k)) }
      }
      for (ea, eb, corner) in pairs {
        let (ida, ax, ay) = crossing(ea, i, j)
        let (idb, bx, by) = crossing(eb, i, j)
        // orientation from edge midpoints, which never sit on a corner
        func mid(_ k: Int) -> (Double, Double) {
          let p = corners[k]
          let q = corners[(k + 1) % 4]
          return ((p.0 + q.0) / 2, (p.1 + q.1) / 2)
        }
        let ma = mid(ea)
        let mb = mid(eb)
        let ref = corner >= 0 ? corner : 0
        let left = cross(mb.0 - ma.0, mb.1 - ma.1, corners[ref].0 - ma.0, corners[ref].1 - ma.1) > 0
        let forward = left == inside[ref]
        let (from, to) = forward ? (ida, idb) : (idb, ida)
        let p0 = forward ? (ax, ay) : (bx, by)
        let p1 = forward ? (bx, by) : (ax, ay)
        point[from] = p0
        point[to] = p1
        // a sharp corner between the crossings: where their tangent lines meet, if inside the cell
        var extra: (Double, Double)?
        let g0 = gradient(p0.0, p0.1)
        let g1 = gradient(p1.0, p1.1)
        let l0 = hypot(g0.0, g0.1)
        let l1 = hypot(g1.0, g1.1)
        if l0 > 0, l1 > 0 {
          let n0 = (g0.0 / l0, g0.1 / l0)
          let n1 = (g1.0 / l1, g1.1 / l1)
          if n0.0 * n1.0 + n0.1 * n1.1 < cosLimit {
            let det = cross(n0.0, n0.1, n1.0, n1.1)
            if abs(det) > 1e-9 {
              let r0 = n0.0 * p0.0 + n0.1 * p0.1
              let r1 = n1.0 * p1.0 + n1.1 * p1.1
              let x = (r0 * n1.1 - n0.1 * r1) / det
              let y = (n0.0 * r1 - r0 * n1.0) / det
              let m = 0.05 * grid.h
              if x >= grid.x(i) - m, x <= grid.x(i + 1) + m, y >= grid.y(j) - m, y <= grid.y(j + 1) + m {
                extra = (x, y)
              }
            }
          }
        }
        next[from] = (to, extra)
      }
    }
  }

  var loops: [Loop<PanelPixels>] = []
  var seen = Set<Int>()
  var worst = 0.0
  func deviation(_ a: (Double, Double), _ b: (Double, Double)) {
    let mx = (a.0 + b.0) / 2
    let my = (a.1 + b.1) / 2
    let g = gradient(mx, my)
    let gl = max(hypot(g.0, g.1), 1e-6)
    worst = max(worst, abs(f(mx, my)) / gl)
  }
  for start in next.keys.sorted() where !seen.contains(start) {
    var loop: [(Double, Double)] = []
    var cur = start
    while !seen.contains(cur), let step = next[cur] {
      seen.insert(cur)
      loop.append(point[cur]!)
      if let e = step.corner { loop.append(e) }
      cur = step.to
    }
    guard loop.count >= 3 else { continue }
    for k in loop.indices { deviation(loop[k], loop[(k + 1) % loop.count]) }
    loops.append(loop.map { Point(x: $0.0, y: $0.1) })
  }
  return IsoContour(loops: loops, maxDeviation: worst)
}
