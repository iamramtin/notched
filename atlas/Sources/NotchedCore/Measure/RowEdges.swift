// Row-wise edge measurement from photos of a target (Shot's camera method). The target is a white field above and
// around the cut-out's lower part, with fiducials, white squares at known panel positions, in two lines below it.
// The fiducials give a homography from panel pixels to photo pixels; along each panel row the photo's brightness is
// integrated across the edge, which places the edge to a fraction of a pixel under symmetric blur.
//
// Sampling per row is accurate on the straight sides but biased where a corner curves within a row: see
// ContourEdges.swift for sampling along the contour normal, and Target.swift for fiducials on three sides.

public let rowTargetFiducialSide = 8  // panel pixels
public let rowTargetFiducialsPerLine = 5
public let rowTargetFiducialSpacing = 64.0  // panel pixels, along each line, centred on the cut-out
public let rowTargetFiducialLineGap = 32.0  // panel pixels, between the two lines

public enum MeasureError: Error, Equatable, Sendable {
  case fiducials(found: Int, expected: Int)
  /// The fiducials do not fix a homography.
  case singular
  /// White and black are too close to read an edge.
  case flatEdge(String)
  /// An input is outside what the method accepts.
  case input(String)
  /// The evidence does not support a measurement.
  case evidence(String)

  public var notchedError: NotchedError {
    switch self {
    case .fiducials(let found, let expected):
      return NotchedError(.profile, "found \(found) fiducials, expected \(expected)")
    case .singular: return NotchedError(.profile, "the fiducials do not fix a homography")
    case .flatEdge(let s): return NotchedError(.profile, "no edge contrast at \(s)")
    case .input(let s): return NotchedError(.usage, s)
    case .evidence(let s): return NotchedError(.profile, s)
    }
  }
}

/// The two-line target in panel pixels: the white field (above the cut-out's bottom and 32 px wider each side) and
/// the fiducials, top line first, each line left to right.
public struct RowTargetLayout: Equatable, Sendable {
  public let field: PixelRect
  public let fiducials: [Point<PanelPixels>]
}

public func rowTargetLayout(bounds b: PixelRect, rows: Int, panelWidth: Int) -> RowTargetLayout {
  let left = max(0, b.x - 32)
  let right = min(panelWidth, b.x + b.width + 32)
  let field = PixelRect(x: left, y: 0, width: right - left, height: rows + 9)
  let centre = Double(b.x) + Double(b.width) / 2
  var fiducials: [Point<PanelPixels>] = []
  for line in [Double(rows) + 40, Double(rows) + 40 + rowTargetFiducialLineGap] {
    for k in -2...2 { fiducials.append(Point(x: centre + Double(k) * rowTargetFiducialSpacing, y: line)) }
  }
  return RowTargetLayout(field: field, fiducials: fiducials)
}

/// The two-line target's fiducials in a photo, in the layout's order. The field is the largest bright region and is
/// dropped; of the rest, those within half to twice the median area are fiducials. The photo must be upright.
public func findRowFiducials(_ photo: Luma, expected: Int = rowTargetFiducialsPerLine * 2) throws -> [Point<
  PhotoPixels
>] {
  let luma = smoothed(photo, radius: 3)
  let blobs = brightBlobs(luma, threshold: otsuThreshold(luma.pixels)).sorted { $0.area > $1.area }
  let others = Array(blobs.dropFirst())
  guard !others.isEmpty else { throw MeasureError.fiducials(found: 0, expected: expected) }
  let areas = others.map(\.area).sorted()
  let med = Double(areas[areas.count / 2])
  let fiducials = others.filter { Double($0.area) >= med * 0.5 && Double($0.area) <= med * 2 }
  guard fiducials.count == expected else { throw MeasureError.fiducials(found: fiducials.count, expected: expected) }
  let byHeight = fiducials.sorted { $0.centre.y < $1.centre.y }
  let perLine = expected / 2
  let top = byHeight.prefix(perLine).sorted { $0.centre.x < $1.centre.x }
  let bottom = byHeight.suffix(perLine).sorted { $0.centre.x < $1.centre.x }
  return (top + bottom).map(\.centre)
}

/// One photo's edges: per row [left, right] in panel pixels, the bottom edge in rows, and the homography's RMS.
public struct PhotoRowEdges: Equatable, Sendable {
  public let rows: [[Double]]
  public let bottom: Double
  public let homographyRMS: Double
}

private func normalise(_ v: Double, black: Double, white: Double) -> Double {
  min(1, max(0, (v - black) / (white - black)))
}

/// Measures every row's edges and the bottom edge of one photo. `h` maps panel pixels to photo pixels. Each row's
/// window is centred on the start mask's edges: 12 px either side, 8 samples per panel pixel, 5 sub-rows, each
/// normalised by its own white and black from the window's ends.
public func measurePhotoRows(
  _ luma: Luma, homography h: Homography<PanelPixels, PhotoPixels>, homographyRMS: Double, start: RowMask,
  bounds b: PixelRect, rows: Int
) throws -> PhotoRowEdges {
  let reach = 12.0
  let steps = 8
  let subRows = [0.1, 0.3, 0.5, 0.7, 0.9]
  let count = Int(2 * reach) * steps
  let ends = 4 * steps
  var out: [[Double]] = []
  for y in 0..<start.rows.count {
    let span = start.rows[y]
    guard span.count >= 2 else {
      out.append([0, 0])
      continue
    }
    var edges: [Double] = []
    for side in [0, 1] {
      let a = span[side] - reach
      let z = span[side] + reach
      var widths: [Double] = []
      for s in subRows {
        var values: [Double] = []
        for k in 0..<count {
          let x = a + (Double(k) + 0.5) / Double(steps)
          values.append(luma.sample(h.apply(Point(x: x, y: Double(y) + s))))
        }
        let atStart = median(Array(values.prefix(ends)))
        let atEnd = median(Array(values.suffix(ends)))
        let (white, black) = side == 0 ? (atStart, atEnd) : (atEnd, atStart)
        guard white - black > 0.05 else { throw MeasureError.flatEdge("row \(y) \(side == 0 ? "left" : "right")") }
        widths.append(values.reduce(0.0) { $0 + normalise($1, black: black, white: white) } / Double(steps))
      }
      let whiteWidth = widths.reduce(0, +) / Double(widths.count)
      edges.append(side == 0 ? a + whiteWidth : z - whiteWidth)
    }
    out.append(edges)
  }
  let centre = Double(b.x) + Double(b.width) / 2
  let top = Double(rows) - reach
  let end = Double(rows) + 8
  let depth = Int((end - top) * Double(steps))
  var bottoms: [Double] = []
  for k in -2...2 {
    let x = (centre + Double(k)).rounded(.down) + 0.5
    var values: [Double] = []
    for i in 0..<depth {
      let y = top + (Double(i) + 0.5) / Double(steps)
      values.append(luma.sample(h.apply(Point(x: x, y: y))))
    }
    let black = median(Array(values.prefix(4 * steps)))
    let white = median(Array(values.suffix(4 * steps)))
    guard white - black > 0.05 else { throw MeasureError.flatEdge("bottom") }
    let whiteDepth = values.reduce(0.0) { $0 + normalise($1, black: black, white: white) } / Double(steps)
    bottoms.append(end - whiteDepth)
  }
  return PhotoRowEdges(rows: out, bottom: bottoms.reduce(0, +) / Double(bottoms.count), homographyRMS: homographyRMS)
}

/// The row measurement over one or more photos.
public struct RowMeasurement: Sendable {
  public let mask: RowMask
  /// Per row: left, right; max minus min across the photos.
  public let spreads: [[Double]]
  /// The bottom edge, in rows from the top, before rounding to whole rows.
  public let bottom: Double
  public let bottomSpread: Double
  /// Per photo, in panel pixels.
  public let homographyRMS: [Double]
  public let fiducials: Int
  public let diagnostics: NotchDiagnostics?
}

/// Measures the cut-out from `photos` (linear luminance, upright) of the two-line target. `start` gives the windows;
/// the mask keeps the start's row count where the bottom edge lies beyond it.
public func measureRows(
  photos: [Luma], start: RowMask, bounds b: PixelRect, rows: Int, panelWidth: Int, panelHeight: Int, model: String,
  updated: String
) throws -> RowMeasurement {
  let layout = rowTargetLayout(bounds: b, rows: rows, panelWidth: panelWidth)
  var perPhoto: [PhotoRowEdges] = []
  for photo in photos {
    let found = try findRowFiducials(photo)
    guard let h = Homography<PanelPixels, PhotoPixels>.fit(from: layout.fiducials, to: found) else {
      throw MeasureError.singular
    }
    let rms = h.reprojectionRMS(from: layout.fiducials, to: found)
    perPhoto.append(try measurePhotoRows(photo, homography: h, homographyRMS: rms, start: start, bounds: b, rows: rows))
  }
  let count = start.rows.count
  var rowsOut: [[Double]] = []
  var spreads: [[Double]] = []
  for y in 0..<count {
    let lefts = perPhoto.map { $0.rows[y][0] }
    let rights = perPhoto.map { $0.rows[y][1] }
    rowsOut.append([median(lefts), median(rights)])
    spreads.append([(lefts.max() ?? 0) - (lefts.min() ?? 0), (rights.max() ?? 0) - (rights.min() ?? 0)])
  }
  let bottoms = perPhoto.map(\.bottom)
  let bottom = median(bottoms)
  let whole = min(count, Int(bottom.rounded(.down)))
  var final = Array(rowsOut.prefix(whole))
  let fraction = bottom - bottom.rounded(.down)
  if fraction > 0.02 && whole < count { final.append(rowsOut[whole] + [min(1, fraction)]) }
  let mask = RowMask(
    model: model, panelWidth: panelWidth, panelHeight: panelHeight, rows: final,
    source: "camera, \(photos.count) photo\(photos.count == 1 ? "" : "s")", updated: updated, confidence: "camera")
  return RowMeasurement(
    mask: mask, spreads: spreads, bottom: bottom, bottomSpread: (bottoms.max() ?? 0) - (bottoms.min() ?? 0),
    homographyRMS: perPhoto.map(\.homographyRMS), fiducials: layout.fiducials.count,
    diagnostics: notchDiagnostics(mask))
}
