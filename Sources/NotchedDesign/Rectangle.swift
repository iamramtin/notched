// TopEdgeRectangle: a rectangle hung from the panel's top edge, offset and ringed by the same polygon offset as a
// profile's contour. It has no profile, status, or derivation behind it: it is for geometry that is only reported, such
// as the rectangle macOS gives for a notch, where a contour would claim a measured outline.
import Foundation
import NotchedCore

/// A rectangle on the panel, continued above its top edge like a notch's region, offset and ringed by the polygon
/// offset `NotchContour` uses. Results are clipped to the panel.
public struct TopEdgeRectangle: Sendable {
  /// The rectangle, cut to the panel.
  public let rect: Rect<PanelPixels>
  /// The panel, in panel pixels.
  public let panel: Rect<PanelPixels>
  /// How far the region continues above the panel; inner offsets must stay smaller.
  public let extensionHeight: Double
  /// The region the offsets work on: the rectangle clockwise as seen on the panel, with the extension above the top
  /// edge when the rectangle touches it.
  public let region: Loop<PanelPixels>

  /// - Parameters:
  ///   - rect: the rectangle in panel pixels; cut to `panel`.
  ///   - panel: the panel.
  ///   - extensionHeight: how far the region continues above the panel's top edge, px.
  /// - Throws: `usage` for a non-positive extension; `display` when the cut rectangle is empty.
  public init(
    _ rect: Rect<PanelPixels>, panel: Rect<PanelPixels>, extensionHeight: Double = NotchContour.defaultExtension
  ) throws {
    guard extensionHeight > 0 else { throw NotchedError(.usage, "the extension must be positive") }
    let x0 = min(max(rect.minX, panel.minX), panel.maxX)
    let x1 = min(max(rect.maxX, panel.minX), panel.maxX)
    let y0 = min(max(rect.minY, panel.minY), panel.maxY)
    let y1 = min(max(rect.maxY, panel.minY), panel.maxY)
    guard x1 > x0, y1 > y0 else { throw NotchedError(.display, "the reported notch lies outside the panel") }
    self.rect = Rect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    self.panel = panel
    self.extensionHeight = extensionHeight
    if y0 == panel.minY {
      // from the right end of the top edge round to its left end, then up and across above the panel
      region = [
        Point(x: x1, y: y0), Point(x: x1, y: y1), Point(x: x0, y: y1), Point(x: x0, y: y0),
        Point(x: x0, y: y0 - extensionHeight), Point(x: x1, y: y0 - extensionHeight),
      ]
    } else {
      region = [Point(x: x0, y: y0), Point(x: x1, y: y0), Point(x: x1, y: y1), Point(x: x0, y: y1)]
    }
  }

  /// The rectangle's corners, clockwise as seen on the panel from the top-left corner.
  public var corners: Loop<PanelPixels> {
    [
      Point(x: rect.minX, y: rect.minY), Point(x: rect.maxX, y: rect.minY), Point(x: rect.maxX, y: rect.maxY),
      Point(x: rect.minX, y: rect.maxY),
    ]
  }

  /// The rectangle grown by `distance` px, or shrunk when negative, clipped to the panel.
  /// - Parameter tolerance: the largest gap between a flattened corner arc and the true arc, px.
  public func offset(_ distance: Double, tolerance: Double = 0.001) throws -> DesignPath<PanelPixels> {
    DesignPath(loops: try loops(at: [distance], tolerance: tolerance)[0])
  }

  /// The band between the rectangle grown by `inner` and by `outer` px (inner < outer), clipped to the panel. Fill it
  /// with the nonzero rule.
  public func ring(inner: Double, outer: Double, tolerance: Double = 0.001) throws -> DesignPath<PanelPixels> {
    guard inner < outer else { throw NotchedError(.usage, "a ring needs inner < outer") }
    let shapes = try loops(at: [outer, inner], tolerance: tolerance)
    return DesignPath(loops: shapes[0] + shapes[1].map { Array($0.reversed()) })
  }

  /// Throws `usage` for an inward offset of a rectangle that does not touch the top edge (a closed region) at or past
  /// half its shorter side, where the offset would vanish or turn inside out.
  private func requireInteriorOffsets(_ distances: [Double]) throws {
    guard region.count == 4, let deepest = distances.min(), deepest < 0 else { return }
    let radius = min(rect.width, rect.height) / 2
    guard -deepest < radius else {
      throw NotchedError(
        .usage,
        "offset \(deepest) px: the rectangle has an inscribed radius of \(String(format: "%.3f", radius)) px; "
          + "an inward offset must stay under it")
    }
  }

  private func loops(at distances: [Double], tolerance: Double) throws -> [[Loop<PanelPixels>]] {
    guard tolerance > 0 else { throw NotchedError(.usage, "tolerance must be positive") }
    try requireOffsets(distances, within: extensionHeight)
    try requireInteriorOffsets(distances)
    return try distances.map {
      try polygonOffsetLoops(region: region, panel: panel, distance: $0, tolerance: tolerance)
    }
  }
}
