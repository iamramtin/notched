// The overlay for choosing what to capture: one window over each display. Drag a region (its size shown live in
// pixels and points; arrow keys nudge it by a point, ⇧ by ten; Return captures; Esc cancels), or press Space for
// window mode, where the window under the pointer is highlighted and a click captures it. Holding ⌥ when confirming
// delays the capture.
import AppKit
import NotchAtlasCore
import NotchAtlasMac
import NotchedCore

/// What the overlay chose.
enum OverlayChoice {
  /// A region in the display's top-left points.
  case region(DisplayFacts, Rect<DisplayPoints>, delayed: Bool)
  case window(DisplayFacts, CGWindowID, delayed: Bool)
  case cancelled
}

/// A borderless window that can take keys.
final class OverlayWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

@MainActor
final class Overlay {
  private var windows: [OverlayWindow] = []
  private var done: ((OverlayChoice) -> Void)?

  /// Shows the overlay on every display. `windows` false keeps it to regions, for recordings. Returns false, without
  /// calling `done`, when no display could show it.
  @discardableResult
  func begin(
    displays: [DisplayFacts], windowMode: Bool, windows allowWindows: Bool = true,
    done: @escaping (OverlayChoice) -> Void
  ) -> Bool {
    self.done = done
    let windowList = onScreenWindows()
    for d in displays {
      guard let screen = NSScreen.screens.first(where: { screenID($0) == d.displayID }) else { continue }
      let w = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
      w.level = .screenSaver
      w.isOpaque = false
      w.backgroundColor = .clear
      w.hasShadow = false
      w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
      let view = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size))
      view.display = d
      view.windowMode = windowMode && allowWindows
      view.allowsWindows = allowWindows
      view.windows = windowList
      view.screenFrame = screen.frame
      view.finish = { [weak self] choice in self?.finish(choice) }
      view.modeChanged = { [weak self] mode in
        for w in self?.windows ?? [] { (w.contentView as? OverlayView)?.setWindowMode(mode) }
      }
      w.contentView = view
      w.setFrame(screen.frame, display: true)
      w.orderFrontRegardless()
      windows.append(w)
    }
    guard !windows.isEmpty else {
      self.done = nil
      return false
    }
    NSApp.activate(ignoringOtherApps: true)
    let pointer = NSEvent.mouseLocation
    let key = windows.first { $0.frame.contains(pointer) } ?? windows.first
    key?.makeKey()
    key?.makeFirstResponder(key?.contentView)
    NSCursor.crosshair.push()
    return true
  }

  private func finish(_ choice: OverlayChoice) {
    NSCursor.pop()
    for w in windows { w.orderOut(nil) }
    windows = []
    let d = done
    done = nil
    d?(choice)
  }
}

func screenID(_ s: NSScreen) -> UInt32? {
  (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
}

/// A window on screen, in global top-left coordinates (as CGWindowList reports), front to back.
struct ScreenWindow {
  let id: CGWindowID
  let bounds: CGRect
  let owner: String
}

/// Normal windows on screen, front to back, leaving out Notched's own. Needs no permission: ids and bounds only.
func onScreenWindows() -> [ScreenWindow] {
  guard
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]]
  else { return [] }
  let me = ProcessInfo.processInfo.processIdentifier
  return list.compactMap { info in
    guard (info[kCGWindowLayer as String] as? Int) == 0, (info[kCGWindowOwnerPID as String] as? Int32) != me,
      let id = info[kCGWindowNumber as String] as? CGWindowID,
      let b = info[kCGWindowBounds as String] as? [String: Any],
      let bounds = CGRect(dictionaryRepresentation: b as CFDictionary),
      bounds.width > 20, bounds.height > 20
    else { return nil }
    return ScreenWindow(id: id, bounds: bounds, owner: info[kCGWindowOwnerName as String] as? String ?? "")
  }
}

final class OverlayView: NSView {
  var display: DisplayFacts!
  var windowMode = false
  var allowsWindows = true
  var windows: [ScreenWindow] = []
  var screenFrame = CGRect.zero
  var finish: ((OverlayChoice) -> Void)?
  var modeChanged: ((Bool) -> Void)?

  /// The selection in this view's coordinates (points, y up), snapped to whole points.
  private var selection: CGRect?
  private var anchor: CGPoint?
  private var hovered: ScreenWindow?

  override var acceptsFirstResponder: Bool { true }
  override var isFlipped: Bool { false }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
  }

  func setWindowMode(_ on: Bool) {
    windowMode = on
    selection = nil
    hovered = nil
    needsDisplay = true
  }

  // MARK: drawing

  override func draw(_ dirty: NSRect) {
    NSColor.black.withAlphaComponent(0.25).setFill()
    bounds.fill()
    if windowMode, let w = hovered {
      let r = viewRect(ofGlobalTopLeft: w.bounds)
      NSColor.controlAccentColor.withAlphaComponent(0.25).setFill()
      r.fill(using: .sourceOver)
      NSColor.controlAccentColor.setStroke()
      NSBezierPath(rect: r.insetBy(dx: 1, dy: 1)).stroke()
      label("\(w.owner)  \(Int(r.width * scale))×\(Int(r.height * scale)) px", at: r)
      return
    }
    guard let s = selection else {
      label(
        allowsWindows
          ? "Drag to choose a region · Space: window · Esc: cancel" : "Drag to choose a region to record · Esc: cancel",
        at: bounds.insetBy(dx: bounds.width / 2 - 1, dy: bounds.height / 2 - 1))
      return
    }
    NSColor.clear.setFill()
    s.fill(using: .copy)
    NSColor.white.setStroke()
    let path = NSBezierPath(rect: s.insetBy(dx: -0.5, dy: -0.5))
    path.lineWidth = 1
    path.stroke()
    label(
      "\(Int((s.width * scale).rounded()))×\(Int((s.height * scale).rounded())) px · \(Int(s.width))×\(Int(s.height)) pt",
      at: s)
  }

  private var scale: Double { Double(window?.backingScaleFactor ?? 2) }

  private func label(_ text: String, at r: CGRect) {
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white,
      .backgroundColor: NSColor.black.withAlphaComponent(0.6),
    ]
    let s = NSAttributedString(string: " \(text) ", attributes: attrs)
    var p = CGPoint(x: r.minX, y: r.minY - s.size().height - 4)
    if p.y < 4 { p.y = r.maxY + 4 }
    p.x = min(max(4, p.x), bounds.width - s.size().width - 4)
    s.draw(at: p)
  }

  /// A rectangle in global top-left coordinates, in this view's coordinates.
  private func viewRect(ofGlobalTopLeft g: CGRect) -> CGRect {
    let d = CGDisplayBounds(display.displayID)
    return CGRect(x: g.minX - d.minX, y: d.height - (g.maxY - d.minY), width: g.width, height: g.height)
  }

  // MARK: input

  override func mouseMoved(with event: NSEvent) {
    guard windowMode else { return }
    let p = convert(event.locationInWindow, from: nil)
    hovered = windows.first { viewRect(ofGlobalTopLeft: $0.bounds).contains(p) }
    needsDisplay = true
  }

  override func mouseDown(with event: NSEvent) {
    window?.makeKey()
    let p = convert(event.locationInWindow, from: nil)
    if windowMode {
      mouseMoved(with: event)
      if let w = hovered { finish?(.window(display, w.id, delayed: event.modifierFlags.contains(.option))) }
      return
    }
    anchor = CGPoint(x: p.x.rounded(), y: p.y.rounded())
    selection = nil
    needsDisplay = true
  }

  override func mouseDragged(with event: NSEvent) {
    guard !windowMode, let a = anchor else { return }
    let p = convert(event.locationInWindow, from: nil)
    let q = CGPoint(x: min(max(0, p.x.rounded()), bounds.width), y: min(max(0, p.y.rounded()), bounds.height))
    selection = CGRect(x: min(a.x, q.x), y: min(a.y, q.y), width: abs(q.x - a.x), height: abs(q.y - a.y))
    needsDisplay = true
  }

  override func mouseUp(with event: NSEvent) {
    anchor = nil
    if let s = selection, s.width < 2 || s.height < 2 { selection = nil }
    needsDisplay = true
  }

  override func keyDown(with event: NSEvent) {
    let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
    switch event.keyCode {
    case 53: finish?(.cancelled)  // Esc
    case 49 where allowsWindows: modeChanged?(!windowMode)  // Space
    case 36, 76:  // Return, Enter
      guard let s = selection else { return }
      // view points (y up) to the display's top-left points
      let r = Rect<DisplayPoints>(x: s.minX, y: bounds.height - s.maxY, width: s.width, height: s.height)
      finish?(.region(display, r, delayed: event.modifierFlags.contains(.option)))
    case 123: nudge(-step, 0)
    case 124: nudge(step, 0)
    case 125: nudge(0, -step)
    case 126: nudge(0, step)
    default: super.keyDown(with: event)
    }
  }

  private func nudge(_ dx: CGFloat, _ dy: CGFloat) {
    guard var s = selection else { return }
    s.origin.x = min(max(0, s.origin.x + dx), bounds.width - s.width)
    s.origin.y = min(max(0, s.origin.y + dy), bounds.height - s.height)
    selection = s
    needsDisplay = true
  }
}
