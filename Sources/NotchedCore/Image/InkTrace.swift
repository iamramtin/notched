// The outline of a drawn shape in a picture. Portable: reads an `SRGBImage` and nothing else, so tracing runs the
// same on every platform and the decoder stays in the platform adapter.
//
// Each pixel gets an ink coverage from where its colour falls between the ink and the background (the colour that
// fills the rest of the region): exact for ink blended linearly over a flat background, so antialiased edges give
// subpixel positions. Colours off that line (text, a cursor) have no coverage. The contour is the 0.5 level of the
// coverage sampled at pixel centres, found by marching squares with linear interpolation, for the largest area of
// connected ink.

/// An 8-bit sRGB colour.
public struct InkColor: Equatable, Sendable, CustomStringConvertible {
  public let red: UInt8
  public let green: UInt8
  public let blue: UInt8

  public init(red: UInt8, green: UInt8, blue: UInt8) {
    self.red = red
    self.green = green
    self.blue = blue
  }

  /// `RRGGBB` or `#RRGGBB`, sRGB.
  public init(hex text: String) throws {
    let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
    guard digits.utf8.count == 6, digits.utf8.allSatisfy({ $0.isHexDigit }), let v = UInt32(digits, radix: 16) else {
      throw NotchedError(.usage, "ink \(text): use six hex digits, RRGGBB, in sRGB")
    }
    self.init(red: UInt8(v >> 16 & 255), green: UInt8(v >> 8 & 255), blue: UInt8(v & 255))
  }

  var packed: UInt32 { UInt32(red) << 16 | UInt32(green) << 8 | UInt32(blue) }

  init(packed: UInt32) {
    self.init(red: UInt8(packed >> 16 & 255), green: UInt8(packed >> 8 & 255), blue: UInt8(packed & 255))
  }

  /// `rrggbb`, lower case.
  public var description: String {
    let s = String(packed, radix: 16)
    return String(repeating: "0", count: 6 - s.count) + s
  }
}

extension UInt8 {
  fileprivate var isHexDigit: Bool { (48...57).contains(self) || (65...70).contains(self) || (97...102).contains(self) }
}

/// What tracing found.
public struct InkTrace: Equatable, Sendable {
  /// The outer outline of the largest ink area, in the image's pixel coordinates (top-left origin, y down).
  public let loop: [Point<PanelPixels>]
  /// The region searched, in image pixels.
  public let region: PixelRect
  /// How many separate ink areas the region holds; the largest was traced.
  public let blobs: Int
  /// The background colour taken from the region.
  public let background: InkColor
}

/// Throws `usage` unless `tolerance` is a finite number from 0 to 442 (the longest distance between two 8-bit RGB
/// colours, rounded down). Tracing checks it first; a caller that loads a picture checks it before the load.
public func checkInkTolerance(_ tolerance: Double) throws {
  guard tolerance.isFinite, tolerance >= 0, tolerance <= 442 else {
    throw NotchedError(.usage, "ink tolerance must be between 0 and 442")
  }
}

/// Traces the outer outline of the largest area of `ink` in `region` of `image` (the whole image when nil).
///
/// `tolerance` is the largest distance, in 8-bit RGB units, a pixel may lie from the ink colour to count as solid ink,
/// and from the ink-to-background line to count as a blend. Throws `usage` when the region leaves the image, when no
/// pixel is within the tolerance of the ink (naming the nearest colour found), when the ink and the background are
/// too close to tell apart, or when most of the region is fully transparent (flatten the picture onto a solid colour
/// first).
public func traceInk(
  _ image: SRGBImage, ink: InkColor, tolerance: Double, region: PixelRect? = nil
) throws -> InkTrace {
  try checkInkTolerance(tolerance)
  let area = region ?? PixelRect(x: 0, y: 0, width: image.width, height: image.height)
  // by subtraction, so that a region of huge values is refused instead of overflowing a sum
  guard area.width > 0, area.height > 0, area.x >= 0, area.y >= 0, area.x <= image.width, area.y <= image.height,
    area.width <= image.width - area.x, area.height <= image.height - area.y
  else {
    throw NotchedError(.usage, "region \(regionText(area)) must lie inside the \(image.width)×\(image.height) image")
  }
  let w = area.width
  let h = area.height
  let tol2 = tolerance * tolerance
  let (ir, ig, ib) = (Double(ink.red), Double(ink.green), Double(ink.blue))
  let rgba = image.rgba
  func offset(_ x: Int, _ y: Int) -> Int { ((area.y + y) * image.width + area.x + x) * 4 }

  // the nearest colour to the ink, whether any pixel is solid ink, and the colours that are not
  var nearest = Double.infinity
  var nearestColor: UInt32 = 0
  var core = [Bool](repeating: false, count: w * h)
  var coreCount = 0
  var histogram: [UInt32: Int] = [:]
  var transparent = 0
  for y in 0..<h {
    for x in 0..<w {
      let o = offset(x, y)
      guard rgba[o + 3] != 0 else {
        transparent += 1
        continue
      }
      let (r, g, b) = (Double(rgba[o]), Double(rgba[o + 1]), Double(rgba[o + 2]))
      let d2 = (r - ir) * (r - ir) + (g - ig) * (g - ig) + (b - ib) * (b - ib)
      let packed = UInt32(rgba[o]) << 16 | UInt32(rgba[o + 1]) << 8 | UInt32(rgba[o + 2])
      if d2 < nearest || (d2 == nearest && packed < nearestColor) {
        nearest = d2
        nearestColor = packed
      }
      if d2 <= tol2 {
        core[y * w + x] = true
        coreCount += 1
      } else {
        histogram[packed, default: 0] += 1
      }
    }
  }
  // transparent pixels are skipped, so a shape on a transparent background would have no background colour to compare
  // with and its antialiased edges would count as ink: refused, with the way out
  guard transparent * 2 <= w * h else { throw NotchedError(.usage, transparentBackground) }
  guard coreCount > 0 else {
    let found =
      nearest.isFinite
      ? "; nearest is \(InkColor(packed: nearestColor)) at \(Int(nearest.squareRoot().rounded()))"
      : "; the region has no opaque pixel"
    throw NotchedError(
      .usage, "no pixel within \(numberText(tolerance)) of \(ink) in region \(regionText(area))\(found)")
  }
  guard let top = histogram.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) else {
    // no opaque colour but the ink's: some of the region is transparent, which is then the background
    if transparent > 0 { throw NotchedError(.usage, transparentBackground) }
    throw NotchedError(
      .usage, "the whole region is within \(numberText(tolerance)) of \(ink): no background to compare")
  }
  let background = InkColor(packed: top.key)
  let (dr, dg, db) = (Double(background.red) - ir, Double(background.green) - ig, Double(background.blue) - ib)
  let span2 = dr * dr + dg * dg + db * db
  guard span2 >= 4 * tol2, span2 > 0 else {
    throw NotchedError(
      .usage, "ink \(ink) and background \(background) are closer than twice the tolerance \(numberText(tolerance))")
  }

  // coverage: where the colour lies between the ink (1) and the background (0), if it lies on that line
  var coverage = [Double](repeating: 0, count: w * h)
  for y in 0..<h {
    for x in 0..<w {
      let i = y * w + x
      if core[i] {
        coverage[i] = 1
        continue
      }
      let o = offset(x, y)
      guard rgba[o + 3] != 0 else { continue }
      let (cr, cg, cb) = (Double(rgba[o]) - ir, Double(rgba[o + 1]) - ig, Double(rgba[o + 2]) - ib)
      let t = min(1, max(0, (cr * dr + cg * dg + cb * db) / span2))
      let (er, eg, eb) = (cr - t * dr, cg - t * dg, cb - t * db)
      if er * er + eg * eg + eb * eb <= tol2 { coverage[i] = 1 - t }
    }
  }

  // ink areas: 8-connected pixels at half coverage or more that hold some solid ink; the largest wins, the first in
  // reading order on a tie
  var label = [Int32](repeating: -1, count: w * h)
  var best: (label: Int32, size: Int) = (-1, 0)
  var blobs = 0
  var next: Int32 = 0
  var stack: [Int] = []
  for start in 0..<(w * h) where coverage[start] >= 0.5 && label[start] < 0 {
    var size = 0
    var solid = false
    label[start] = next
    stack.append(start)
    while let p = stack.popLast() {
      size += 1
      solid = solid || core[p]
      let (px, py) = (p % w, p / w)
      for ny in max(0, py - 1)...min(h - 1, py + 1) {
        for nx in max(0, px - 1)...min(w - 1, px + 1) {
          let q = ny * w + nx
          if coverage[q] >= 0.5 && label[q] < 0 {
            label[q] = next
            stack.append(q)
          }
        }
      }
    }
    if solid {
      blobs += 1
      if size > best.size { best = (next, size) }
    }
    next += 1
  }
  guard best.label >= 0 else { throw NotchedError(.usage, "no ink area in region \(regionText(area))") }

  // the field for the chosen area: its own pixels, and the fainter pixels that touch it
  var field = [Double](repeating: 0, count: w * h)
  for y in 0..<h {
    for x in 0..<w {
      let i = y * w + x
      if label[i] == best.label {
        field[i] = coverage[i]
      } else if coverage[i] > 0 && coverage[i] < 0.5 {
        for ny in max(0, y - 1)...min(h - 1, y + 1) {
          for nx in max(0, x - 1)...min(w - 1, x + 1) where label[ny * w + nx] == best.label {
            field[i] = coverage[i]
          }
        }
      }
    }
  }
  // holes: what the area does not hold and the region's left, right, and bottom edges cannot reach is inside the shape,
  // including a cavity open only at the top edge, which is where the notch is
  var reached = [Bool](repeating: false, count: w * h)
  var frontier: [Int] = []
  func reach(_ i: Int) {
    if label[i] != best.label && !reached[i] {
      reached[i] = true
      frontier.append(i)
    }
  }
  for y in 0..<h {
    reach(y * w)
    reach(y * w + w - 1)
  }
  for x in 0..<w { reach((h - 1) * w + x) }
  while let p = frontier.popLast() {
    let (px, py) = (p % w, p / w)
    if px > 0 { reach(p - 1) }
    if px < w - 1 { reach(p + 1) }
    if py > 0 { reach(p - w) }
    if py < h - 1 { reach(p + w) }
  }
  for i in 0..<(w * h) where label[i] != best.label && !reached[i] { field[i] = 1 }
  let loop = outerContour(of: field, width: w, height: h).map {
    Point<PanelPixels>(x: Double(area.x) + $0.x, y: Double(area.y) + $0.y)
  }
  return InkTrace(loop: loop, region: area, blobs: blobs, background: background)
}

/// The message when the region's background is transparent, which tracing does not read.
private let transparentBackground = "the background is transparent; flatten the picture onto a solid colour first"

/// The text `X,Y,W,H` of a region.
public func regionText(_ r: PixelRect) -> String { "\(r.x),\(r.y),\(r.width),\(r.height)" }

private func numberText(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }

/// The longest 0.5 level line of `field` (values at pixel centres, zero outside the grid), as points in grid pixel
/// coordinates. Saddle cells join their inside corners when the cell's mean is half or more.
private func outerContour(of field: [Double], width w: Int, height h: Int) -> [(x: Double, y: Double)] {
  // samples run over -1...w and -1...h so the shape closes at the grid's border
  let gw = w + 2
  func value(_ i: Int, _ j: Int) -> Double {
    i < 0 || j < 0 || i >= w || j >= h ? 0 : field[j * w + i]
  }
  func horizontal(_ i: Int, _ j: Int) -> Int { 2 * ((j + 1) * gw + i + 1) }
  func vertical(_ i: Int, _ j: Int) -> Int { 2 * ((j + 1) * gw + i + 1) + 1 }
  var successor: [Int: Int] = [:]
  var position: [Int: (x: Double, y: Double)] = [:]

  for cj in -1..<h {
    for ci in -1..<w {
      // clockwise from the top-left: corners, and the edge between each corner and the next
      let corners = [(ci, cj), (ci + 1, cj), (ci + 1, cj + 1), (ci, cj + 1)]
      let edges = [horizontal(ci, cj), vertical(ci + 1, cj), horizontal(ci, cj + 1), vertical(ci, cj)]
      let values = corners.map { value($0.0, $0.1) }
      var crossings: [(edge: Int, entering: Bool)] = []
      for k in 0..<4 {
        let a = values[k]
        let b = values[(k + 1) % 4]
        guard (a >= 0.5) != (b >= 0.5) else { continue }
        let t = (0.5 - a) / (b - a)
        let (p, q) = (corners[k], corners[(k + 1) % 4])
        position[edges[k]] = (
          x: Double(p.0) + 0.5 + t * Double(q.0 - p.0), y: Double(p.1) + 0.5 + t * Double(q.1 - p.1)
        )
        crossings.append((edges[k], b >= 0.5))
      }
      guard !crossings.isEmpty else { continue }
      let joined = values.reduce(0, +) / 4 >= 0.5
      for (k, c) in crossings.enumerated() where c.entering {
        // 2 crossings: the other one; 4: the neighbour on the side that keeps the inside together or apart
        let partner = crossings.count == 2 ? 1 - k : (joined ? (k + 3) % 4 : (k + 1) % 4)
        successor[c.edge] = crossings[partner].edge
      }
    }
  }

  var seen = Set<Int>()
  var best: [(x: Double, y: Double)] = []
  var bestArea = 0.0
  for start in successor.keys.sorted() where !seen.contains(start) {
    var points: [(x: Double, y: Double)] = []
    var e = start
    while !seen.contains(e), let p = position[e] {
      seen.insert(e)
      points.append(p)
      guard let n = successor[e] else { break }
      e = n
    }
    var twice = 0.0
    for i in points.indices {
      let (a, b) = (points[i], points[(i + 1) % points.count])
      twice += a.x * b.y - b.x * a.y
    }
    if abs(twice) > bestArea {
      bestArea = abs(twice)
      best = points
    }
  }
  return best
}
