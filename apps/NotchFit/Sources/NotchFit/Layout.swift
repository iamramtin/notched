// Where the window lies on the panel, and how window points map to panel pixels. The window is centred on the panel's
// centre line at the top edge and sized in points; its pixels are panel pixels.
import CoreGraphics
import NotchFitCore
import NotchedCore
import NotchedMac

struct FitLayout {
  /// The window's size in points: room for the apron, the HUD under it, and the Review card.
  static let width = 540.0
  static let height = 640.0
  /// How tall the picture of the apron and dots is, in points, from the top edge.
  static let bandHeight = 100.0
  /// From the apron's lower edge to the HUD, in points.
  static let hudGap = 10.0
  /// How far a gold mark stands off the outline, in points.
  static let markGap = 6.0

  let geometry: DisplayGeometry

  /// Framebuffer pixels per point, which at the default size is panel pixels per point.
  var scale: Double { geometry.scale }
  var widthPixels: Int { Int((Self.width * scale).rounded()) }
  var heightPixels: Int { Int((Self.height * scale).rounded()) }
  var bandPixels: Int { Int((Self.bandHeight * scale).rounded()) }
  /// The window's left edge on the panel: a whole pixel, centred on the panel's centre line.
  var originX: Int { Int((Double(geometry.panelWidth) / 2).rounded(.down)) - widthPixels / 2 }
  /// The window in panel pixels.
  var panelRect: Rect<PanelPixels> {
    Rect(x: Double(originX), y: 0, width: Double(widthPixels), height: Double(heightPixels))
  }
  /// The picture's part of it.
  var bandRect: PixelRect { PixelRect(x: originX, y: 0, width: widthPixels, height: bandPixels) }
  /// The window's frame in AppKit global points.
  var frame: CGRect {
    let r = geometry.panelToGlobal.apply(panelRect)
    return CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
  }
  /// The apron's reach past the outline, in panel pixels.
  var apronPixels: Double { apronPoints * scale }

  /// The panel pixel position of a point in the window's content, in points from its bottom-left (y up).
  func panelPoint(fromWindow p: CGPoint) -> Point<PanelPixels> {
    Point(x: Double(originX) + Double(p.x) * scale, y: (Self.height - Double(p.y)) * scale)
  }

  /// The window point (y down, from the top-left) of a panel position.
  func windowPoint(fromPanel p: Point<PanelPixels>) -> CGPoint {
    CGPoint(x: (p.x - Double(originX)) / scale, y: p.y / scale)
  }

  /// Where the HUD starts, in points from the window's top: 10 pt under the apron.
  func hudTop(for fit: HandFit) -> Double { hudTop(bottom: fit.depth) }

  /// The same under a shape whose lower edge is panel row `bottom`: a notch's depth or a hole's bottom.
  func hudTop(bottom: Double) -> Double { (bottom + apronPixels) / scale + Self.hudGap }

  /// Where a hole's box may lie so that it and its apron stay inside the picture: clear of the window's sides and the
  /// band's lower edge, and 1 px under the top edge.
  var holeRegion: PixelRect {
    let apron = Int(apronPixels.rounded(.up))
    return PixelRect(
      x: originX + apron, y: 1, width: max(0, widthPixels - 2 * apron), height: max(0, bandPixels - apron - 1))
  }
}
