// SVG path data to polylines: every command of SVG 1.1 paths (M, L, H, V, C, S, Q, T, A, Z, absolute and
// relative), curves and arcs flattened to within a stated tolerance.
import Foundation
import NotchedCore

/// Subpaths of `d`, each a polyline; closed subpaths do not repeat their first point. Curves and arcs are flattened
/// so no point of the true curve lies further than `tolerance` from the polyline.
public func parseSVGPath<Space: CoordinateSpace>(_ d: String, tolerance: Double = 0.01) throws -> [Loop<Space>] {
  guard tolerance > 0 else { throw NotchedError(.usage, "tolerance must be positive") }
  var scanner = PathScanner(Array(d.utf8))
  var loops: [[Point<Space>]] = []
  var current: [Point<Space>] = []
  var pos = Point<Space>(x: 0, y: 0)
  var start = pos
  var lastControl: Point<Space>?
  var lastCommand: UInt8 = 0
  func flush() {
    if current.count >= 2 { loops.append(current) }
    current = []
  }
  func lineTo(_ p: Point<Space>) {
    if current.isEmpty { current.append(pos) }
    if let l = current.last, l.distance(to: p) > 1e-12 { current.append(p) }
    pos = p
  }
  func cubic(_ c1: Point<Space>, _ c2: Point<Space>, _ p: Point<Space>) {
    if current.isEmpty { current.append(pos) }
    flattenCubic(pos, c1, c2, p, tolerance, depth: 0) { current.append($0) }
    pos = p
  }
  while let command = try scanner.command(after: lastCommand) {
    guard lastCommand != 0 || command | 0x20 == 0x6d else {
      throw NotchedError(.usage, "SVG path: path data must start with a move-to (M or m)")
    }
    let relative = command >= 0x61  // lowercase
    func point() throws -> Point<Space> {
      let x = try scanner.number()
      let y = try scanner.number()
      return relative ? Point(x: pos.x + x, y: pos.y + y) : Point(x: x, y: y)
    }
    switch command | 0x20 {
    case 0x6d:  // m
      flush()
      pos = try point()
      start = pos
      current = [pos]
      lastControl = nil
      // further pairs are implicit line-tos
      while scanner.hasNumber { lineTo(try point()) }
    case 0x6c:  // l
      repeat { lineTo(try point()) } while scanner.hasNumber
      lastControl = nil
    case 0x68:  // h
      repeat {
        let x = try scanner.number()
        lineTo(Point(x: relative ? pos.x + x : x, y: pos.y))
      } while scanner.hasNumber
      lastControl = nil
    case 0x76:  // v
      repeat {
        let y = try scanner.number()
        lineTo(Point(x: pos.x, y: relative ? pos.y + y : y))
      } while scanner.hasNumber
      lastControl = nil
    case 0x63:  // c
      repeat {
        let c1 = try point()
        let c2 = try point()
        let p = try point()
        cubic(c1, c2, p)
        lastControl = c2
      } while scanner.hasNumber
    case 0x73:  // s
      repeat {
        let c1 = reflect(lastControl, about: pos, previous: lastCommand | 0x20, smooth: [0x63, 0x73])
        let c2 = try point()
        let p = try point()
        cubic(c1, c2, p)
        lastControl = c2
        lastCommand = command
      } while scanner.hasNumber
    case 0x71:  // q
      repeat {
        let q = try point()
        let p = try point()
        cubic(pos + (q - pos) * (2.0 / 3), p + (q - p) * (2.0 / 3), p)
        lastControl = q
      } while scanner.hasNumber
    case 0x74:  // t
      repeat {
        let q = reflect(lastControl, about: pos, previous: lastCommand | 0x20, smooth: [0x71, 0x74])
        let p = try point()
        cubic(pos + (q - pos) * (2.0 / 3), p + (q - p) * (2.0 / 3), p)
        lastControl = q
        lastCommand = command
      } while scanner.hasNumber
    case 0x61:  // a
      repeat {
        let rx = abs(try scanner.number())
        let ry = abs(try scanner.number())
        let rotation = try scanner.number() * Double.pi / 180
        let large = try scanner.flag()
        let sweep = try scanner.flag()
        let p = try point()
        if current.isEmpty { current.append(pos) }
        flattenArc(from: pos, to: p, rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep, tolerance) {
          current.append($0)
        }
        pos = p
      } while scanner.hasNumber
      lastControl = nil
    case 0x7a:  // z
      if current.count >= 2, let f = current.first, let l = current.last, f.distance(to: l) <= 1e-9 {
        current.removeLast()
      }
      flush()
      pos = start
      lastControl = nil
    default:
      throw NotchedError(.usage, "SVG path: unknown command \(Character(UnicodeScalar(command)))")
    }
    lastCommand = command
  }
  flush()
  return loops
}

/// The first `d` attribute of a `<path>` in an SVG document, or the text itself when it is not a document.
public func svgPathData(in text: String) throws -> String {
  guard text.contains("<svg") || text.contains("<path") else { return text }
  guard let path = text.range(of: "<path") else { throw NotchedError(.usage, "the SVG has no <path>") }
  let rest = text[path.upperBound...]
  guard let end = rest.firstIndex(of: ">") else { throw NotchedError(.usage, "the SVG's <path> is not closed") }
  let element = rest[..<end]
  for quote in ["\"", "'"] {
    if let d = element.range(of: " d=" + quote) ?? element.range(of: "\nd=" + quote),
      let close = element[d.upperBound...].firstIndex(of: Character(quote))
    {
      return String(element[d.upperBound..<close])
    }
  }
  throw NotchedError(.usage, "the SVG's first <path> has no d attribute")
}

private func reflect<S>(_ control: Point<S>?, about p: Point<S>, previous: UInt8, smooth: [UInt8]) -> Point<S> {
  guard let c = control, smooth.contains(previous) else { return p }
  return Point(x: 2 * p.x - c.x, y: 2 * p.y - c.y)
}

/// Subdivides until both control points lie within `tolerance` of the chord, which bounds the curve's distance from
/// it; appends the points after `a`.
private func flattenCubic<S>(
  _ a: Point<S>, _ b: Point<S>, _ c: Point<S>, _ d: Point<S>, _ tolerance: Double, depth: Int,
  _ emit: (Point<S>) -> Void
) {
  func distance(_ p: Point<S>) -> Double {
    let e = d - a
    let l = e.length
    guard l > 1e-12 else { return p.distance(to: a) }
    return abs(cross(e.dx, e.dy, p.x - a.x, p.y - a.y)) / l
  }
  if depth >= 24 || max(distance(b), distance(c)) <= tolerance {
    emit(d)
    return
  }
  func mid(_ p: Point<S>, _ q: Point<S>) -> Point<S> { Point(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2) }
  let ab = mid(a, b)
  let bc = mid(b, c)
  let cd = mid(c, d)
  let abc = mid(ab, bc)
  let bcd = mid(bc, cd)
  let m = mid(abc, bcd)
  flattenCubic(a, ab, abc, m, tolerance, depth: depth + 1, emit)
  flattenCubic(m, bcd, cd, d, tolerance, depth: depth + 1, emit)
}

/// An elliptical arc by the SVG endpoint parameterisation (SVG 1.1, appendix F.6.5), sampled so each chord's sagitta
/// is within `tolerance`; appends the points after the start.
private func flattenArc<S>(
  from p0: Point<S>, to p1: Point<S>, rx rx0: Double, ry ry0: Double, rotation phi: Double, large: Bool, sweep: Bool,
  _ tolerance: Double, _ emit: (Point<S>) -> Void
) {
  guard rx0 > 0, ry0 > 0, p0.distance(to: p1) > 1e-12 else {
    emit(p1)
    return
  }
  let cp = cos(phi)
  let sp = sin(phi)
  let dx = (p0.x - p1.x) / 2
  let dy = (p0.y - p1.y) / 2
  let x1 = cp * dx + sp * dy
  let y1 = -sp * dx + cp * dy
  var rx = rx0
  var ry = ry0
  let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
  if lambda > 1 {
    rx *= lambda.squareRoot()
    ry *= lambda.squareRoot()
  }
  let num = max(0, rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1)
  let den = rx * rx * y1 * y1 + ry * ry * x1 * x1
  var k = den > 0 ? (num / den).squareRoot() : 0
  if large == sweep { k = -k }
  let cxp = k * rx * y1 / ry
  let cyp = -k * ry * x1 / rx
  let cx = cp * cxp - sp * cyp + (p0.x + p1.x) / 2
  let cy = sp * cxp + cp * cyp + (p0.y + p1.y) / 2
  func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
    atan2(ux * vy - uy * vx, ux * vx + uy * vy)
  }
  let theta1 = angle(1, 0, (x1 - cxp) / rx, (y1 - cyp) / ry)
  var delta = angle((x1 - cxp) / rx, (y1 - cyp) / ry, (-x1 - cxp) / rx, (-y1 - cyp) / ry)
  if !sweep && delta > 0 { delta -= 2 * Double.pi }
  if sweep && delta < 0 { delta += 2 * Double.pi }
  let r = max(rx, ry)
  let step = 2 * acos(max(-1, 1 - tolerance / r))
  let n = max(1, Int((abs(delta) / step).rounded(.up)))
  for i in 1...n {
    let t = theta1 + delta * Double(i) / Double(n)
    let ex = rx * cos(t)
    let ey = ry * sin(t)
    emit(i == n ? p1 : Point(x: cp * ex - sp * ey + cx, y: sp * ex + cp * ey + cy))
  }
}

/// Reads path data: commands, numbers (with signs and exponents, separated by spaces, commas, or nothing), and arc
/// flags.
private struct PathScanner {
  let b: [UInt8]
  var i = 0
  init(_ bytes: [UInt8]) { b = bytes }

  mutating func skip() {
    while i < b.count, b[i] == 0x20 || b[i] == 0x2c || b[i] == 0x09 || b[i] == 0x0a || b[i] == 0x0d { i += 1 }
  }

  var hasNumber: Bool {
    mutating get {
      skip()
      guard i < b.count else { return false }
      let c = b[i]
      return (c >= 0x30 && c <= 0x39) || c == 0x2d || c == 0x2b || c == 0x2e
    }
  }

  /// The next command letter; nil at the end. A number where a command should be repeats the previous command
  /// (a move-to's repeats are line-tos, handled by the caller).
  mutating func command(after previous: UInt8) throws -> UInt8? {
    skip()
    guard i < b.count else { return nil }
    let c = b[i]
    if (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a) {
      i += 1
      return c
    }
    guard previous != 0, hasNumber else { throw NotchedError(.usage, "SVG path: expected a command at byte \(i)") }
    return previous == 0x4d ? 0x4c : (previous == 0x6d ? 0x6c : previous)
  }

  mutating func number() throws -> Double {
    skip()
    let s = i
    if i < b.count, b[i] == 0x2d || b[i] == 0x2b { i += 1 }
    var digits = false
    while i < b.count, b[i] >= 0x30 && b[i] <= 0x39 {
      i += 1
      digits = true
    }
    if i < b.count, b[i] == 0x2e {
      i += 1
      while i < b.count, b[i] >= 0x30 && b[i] <= 0x39 {
        i += 1
        digits = true
      }
    }
    if digits, i < b.count, b[i] == 0x65 || b[i] == 0x45 {
      var j = i + 1
      if j < b.count, b[j] == 0x2d || b[j] == 0x2b { j += 1 }
      if j < b.count, b[j] >= 0x30 && b[j] <= 0x39 {
        i = j
        while i < b.count, b[i] >= 0x30 && b[i] <= 0x39 { i += 1 }
      }
    }
    guard digits, let v = Double(String(decoding: b[s..<i], as: UTF8.self)), v.isFinite else {
      throw NotchedError(.usage, "SVG path: expected a number at byte \(s)")
    }
    return v
  }

  /// An arc flag: a single 0 or 1, which may run straight into the next number.
  mutating func flag() throws -> Bool {
    skip()
    guard i < b.count, b[i] == 0x30 || b[i] == 0x31 else {
      throw NotchedError(.usage, "SVG path: expected an arc flag")
    }
    i += 1
    return b[i - 1] == 0x31
  }
}
