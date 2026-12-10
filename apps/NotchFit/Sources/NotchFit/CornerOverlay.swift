// The corner stage's picture: the dots of each set corner at the panel's corners, in a window over the whole panel that
// takes no events. The fit's own window lies over the notch and cannot reach the corners.
import AppKit
import NotchFitCore
import NotchedCore
import NotchedMac
import QuartzCore

@MainActor
final class CornerOverlay {
  private let window: NSWindow
  private let view: NSView
  private let geometry: DisplayGeometry
  private var layers: [PanelCornerName: CALayer] = [:]

  init(display: DisplayFacts) {
    geometry = display.geometry
    let frame = CheckWindowController.frame(of: display.geometry)
    window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.ignoresMouseEvents = true
    window.isReleasedWhenClosed = false
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    view = FlippedView(frame: CGRect(origin: .zero, size: frame.size))
    view.wantsLayer = true
    window.contentView = view
    window.setFrame(frame, display: true)
  }

  /// Draws the dots of every set corner; hides the window when `visible` is false (any other stage).
  func update(corners: PanelCornerFit, active: PanelCornerName, visible: Bool, dotsVisible: Bool) {
    guard visible else {
      window.orderOut(nil)
      return
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let scale = geometry.scale
    for name in PanelCornerName.allCases {
      guard let (rect, rgba) = corners.picture(of: name, active: name == active, dotsVisible: dotsVisible) else {
        layers[name]?.removeFromSuperlayer()
        layers[name] = nil
        continue
      }
      let layer = layers[name] ?? CALayer()
      if layers[name] == nil {
        layer.magnificationFilter = .nearest
        layer.minificationFilter = .nearest
        view.layer?.addSublayer(layer)
        layers[name] = layer
      }
      layer.contentsScale = scale
      layer.frame = CGRect(
        x: Double(rect.x) / scale, y: Double(rect.y) / scale, width: Double(rect.width) / scale,
        height: Double(rect.height) / scale)
      layer.contents = makeImage(rgba: rgba, width: rect.width, height: rect.height)
    }
    CATransaction.commit()
    if !window.isVisible { window.orderFrontRegardless() }
  }

  func close() { window.orderOut(nil) }
}

/// A view with y down, one unit per point, as the panel's rows run.
private final class FlippedView: NSView {
  override var isFlipped: Bool { true }
}
