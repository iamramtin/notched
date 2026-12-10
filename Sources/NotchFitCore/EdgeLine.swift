// The edge line: a one-pixel line drawn on the last visible pixels of a display, so that a person can look at the
// real display and judge whether the profile's outline matches where the picture really stops. Pure and
// deterministic: the same profile gives the same bytes on every platform. No UI here; an app colours and marks the
// result.
//
// The visible region V is the panel rectangle, less the outside of each measured corner, less the cut-out. The line is
// V's coverage less the coverage of V eroded by 1 px, so it is exactly the band 1 px wide inside V's boundary, with
// the exact area of each pixel in that band as its alpha. Where the profile lists measured coverage, the listed value
// replaces the derived coverage of the cut-out at that pixel. Only the panel's own pixel grid is judged: the edge of
// a scaled mode is resampled by macOS, and neither the coverage model of `coverageRaster` nor any other models the
// resampled panel edge and corners, so a scaled mode is refused (`edgeLineModeProblem`).
import Foundation
import NotchedCore

/// How the edge line is drawn.
public enum EdgeLineStyle: String, Sendable, CaseIterable {
  /// One pixel wide, with partly covered pixels at partial alpha: the line to judge by.
  case crisp
  /// The crisp line widened with a soft falloff: to find the outline, never to judge by.
  case glow

  /// Whether a person may judge a profile by a line drawn this way.
  public var forJudging: Bool { self == .crisp }

  /// The same choice as the visual-check record names it.
  public var visualCheckStyle: VisualCheckStyle { self == .crisp ? .crisp : .glow }
}

/// One named stretch of the outline, for colouring, marking, or naming it on screen.
public struct EdgeSegment: Equatable, Sendable {
  /// The visual-check segment this stretch is, or nil for a stretch the record has no name for: the panel's left,
  /// right, and bottom edges. A hole's ring is `cutout-ring`.
  public let name: VisualCheckSegment?
  /// A short plain name for the stretch, such as `left edge` or `corner-top-right`.
  public let label: String
  /// The index of the loop in `EdgeLineImage.loops` that holds the stretch.
  public let loop: Int
  /// Indices into `EdgeLineImage.outline` of the stretch's vertices, ends included. Neighbouring stretches share the
  /// vertex where they meet. An unmeasured corner is the single vertex of the square corner.
  public let range: ClosedRange<Int>
  /// True for a panel corner the profile does not measure: its outline is a square corner, nothing guessed, and an
  /// app should draw it differently (dashed) and say so.
  public let unmeasured: Bool
  /// The panel pixels the stretch's vertices touch, one pixel more on every side, within the panel.
  public let bounds: PixelRect
}

/// The edge line of one profile in one display mode.
public struct EdgeLineImage: Equatable, Sendable {
  /// The panel's size in pixels, which is the size of the image.
  public let width: Int
  public let height: Int
  /// Row-major from the top-left pixel, one byte per pixel: 0 where the line is absent, 255 where it fully covers
  /// the pixel, and between by area.
  public let alpha: [UInt8]
  public let style: EdgeLineStyle
  /// Whether a person may judge the profile by this line: true for crisp, false for glow.
  public var forJudging: Bool { style.forJudging }
  /// The outline of the visible region in panel pixels, every loop closed: the last vertex of a loop repeats its
  /// first. The first loop is the panel's border; later loops are holes.
  public let outline: [Point<PanelPixels>]
  /// The range of `outline` each loop takes.
  public let loops: [Range<Int>]
  /// The named stretches of the outline, in tracing order. A cut-out in the top edge leaves the top edge in two
  /// stretches, both named `top-edge`.
  public let segments: [EdgeSegment]
  public let profileID: String
  public let profileDigest: String

  /// The corners the profile does not measure, in the order the schema lists them.
  public var unmeasuredCorners: [PanelCornerName] {
    segments.filter(\.unmeasured).compactMap { segment in
      PanelCornerName.allCases.first { $0.segmentName == segment.name }
    }
  }

  public func value(x: Int, y: Int) -> UInt8 {
    guard x >= 0, x < width, y >= 0, y < height else { return 0 }
    return alpha[y * width + x]
  }
}

extension PanelCornerName {
  /// The visual-check segment of this corner.
  public var segmentName: VisualCheckSegment {
    switch self {
    case .topLeft: return .cornerTopLeft
    case .topRight: return .cornerTopRight
    case .bottomRight: return .cornerBottomRight
    case .bottomLeft: return .cornerBottomLeft
    }
  }
}

/// Why a display mode is not one to judge by.
public struct EdgeLineModeProblem: Equatable, Sendable, Error {
  public let mode: DisplayMode
  /// The panel's own pixel grid, the one mode that is judged.
  public let native: DisplayMode
  /// Always true: a scaled mode is refused, not judged with a caveat.
  public let refusesJudging = true

  /// Names the mode and the one to choose.
  public var message: String {
    "display mode \(mode) is scaled: the edge line is judged only at the panel's own \(native); choose that mode"
  }
}

/// The problem with judging the edge line in `mode`, or nil when `mode` is the profile's panel at its own size.
public func edgeLineModeProblem(for mode: DisplayMode, profile: Profile) -> EdgeLineModeProblem? {
  let native = DisplayMode(width: profile.key.panelWidth, height: profile.key.panelHeight)
  return mode == native ? nil : EdgeLineModeProblem(mode: mode, native: native)
}

/// One line for the screen that names what the line is of: the profile's id, status, and the start of its digest,
/// with a note when the status is not authoritative.
public func edgeLineHeader(_ profile: Profile, digestCharacters: Int = 16) -> String {
  let hex = profile.digest.hasPrefix("sha256:") ? String(profile.digest.dropFirst(7)) : profile.digest
  let note = profile.status.isAuthoritative ? "" : ", not authoritative"
  return "\(profile.id) | status \(profile.status.rawValue)\(note) | digest \(hex.prefix(digestCharacters))"
}

/// The crisp edge line of `profile` in `mode`, which must be the panel's own size.
///
/// Throws a `usage` error naming the mode for a scaled one, and a `profile` error for a profile whose digest does not
/// match its content, whose cut-out contour is not usable, or whose corner outline has fewer than two vertices.
public func edgeLine(_ profile: Profile, mode: DisplayMode) throws -> EdgeLineImage {
  try renderEdgeLine(profile, mode: mode, style: .crisp)
}

/// The edge line widened with a soft falloff: the crisp line blurred by a binomial kernel 9 px wide, scaled so the
/// line itself stays at full alpha. Not for judging (`forJudging` is false); same checks as `edgeLine`.
public func edgeLineGlow(_ profile: Profile, mode: DisplayMode) throws -> EdgeLineImage {
  try renderEdgeLine(profile, mode: mode, style: .glow)
}

private func renderEdgeLine(_ profile: Profile, mode: DisplayMode, style: EdgeLineStyle) throws -> EdgeLineImage {
  if let problem = edgeLineModeProblem(for: mode, profile: profile) {
    throw NotchedError(.usage, problem.message)
  }
  guard try profile.computedDigest() == profile.digest else {
    throw NotchedError(.profile, "profile \(profile.id): digest does not match its content; seal it first")
  }
  let width = profile.key.panelWidth
  let height = profile.key.panelHeight
  let bounds = PixelRect(x: 0, y: 0, width: width, height: height)
  let region = try visibleRegion(profile)

  func coverage(_ loop: [Point<PanelPixels>]) -> [Double] {
    loop.count >= 3 ? rasterize(loop, bounds: bounds) : [Double](repeating: 0, count: width * height)
  }
  func open(_ range: Range<Int>) -> [Point<PanelPixels>] { Array(region.points[range].dropLast()) }

  /// The loop moved 1 px inwards. A loop of three points or more that leaves nothing is refused: drawn, it would be a
  /// white screen with no line.
  func inset(_ loop: [Point<PanelPixels>], _ what: String) throws -> [Point<PanelPixels>] {
    let moved = insetLoop(loop, by: 1)
    if moved.isEmpty && loop.count >= 3 {
      throw NotchedError(.profile, "profile \(profile.id): the \(what) leaves no region when moved 1 px inwards")
    }
    return moved
  }

  // V, then V eroded by 1 px: the border inset, and each hole grown
  var visible = coverage(open(region.loops[0]))
  var eroded = coverage(try inset(open(region.loops[0]), "visible region"))
  for loop in region.loops.dropFirst() {
    let hole = open(loop)
    let cut = coverage(hole)
    let grown = coverage(try inset(hole, "hole"))
    for i in visible.indices {
      visible[i] -= cut[i]
      eroded[i] -= grown[i]
    }
  }

  // The profile's listed coverage replaces the derived coverage of the cut-out at its pixels. The eroded region moves
  // with it: the change at a listed pixel (the edge is further in or out than the contour says) is applied to the
  // pixel one step inwards, where the eroded boundary lies, so the line across the boundary still sums to one.
  if let listed = profile.coverage, !listed.isEmpty, !profile.contour.isEmpty {
    let derived = coverage(profile.polygon)
    let contourVisible = visible
    for c in listed where c.x >= 0 && c.x < width && c.y >= 0 && c.y < height {
      let i = c.y * width + c.x
      visible[i] = min(1, max(0, contourVisible[i] + derived[i] - c.value))
      let delta = visible[i] - contourVisible[i]
      guard delta != 0 else { continue }
      // the pixel one step inwards: along the steeper rise of the contour's visibility across two pixels
      func seen(_ x: Int, _ y: Int) -> Double {
        contourVisible[min(height - 1, max(0, y)) * width + min(width - 1, max(0, x))]
      }
      let gx = seen(c.x + 2, c.y) - seen(c.x - 2, c.y)
      let gy = seen(c.x, c.y + 2) - seen(c.x, c.y - 2)
      var inward: Int?
      if max(abs(gx), abs(gy)) > 1e-9 {
        let (dx, dy) = abs(gx) >= abs(gy) ? (gx > 0 ? 1 : -1, 0) : (0, gy > 0 ? 1 : -1)
        let x = c.x + dx
        let y = c.y + dy
        if x >= 0, x < width, y >= 0, y < height { inward = y * width + x }
      }
      if let j = inward { eroded[j] = max(0, eroded[j] + delta) }
    }
  }

  var alpha = [UInt8](repeating: 0, count: width * height)
  for i in alpha.indices {
    let band = min(1, max(0, visible[i] - min(eroded[i], visible[i])))
    alpha[i] = UInt8((band * 255).rounded())
  }
  if style == .glow { alpha = glowed(alpha, width: width, height: height) }

  let segments = region.segments.map { raw in
    EdgeSegment(
      name: raw.name, label: raw.label, loop: raw.loop, range: raw.range, unmeasured: raw.unmeasured,
      bounds: pixelBounds(region.points[raw.range], within: bounds))
  }
  return EdgeLineImage(
    width: width, height: height, alpha: alpha, style: style, outline: region.points, loops: region.loops,
    segments: segments, profileID: profile.id, profileDigest: profile.digest)
}

private func pixelBounds(_ points: ArraySlice<Point<PanelPixels>>, within panel: PixelRect) -> PixelRect {
  let xs = points.map(\.x)
  let ys = points.map(\.y)
  let box = PixelRect(
    x: Int(xs.min()!.rounded(.down)) - 1, y: Int(ys.min()!.rounded(.down)) - 1,
    width: Int(xs.max()!.rounded(.up)) - Int(xs.min()!.rounded(.down)) + 2,
    height: Int(ys.max()!.rounded(.up)) - Int(ys.min()!.rounded(.down)) + 2)
  return box.intersection(panel)
}

/// The crisp line blurred by [1 8 28 56 70 56 28 8 1] / 256 in each direction, then scaled by 256 / 70 so the line's
/// own pixels stay at full alpha, and never below the crisp value. Integer arithmetic throughout.
private func glowed(_ alpha: [UInt8], width: Int, height: Int) -> [UInt8] {
  let weights: [Int32] = [1, 8, 28, 56, 70, 56, 28, 8, 1]
  let radius = 4
  var across = [Int32](repeating: 0, count: width * height)
  for y in 0..<height {
    let row = y * width
    for x in 0..<width {
      var sum: Int32 = 0
      for k in -radius...radius {
        let xx = x + k
        if xx >= 0 && xx < width { sum += weights[k + radius] * Int32(alpha[row + xx]) }
      }
      across[row + x] = sum
    }
  }
  var out = alpha
  var row = [Int32](repeating: 0, count: width)
  for y in 0..<height {
    for x in 0..<width { row[x] = 0 }
    for k in -radius...radius {
      let yy = y + k
      guard yy >= 0 && yy < height else { continue }
      let weight = weights[k + radius]
      for x in 0..<width { row[x] += weight * across[yy * width + x] }
    }
    for x in 0..<width {
      let soft = min(255, Int((row[x] + 8960) / 17920))
      out[y * width + x] = max(alpha[y * width + x], UInt8(soft))
    }
  }
  return out
}
