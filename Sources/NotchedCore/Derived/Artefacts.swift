// The derived artefacts of a profile: the coverage raster for a display mode, row spans, and an SVG path.
import Foundation

/// A display mode's framebuffer size.
public struct DisplayMode: Equatable, Hashable, Sendable, CustomStringConvertible {
  public var width: Int
  public var height: Int
  public init(width: Int, height: Int) {
    self.width = width
    self.height = height
  }
  public var description: String { "\(width)x\(height)" }

  /// Parses `3024x1964`.
  public init?(_ text: String) {
    let parts = text.lowercased().split(separator: "x")
    guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]), w > 0, h > 0 else { return nil }
    self.init(width: w, height: h)
  }
}

/// The fraction of each framebuffer pixel the cut-out covers, in one display mode.
public struct CoverageRaster: Equatable, Sendable {
  /// The framebuffer pixels the cut-out can touch, origin at the framebuffer's top-left.
  public let bounds: PixelRect
  /// Row-major over `bounds`, 0 to 1: the exact area of each pixel inside the contour, or the profile's listed
  /// measured coverage where it has some.
  public let values: [Double]
  /// Whether the framebuffer is the panel's own size, so each value is one panel pixel's coverage.
  public let native: Bool
  public let derivation: Derivation

  /// `values` as 8-bit alpha (255 fully covered), and the largest rounding error that introduces (0.5 / 255).
  public var alpha: (bytes: [UInt8], maxError: Double) {
    (values.map { UInt8(($0 * 255).rounded()) }, 0.5 / 255)
  }

  public func value(x: Int, y: Int) -> Double {
    guard x >= bounds.x, x < bounds.maxX, y >= bounds.y, y < bounds.maxY else { return 0 }
    return values[(y - bounds.y) * bounds.width + (x - bounds.x)]
  }
}

/// The framebuffer of `mode` as a coverage raster: the contour's exact area at every pixel, and where the profile
/// lists measured coverage, the listed value in place of the contour's at that panel pixel. In a mode other than the
/// panel's own size, macOS resamples the framebuffer onto the panel, so a framebuffer pixel's value is the share of
/// its area, mapped onto the panel, that the cut-out covers; a listed panel pixel's difference from the contour's
/// exact area is spread evenly over that pixel, so at the panel's own size the listed value is the result.
///
/// Values are clamped to 0 through 1. The bounds hold the contour's pixels and every listed pixel with a value
/// above 0. The derivation gains `measuredPixels`, the number of listed pixels, only when the profile lists any.
public func coverageRaster(_ profile: Profile, mode: DisplayMode) throws -> CoverageRaster {
  let contour = try contourRaster(profile, mode: mode)
  guard let listed = profile.coverage, !listed.isEmpty else { return contour }
  let sx = Double(mode.width) / Double(profile.key.panelWidth)
  let sy = Double(mode.height) / Double(profile.key.panelHeight)
  let framebuffer = PixelRect(x: 0, y: 0, width: mode.width, height: mode.height)
  let panelMode = DisplayMode(width: profile.key.panelWidth, height: profile.key.panelHeight)
  let exact = mode == panelMode ? contour : try contourRaster(profile, mode: panelMode)

  func footprint(_ c: CoveragePixel) -> PixelRect {
    PixelRect.enclosing(Rect<FramebufferPixels>(x: Double(c.x) * sx, y: Double(c.y) * sy, width: sx, height: sy))
      .intersection(framebuffer)
  }
  var box = contour.bounds
  for c in listed where c.value > 0 {
    let f = footprint(c)
    guard !f.isEmpty else { continue }
    if box.isEmpty {
      box = f
      continue
    }
    let x0 = min(box.x, f.x)
    let y0 = min(box.y, f.y)
    box = PixelRect(x: x0, y: y0, width: max(box.maxX, f.maxX) - x0, height: max(box.maxY, f.maxY) - y0)
  }
  var values = [Double](repeating: 0, count: box.width * box.height)
  for y in contour.bounds.y..<contour.bounds.maxY {
    for x in contour.bounds.x..<contour.bounds.maxX {
      values[(y - box.y) * box.width + (x - box.x)] = contour.value(x: x, y: y)
    }
  }
  for c in listed {
    let difference = c.value - exact.value(x: c.x, y: c.y)
    guard difference != 0 else { continue }
    let x0 = Double(c.x) * sx
    let y0 = Double(c.y) * sy
    let f = footprint(c).intersection(box)
    guard !f.isEmpty else { continue }
    for y in f.y..<f.maxY {
      let h = min(y0 + sy, Double(y + 1)) - max(y0, Double(y))
      for x in f.x..<f.maxX {
        let w = min(x0 + sx, Double(x + 1)) - max(x0, Double(x))
        if w > 0 && h > 0 { values[(y - box.y) * box.width + (x - box.x)] += difference * w * h }
      }
    }
  }
  var parameters = contour.derivation.parameters
  parameters["measuredPixels"] = .integer(listed.count)
  return CoverageRaster(
    bounds: box, values: values.map { min(1, max(0, $0)) }, native: contour.native,
    derivation: Derivation(profile: profile, operation: "coverage-raster/1", parameters: parameters))
}

/// The coverage of `mode`'s framebuffer as an 8-bit greyscale PNG.
public struct CoveragePNG: Equatable, Sendable {
  /// The PNG file: the framebuffer's width and height, one byte per pixel.
  public let bytes: [UInt8]
  public let derivation: Derivation
}

/// The coverage raster of `mode` as a greyscale PNG the size of the framebuffer: each pixel is the coverage times 255,
/// rounded, so 0 is uncovered and 255 fully covered, and every pixel outside the raster's bounds is 0. The value is
/// data, not a colour. The bytes are those of `GreyscalePNG.encode`, the same on every platform.
///
/// Throws what `coverageRaster` throws: a profile with no contour has no picture.
public func coveragePNG(_ profile: Profile, mode: DisplayMode) throws -> CoveragePNG {
  let raster = try coverageRaster(profile, mode: mode)
  var levels = [UInt8](repeating: 0, count: mode.width * mode.height)
  let b = raster.bounds
  let alpha = raster.alpha.bytes
  for y in b.y..<b.maxY {
    for x in b.x..<b.maxX { levels[y * mode.width + x] = alpha[(y - b.y) * b.width + (x - b.x)] }
  }
  return CoveragePNG(
    bytes: GreyscalePNG.encode(width: mode.width, height: mode.height, levels: levels),
    derivation: Derivation(
      profile: profile, operation: "coverage-png/1",
      parameters: ["framebufferWidth": .integer(mode.width), "framebufferHeight": .integer(mode.height)]))
}

/// The contour alone rasterised by exact area onto the framebuffer of `mode`, whatever coverage the profile lists.
func contourRaster(_ profile: Profile, mode: DisplayMode) throws -> CoverageRaster {
  try requireSealed(profile)
  try requireContour(profile)
  let sx = Double(mode.width) / Double(profile.key.panelWidth)
  let sy = Double(mode.height) / Double(profile.key.panelHeight)
  let toFramebuffer = Transform<PanelPixels, FramebufferPixels>.scale(sx, sy)
  let polygon = profile.polygon.map(toFramebuffer.apply)
  let xs = polygon.map(\.x)
  let ys = polygon.map(\.y)
  let box = PixelRect.enclosing(
    Rect<FramebufferPixels>(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
  )
  .intersection(PixelRect(x: 0, y: 0, width: mode.width, height: mode.height))
  let derivation = Derivation(
    profile: profile, operation: "coverage-raster/1",
    parameters: ["framebufferWidth": .integer(mode.width), "framebufferHeight": .integer(mode.height)])
  return CoverageRaster(
    bounds: box, values: rasterize(polygon, bounds: box),
    native: mode.width == profile.key.panelWidth && mode.height == profile.key.panelHeight, derivation: derivation)
}

/// One panel row of the cut-out: the covered span `[left, right)` in panel pixels, fractional at the edges, as the
/// mean of the edges over the covered part of the row's height, and the fraction of the row's height covered.
public struct RowSpan: Equatable, Sendable {
  public let row: Int
  public let left: Double
  public let right: Double
  public let rowCoverage: Double
}

public struct RowSpans: Equatable, Sendable {
  public let rows: [RowSpan]
  public let derivation: Derivation
}

/// The profile's contour as row spans in panel pixels; listed measured coverage does not enter. Each row must be one run of covered pixels around a fully covered
/// column (for the bottom row, a column covered as fully as any in the row); otherwise the row has no span form and
/// this throws.
public func rowSpans(_ profile: Profile) throws -> RowSpans {
  let raster = try contourRaster(
    profile, mode: DisplayMode(width: profile.key.panelWidth, height: profile.key.panelHeight))
  let b = raster.bounds
  var rows: [RowSpan] = []
  for y in b.y..<b.maxY {
    let line = (0..<b.width).map { raster.values[(y - b.y) * b.width + $0] }
    guard let peak = line.max(), peak > 1e-9 else { continue }
    // the centre column: the middle of the columns at the row's peak coverage
    let full = line.indices.filter { abs(line[$0] - peak) < 1e-9 }
    let c = full[full.count / 2]
    var lo = c
    var hi = c
    while lo > 0, line[lo - 1] > 1e-12 { lo -= 1 }
    while hi < line.count - 1, line[hi + 1] > 1e-12 { hi += 1 }
    if line[..<lo].contains(where: { $0 > 1e-12 }) || line[(hi + 1)...].contains(where: { $0 > 1e-12 }) {
      throw NotchedError(.profile, "row \(y) is covered in more than one run; it has no row-span form")
    }
    let leftArea = line[lo..<c].reduce(0, +)
    let rightArea = line[c...hi].reduce(0, +)
    let cx = Double(b.x + c)
    rows.append(RowSpan(row: y, left: cx - leftArea / peak, right: cx + rightArea / peak, rowCoverage: peak))
  }
  return RowSpans(rows: rows, derivation: Derivation(profile: profile, operation: "row-spans/1", parameters: [:]))
}

public struct SVGPath: Equatable, Sendable {
  /// A complete SVG document, viewBox the panel, y down.
  public let document: String
  /// The path data alone: `M x y L ... Z`.
  public let pathData: String
  public let derivation: Derivation
}

/// The contour as an SVG path in panel pixels, coordinates at 0.001 px.
public func svgPath(_ profile: Profile) throws -> SVGPath {
  try requireSealed(profile)
  try requireContour(profile)
  var d = ""
  for (i, v) in profile.contour.enumerated() {
    d += (i == 0 ? "M" : " L") + " " + (try fixedDecimal(v.x)) + " " + (try fixedDecimal(v.y))
  }
  d += " Z"
  let w = profile.key.panelWidth
  let h = profile.key.panelHeight
  let doc = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(w) \(h)" width="\(w)" height="\(h)">
    <path d="\(d)" fill="black"/>
    </svg>

    """
  return SVGPath(
    document: doc, pathData: d, derivation: Derivation(profile: profile, operation: "svg-path/1", parameters: [:]))
}
