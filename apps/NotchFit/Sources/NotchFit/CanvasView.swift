// The picture over the notch: the apron, the slack, and the dots, one image pixel per panel pixel, and the gold marks.
import AppKit
import NotchFitCore
import NotchedCore
import QuartzCore

/// A CGImage of RGBA bytes in sRGB.
func makeImage(rgba: [UInt8], width: Int, height: Int) -> CGImage? {
  guard let provider = CGDataProvider(data: Data(rgba) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB)
  else { return nil }
  return CGImage(
    width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
    shouldInterpolate: false, intent: .defaultIntent)
}

@MainActor
final class CanvasView: NSView {
  let layout: FitLayout
  private let picture = CALayer()
  private var markLayers: [CAShapeLayer] = []

  // y down, one unit per point
  override var isFlipped: Bool { true }

  init(layout: FitLayout) {
    self.layout = layout
    super.init(frame: CGRect(x: 0, y: 0, width: FitLayout.width, height: FitLayout.bandHeight))
    wantsLayer = true
    picture.magnificationFilter = .nearest
    picture.minificationFilter = .nearest
    picture.frame = bounds
    layer?.addSublayer(picture)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    picture.contentsScale = window?.backingScaleFactor ?? 2
  }

  /// Redraws for what `session` is fitting; `dotsVisible` is the blink's phase. The marks stand by the value the next
  /// key moves, and are gone in the review.
  func update(session: FitSession, dotsVisible: Bool) {
    let band = layout.bandRect
    let rgba = session.raster(window: band, apronDistance: layout.apronPixels, dotsVisible: dotsVisible)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    picture.contents = makeImage(rgba: rgba, width: band.width, height: band.height)
    picture.contentsScale = window?.backingScaleFactor ?? CGFloat(layout.scale)
    for l in markLayers { l.removeFromSuperlayer() }
    markLayers = []
    if session.stage != .review {
      for m in session.marks {
        let l = CAShapeLayer()
        let gap = FitLayout.markGap
        let centre = CGPoint(
          x: layout.windowPoint(fromPanel: m.point).x + CGFloat(m.outward.dx * (gap + 2)),
          y: layout.windowPoint(fromPanel: m.point).y + CGFloat(m.outward.dy * (gap + 2)))
        // a bar 4 × 12 pt along the outline, centred `gap` pt from it
        l.path = CGPath(
          roundedRect: CGRect(x: -2, y: -6, width: 4, height: 12), cornerWidth: 2, cornerHeight: 2, transform: nil)
        l.fillColor = CGColor(srgbRed: 0xe8 / 255, green: 0x96 / 255, blue: 0x2e / 255, alpha: 1)
        l.position = centre
        // the bar's long side is the tangent, so it turns by the outward direction's angle
        l.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(atan2(m.outward.dy, m.outward.dx))))
        layer?.addSublayer(l)
        markLayers.append(l)
      }
    }
    CATransaction.commit()
  }
}
