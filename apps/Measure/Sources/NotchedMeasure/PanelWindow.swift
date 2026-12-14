// The full-screen window on the built-in panel. One image pixel lands on one panel pixel: the display must run at
// the panel's own size, and images are scaled by the backing factor with nearest-neighbour filtering. Everything is
// drawn in linear light through the screen's colour profile.
import AppKit
import NotchedCore
import NotchedMac
import QuartzCore

/// Keys the runners read.
enum RunnerKey {
  case left, right, up, down, space, enter, escape
  case character(Character)

  init?(_ event: NSEvent) {
    switch event.keyCode {
    case 123: self = .left
    case 124: self = .right
    case 125: self = .down
    case 126: self = .up
    case 49: self = .space
    case 36, 76: self = .enter
    case 53: self = .escape
    default:
      guard let c = event.charactersIgnoringModifiers?.lowercased().first else { return nil }
      self = .character(c)
    }
  }

  var observerKey: ObserverKey? {
    switch self {
    case .left: return .left
    case .right: return .right
    case .up: return .up
    case .down: return .down
    case .space: return .space
    default: return nil
    }
  }
}

@MainActor
protocol PanelInput: AnyObject {
  func key(_ key: RunnerKey)
}

private final class KeyWindow: NSWindow {
  override var canBecomeKey: Bool { true }
}

private final class PanelView: NSView {
  weak var input: PanelInput?
  // y down: AppKit sets a layer-backed view's own layer geometry from the view, so the flip has to come from here
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func keyDown(with event: NSEvent) {
    if let k = RunnerKey(event) { input?.key(k) } else { super.keyDown(with: event) }
  }
}

/// The window and its layers: a background, the stimulus image, a pointer, an alignment ring, a progress bar, and
/// text.
@MainActor
final class PanelWindow {
  let screen: NSScreen
  let space: LinearDisplaySpace
  let scale: CGFloat
  /// The panel's size in pixels.
  let pixelWidth: Int
  let pixelHeight: Int
  private let window: NSWindow
  private let view: PanelView
  private let stimulusLayer = CALayer()
  private let pointerLayer = CALayer()
  private let ringLayer = CAShapeLayer()
  private let progressLayer = CALayer()
  private let textLayer = CATextLayer()
  private let hintLayer = CATextLayer()

  init(screen: NSScreen, space: LinearDisplaySpace, input: PanelInput) {
    self.screen = screen
    self.space = space
    scale = screen.backingScaleFactor
    pixelWidth = Int((screen.frame.width * scale).rounded())
    pixelHeight = Int((screen.frame.height * scale).rounded())
    window = KeyWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.setFrame(screen.frame, display: false)
    window.level = .screenSaver
    window.isOpaque = true
    window.backgroundColor = NSColor(Token.stage)
    window.colorSpace = NSColorSpace(cgColorSpace: space.screen)
    window.isReleasedWhenClosed = false
    window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
    view = PanelView(frame: NSRect(origin: .zero, size: screen.frame.size))
    view.wantsLayer = true
    view.input = input
    window.contentView = view
    let root = view.layer!
    root.backgroundColor = space.grey(0)
    // y down, one unit per point (from PanelView.isFlipped)
    for l in [stimulusLayer, pointerLayer, ringLayer, progressLayer, textLayer, hintLayer] as [CALayer] {
      root.addSublayer(l)
    }
    stimulusLayer.magnificationFilter = .nearest
    stimulusLayer.minificationFilter = .nearest
    stimulusLayer.contentsScale = scale
    ringLayer.fillColor = nil
    ringLayer.lineWidth = 2 / scale * 2
    textLayer.contentsScale = scale
    textLayer.isWrapped = true
    textLayer.alignmentMode = .center
    textLayer.font = NSFont.systemFont(ofSize: 22, weight: .medium)
    textLayer.fontSize = 22
    hintLayer.contentsScale = scale
    hintLayer.isWrapped = true
    hintLayer.alignmentMode = .center
    hintLayer.font = NSFont.systemFont(ofSize: 17, weight: .medium)
    hintLayer.fontSize = 17
  }

  func show() {
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
    NSCursor.hide()
  }

  func close() {
    window.orderOut(nil)
    NSCursor.unhide()
  }

  private func quiet(_ body: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    body()
    CATransaction.commit()
  }

  /// Panel pixels to the layer's points.
  private func rect(_ r: PixelRect) -> CGRect {
    CGRect(
      x: CGFloat(r.x) / scale, y: CGFloat(r.y) / scale, width: CGFloat(r.width) / scale,
      height: CGFloat(r.height) / scale)
  }

  /// Shows a stimulus, a faint progress bar, and optionally text far below the cut-out. `hint`, when given, replaces
  /// the one-line question near the bottom edge (bright when `loud`), which stays through blanks until a ring or
  /// text replaces the screen.
  func showStimulus(
    _ s: Stimulus, progress: Double?, text: String? = nil, hint: String? = nil, loud: Bool = false,
    layout: SubpixelLayout = .assumed
  ) {
    let bounds = s.bounds.intersection(PixelRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
    let image = bounds.isEmpty ? nil : stimulusImage(s, bounds: bounds, space: space, layout: layout)
    quiet {
      view.layer?.backgroundColor = space.grey(s.background)
      stimulusLayer.contents = image
      stimulusLayer.frame = rect(bounds)
      ringLayer.path = nil
      if let text { setText(text) } else { textLayer.string = nil }
      if let hint { setHintLine(hint, loud: loud) }
      setProgress(progress)
    }
  }

  /// A camera target frame: `image` covers the whole panel, one image pixel to one panel pixel, on a black screen,
  /// with `hint` on the line near the bottom edge unless `hintVisible` is false.
  func showFrame(_ image: CGImage?, hint: String, hintVisible: Bool) {
    quiet {
      pointerLayer.isHidden = true
      view.layer?.backgroundColor = space.grey(0)
      stimulusLayer.contents = image
      stimulusLayer.frame = rect(PixelRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
      ringLayer.path = nil
      textLayer.string = nil
      setProgress(nil)
      if hintVisible { setHintLine(hint, loud: false) } else { hintLayer.string = nil }
    }
  }

  /// Shows or hides the hint line without touching the frame.
  func setHintVisible(_ visible: Bool, hint: String) {
    quiet { if visible { setHintLine(hint, loud: false) } else { hintLayer.string = nil } }
  }

  /// A dark screen: the gap between trials.
  func blank(progress: Double?) {
    quiet {
      pointerLayer.isHidden = true
      view.layer?.backgroundColor = space.grey(0)
      stimulusLayer.contents = nil
      ringLayer.path = nil
      textLayer.string = nil
      setProgress(progress)
    }
  }

  /// A dark screen with a ring at `centre` (panel pixels) and instructions near the bottom.
  func showRing(at centre: Point<PanelPixels>?, radius: Double, text: String) {
    quiet {
      hintLayer.string = nil
      pointerLayer.isHidden = true
      view.layer?.backgroundColor = space.grey(0)
      stimulusLayer.contents = nil
      if let c = centre {
        let r = CGFloat(radius) / scale
        let p = CGPoint(x: CGFloat(c.x) / scale, y: CGFloat(c.y) / scale)
        ringLayer.path = CGPath(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r), transform: nil)
        ringLayer.strokeColor = space.grey(0.35)
      } else {
        ringLayer.path = nil
      }
      setText(text)
      setProgress(nil)
    }
  }

  /// A dark screen with text: pauses and instructions.
  func showText(_ text: String) {
    quiet {
      hintLayer.string = nil
      pointerLayer.isHidden = true
      view.layer?.backgroundColor = space.grey(0)
      stimulusLayer.contents = nil
      ringLayer.path = nil
      setText(text)
      setProgress(nil)
    }
  }

  /// A steady coloured mark (panel pixels) that points at a stimulus without being part of it; nil hides it. It
  /// stays until replaced or until the screen shows a ring, text, or a blank.
  func showPointer(_ r: PixelRect?, color: CGColor) {
    quiet {
      pointerLayer.isHidden = r == nil
      if let r {
        pointerLayer.frame = rect(r)
        pointerLayer.backgroundColor = color
      }
    }
  }

  private func setText(_ text: String) {
    let w = screen.frame.width * 0.6
    // from a quarter of the way down, well clear of the cut-out, to just above the hint line
    textLayer.frame = CGRect(
      x: (screen.frame.width - w) / 2, y: screen.frame.height * 0.25, width: w,
      height: screen.frame.height * 0.75 - 64)
    textLayer.foregroundColor = space.grey(0.65)
    textLayer.string = text
  }

  /// Replaces the line near the bottom edge without touching the stimulus.
  func setHint(_ hint: String, loud: Bool) {
    quiet { setHintLine(hint, loud: loud) }
  }

  /// One line near the bottom edge, far from the cut-out: the question being asked, mid-grey, or bright when `loud`.
  private func setHintLine(_ hint: String, loud: Bool) {
    hintLayer.frame = CGRect(x: 0, y: screen.frame.height - 56, width: screen.frame.width, height: 40)
    hintLayer.foregroundColor = space.grey(loud ? 0.8 : 0.45)
    hintLayer.string = hint
  }

  private func setProgress(_ fraction: Double?) {
    guard let fraction else {
      progressLayer.backgroundColor = nil
      return
    }
    // a dim bar along the bottom edge, far from the cut-out
    progressLayer.backgroundColor = space.grey(0.06)
    progressLayer.frame = CGRect(
      x: 0, y: screen.frame.height - 2, width: screen.frame.width * CGFloat(min(1, max(0, fraction))), height: 2)
  }
}
