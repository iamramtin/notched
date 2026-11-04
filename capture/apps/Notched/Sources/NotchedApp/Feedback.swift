// Feedback: a pill near the bottom of a display for countdowns and results, an outline around the region being
// captured, and sounds. All are Notched's own windows, so captures leave them out.
import AppKit

@MainActor
final class Pill {
  private var panel: NSPanel?
  private var hideWork: DispatchWorkItem?

  /// Shows `text` on `screen`, replacing what is showing, for `seconds` (nil: until replaced or hidden).
  func show(_ text: String, on screen: NSScreen?, seconds: Double? = nil) {
    hide()
    guard let screen = screen ?? NSScreen.main else { return }
    let label = NSTextField(labelWithString: text)
    label.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
    label.textColor = .labelColor
    label.alignment = .center
    label.maximumNumberOfLines = 3
    label.lineBreakMode = .byTruncatingMiddle
    let width = min(720, max(220, label.intrinsicContentSize.width + 40))
    label.preferredMaxLayoutWidth = width - 40
    let height = max(44, label.intrinsicContentSize.height + 22)
    let frame = CGRect(
      x: screen.visibleFrame.midX - width / 2, y: screen.visibleFrame.minY + 60, width: width, height: height)
    let p = NSPanel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = .statusBar
    p.isOpaque = false
    p.backgroundColor = .clear
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    p.ignoresMouseEvents = true
    let effect = NSVisualEffectView(frame: CGRect(origin: .zero, size: frame.size))
    effect.material = .hudWindow
    effect.state = .active
    effect.wantsLayer = true
    effect.layer?.cornerRadius = 18
    label.frame = effect.bounds.insetBy(dx: 20, dy: 11)
    effect.addSubview(label)
    p.contentView = effect
    p.orderFrontRegardless()
    panel = p
    if let seconds {
      let work = DispatchWorkItem { [weak self] in self?.hide() }
      hideWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
  }

  func hide() {
    hideWork?.cancel()
    hideWork = nil
    panel?.orderOut(nil)
    panel = nil
  }
}

@MainActor
final class Outline {
  private var window: NSWindow?

  /// Outlines `rect` (global AppKit coordinates).
  func show(_ rect: CGRect) {
    hide()
    let w = NSWindow(
      contentRect: rect.insetBy(dx: -3, dy: -3), styleMask: .borderless, backing: .buffered, defer: false)
    w.level = .statusBar
    w.isOpaque = false
    w.backgroundColor = .clear
    w.ignoresMouseEvents = true
    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let v = OutlineView(frame: CGRect(origin: .zero, size: w.frame.size))
    w.contentView = v
    w.orderFrontRegardless()
    window = w
  }

  func hide() {
    window?.orderOut(nil)
    window = nil
  }
}

final class OutlineView: NSView {
  override func draw(_ dirty: NSRect) {
    let r = bounds.insetBy(dx: 1.5, dy: 1.5)
    NSColor.black.withAlphaComponent(0.4).setStroke()
    let shadow = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
    shadow.lineWidth = 3
    shadow.stroke()
    NSColor.white.setStroke()
    let line = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
    line.lineWidth = 2
    line.setLineDash([6, 4], count: 2, phase: 0)
    line.stroke()
  }
}

/// Plays a system sound by name, when sounds are on.
@MainActor
func play(_ name: String, if on: Bool) {
  guard on else { return }
  NSSound(named: NSSound.Name(name))?.play()
}
