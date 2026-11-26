// Pictures for tests, built in memory so no binary fixture is committed: a shape's exact area coverage blended from a
// background colour to an ink colour. Portable: the PNG encoders that need ImageIO are in ImageFixtures.swift.
import NotchedCore
import NotchedDesign

/// The `NotchedError` that `body` throws, or nil when it throws nothing else. `#require(throws:)` returns the error
/// only from Swift 6.1, and the Linux check runs 6.0.
public func thrownError(_ body: () throws -> Void) -> NotchedError? {
  do { try body() } catch let error as NotchedError { return error } catch { return nil }
  return nil
}

/// An 8-bit colour.
public typealias RGB = (r: UInt8, g: UInt8, b: UInt8)

public enum Ink {
  public static let black: RGB = (0, 0, 0)
  public static let grey: RGB = (128, 128, 128)
  public static let white: RGB = (255, 255, 255)
}

/// The exact coverage of `loops` on a `width` × `height` grid, filled with the nonzero rule, so loops of opposite
/// orientation cut a hole. Loops of the same orientation overlapping add up to at most 1.
public func coverage(of loops: [Loop<PanelPixels>], width: Int, height: Int) -> [Double] {
  let bounds = PixelRect(x: 0, y: 0, width: width, height: height)
  var total = [Double](repeating: 0, count: width * height)
  guard let first = loops.first else { return total }
  for loop in loops where loop.count >= 3 {
    // rasterize reports the absolute coverage of one loop; the sign is the loop's orientation against the first's
    let sign: Double = (signedArea(loop) >= 0) == (signedArea(first) >= 0) ? 1 : -1
    for (i, c) in rasterize(loop, bounds: bounds).enumerated() { total[i] += sign * c }
  }
  return total.map { min(1, max(0, $0)) }
}

/// A picture of `coverage`: `background` where it is 0, `ink` where it is 1, blended in between, every pixel opaque.
public func picture(
  coverage: [Double], width: Int, height: Int, ink: RGB = Ink.black, background: RGB = Ink.grey,
  sourceColorSpace: String = SRGBImage.untagged
) -> SRGBImage {
  precondition(coverage.count == width * height)
  var rgba = [UInt8](repeating: 255, count: width * height * 4)
  func mix(_ b: UInt8, _ i: UInt8, _ c: Double) -> UInt8 { UInt8((Double(b) + (Double(i) - Double(b)) * c).rounded()) }
  for (p, c) in coverage.enumerated() {
    rgba[p * 4] = mix(background.r, ink.r, c)
    rgba[p * 4 + 1] = mix(background.g, ink.g, c)
    rgba[p * 4 + 2] = mix(background.b, ink.b, c)
  }
  return SRGBImage(width: width, height: height, rgba: rgba, sourceColorSpace: sourceColorSpace)
}

/// A picture of `loops` drawn as ink.
public func picture(
  of loops: [Loop<PanelPixels>], width: Int, height: Int, ink: RGB = Ink.black, background: RGB = Ink.grey
) -> SRGBImage {
  picture(
    coverage: coverage(of: loops, width: width, height: height), width: width, height: height, ink: ink,
    background: background)
}

/// `image` with every pixel of colour `background` made fully transparent: a shape on a transparent background, its
/// antialiased edges left opaque.
public func transparent(_ image: SRGBImage, background: RGB = Ink.grey) -> SRGBImage {
  var rgba = image.rgba
  for o in stride(from: 0, to: rgba.count, by: 4)
  where (rgba[o], rgba[o + 1], rgba[o + 2]) == (background.r, background.g, background.b) {
    rgba[o + 3] = 0
  }
  return SRGBImage(width: image.width, height: image.height, rgba: rgba, sourceColorSpace: image.sourceColorSpace)
}

/// `loops` moved by (dx, dy).
public func moved(_ loops: [Loop<PanelPixels>], dx: Double, dy: Double) -> [Loop<PanelPixels>] {
  loops.map { $0.map { Point(x: $0.x + dx, y: $0.y + dy) } }
}

/// `image` with the whole pixels of `area` set to `color`: a speck, a distractor, a stray colour.
public func painting(_ image: SRGBImage, _ area: PixelRect, _ color: RGB) -> SRGBImage {
  var rgba = image.rgba
  for y in area.y..<area.maxY {
    for x in area.x..<area.maxX {
      let o = (y * image.width + x) * 4
      (rgba[o], rgba[o + 1], rgba[o + 2], rgba[o + 3]) = (color.r, color.g, color.b, 255)
    }
  }
  return SRGBImage(width: image.width, height: image.height, rgba: rgba, sourceColorSpace: image.sourceColorSpace)
}

/// How far the exact outline offset by `distance` lies from the profile's outline, both cut to the panel: the figure a
/// picture of that offset should trace to.
public func offsetDeviation(of profile: Profile, by distance: Double) throws -> Double {
  let panel = Rect<PanelPixels>(
    x: 0, y: 0, width: Double(profile.key.panelWidth), height: Double(profile.key.panelHeight))
  let loops = try NotchContour(profile: profile).offset(distance).loops.map { clipPolygon($0, to: panel) }
  return hausdorff(loops, [profile.polygon])
}

/// SVG path data for `loops`, to give the same shape to the path form.
public func pathData(_ loops: [Loop<PanelPixels>]) -> String {
  loops.map { l in
    "M" + l.map { "\($0.x) \($0.y)" }.joined(separator: " L") + " Z"
  }.joined(separator: " ")
}

/// An axis-aligned rectangle as a loop.
public func rectangle(x: Double, y: Double, width: Double, height: Double) -> Loop<PanelPixels> {
  [
    Point(x: x, y: y), Point(x: x + width, y: y), Point(x: x + width, y: y + height), Point(x: x, y: y + height),
  ]
}
