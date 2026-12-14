// The borderless window over the notch. It takes keys and the pointer itself, turns them into FitSession's keys and
// positions, and keeps the picture and the HUD current.
import AppKit
import Combine
import NotchFitCore
import NotchedCore
import NotchedMac
import SwiftUI

/// A borderless window AppKit leaves where it is put, over the menu bar included, and that takes key presses and the
/// pointer.
final class OverlayWindow: NSWindow {
  weak var controller: FitWindowController?
  override var canBecomeKey: Bool { true }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

  override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved:
      MainActor.assumeIsolated {
        if controller?.handle(event) == true { return }
        super.sendEvent(event)
      }
    default:
      super.sendEvent(event)
    }
  }
}

@MainActor
final class FitWindowController {
  let model: FitModel
  let layout: FitLayout
  let displayID: UInt32
  let window: OverlayWindow
  private let canvas: CanvasView
  private var blinkTimer: Timer?
  private var buttonDown = false
  private var cursorParked = false
  private var cancellable: AnyCancellable?
  /// Called with the profile's session when Return saves, and when the fit closes without saving.
  var onSave: (FitSession) -> Void = { _ in }
  var onClose: () -> Void = {}

  init(display: DisplayFacts, model: FitModel) {
    self.model = model
    displayID = display.displayID
    layout = FitLayout(geometry: display.geometry)
    canvas = CanvasView(layout: layout)
    window = OverlayWindow(contentRect: layout.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.controller = self
    window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.isReleasedWhenClosed = false
    window.acceptsMouseMovedEvents = true
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

    let root = NSView(frame: CGRect(x: 0, y: 0, width: FitLayout.width, height: FitLayout.height))
    root.wantsLayer = true
    canvas.frame = CGRect(
      x: 0, y: FitLayout.height - FitLayout.bandHeight, width: FitLayout.width, height: FitLayout.bandHeight)
    let hosting = NSHostingView(rootView: FitRootView(model: model, layout: layout))
    hosting.frame = root.bounds
    hosting.autoresizingMask = [.width, .height]
    root.addSubview(canvas)
    root.addSubview(hosting)
    window.contentView = root
    window.setFrame(layout.frame, display: true)
    model.perform = { [weak self] key in self?.apply(key, shift: false) }
    cancellable = model.objectWillChange.sink { [weak self] in
      // the change lands after this notification, so redraw on the next turn
      DispatchQueue.main.async { self?.redraw() }
    }
  }

  func show() {
    redraw()
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(window.contentView)
    updateFullScreen()
    let center = NotificationCenter.default
    for name in [NSApplication.didChangeScreenParametersNotification, NSApplication.didBecomeActiveNotification] {
      center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.updateFullScreen() }
      }
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.updateFullScreen() }
    }
  }

  func close() {
    blinkTimer?.invalidate()
    if cursorParked { NSCursor.unhide() }
    cursorParked = false
    window.orderOut(nil)
  }

  func redraw() {
    let s = model.session
    canvas.update(session: s, dotsVisible: model.dotsVisible || !s.blinking)
    if s.blinking, blinkTimer == nil {
      blinkTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.model.dotsVisible.toggle() }
      }
    } else if !s.blinking, blinkTimer != nil {
      blinkTimer?.invalidate()
      blinkTimer = nil
      if !model.dotsVisible { model.dotsVisible = true }
    }
  }

  // MARK: events

  /// Whether the event was taken.
  func handle(_ event: NSEvent) -> Bool {
    if [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved].contains(event.type) {
      // a click on a button goes through to it; while the quit card is open the pointer sets nothing
      let p = event.locationInWindow
      if model.buttonFrames.contains(where: { $0.contains(CGPoint(x: p.x, y: FitLayout.height - p.y)) }) {
        return false
      }
      if model.session.confirmingCancel { return true }
    }
    switch event.type {
    case .keyDown:
      guard !event.modifierFlags.contains(.command) else { return false }
      guard let key = Self.key(for: event) else { return true }
      if [.left, .right, .up, .down].contains(key) { model.arrowHeld = true }
      NSCursor.setHiddenUntilMouseMoves(true)
      apply(key, shift: event.modifierFlags.contains(.shift))
      return true
    case .keyUp:
      if [123, 124, 125, 126].contains(event.keyCode) { model.arrowHeld = false }
      return true
    case .leftMouseDown, .leftMouseDragged:
      unpark()
      buttonDown = true
      model.session.drag(to: layout.panelPoint(fromWindow: event.locationInWindow))
      return true
    case .leftMouseUp:
      buttonDown = false
      return true
    case .mouseMoved:
      if !cursorParked { model.session.hover(at: layout.panelPoint(fromWindow: event.locationInWindow)) }
      return true
    default:
      return false
    }
  }

  static func key(for event: NSEvent) -> FitKey? {
    switch event.keyCode {
    case 123: return .left
    case 124: return .right
    case 125: return .down
    case 126: return .up
    case 36, 76: return .lock
    case 51, 117: return .back
    case 53: return .escape
    case 48: return .nextSide
    default:
      switch event.charactersIgnoringModifiers?.lowercased() {
      case "e": return .toggleCorners
      case "b": return .blink
      case "d": return .refine
      case "s": return .sides
      case "h": return .mode
      case "r": return .startOver
      default: return .other
      }
    }
  }

  func apply(_ key: FitKey, shift: Bool) {
    switch model.session.press(key, shift: shift) {
    case .none: break
    case .save: onSave(model.session)
    case .close: onClose()
    }
  }

  // MARK: full screen

  /// While an app is in full screen the menu bar is hidden, and the pointer near the top would slide it down over the
  /// outline: hide the pointer and park it below the band until a drag brings it back.
  func updateFullScreen() {
    guard
      let screen = NSScreen.screens.first(where: {
        ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
      })
    else { return }
    let menuBarHidden = screen.visibleFrame.maxY >= screen.frame.maxY - 0.5
    if menuBarHidden { park() } else { unpark() }
  }

  private func park() {
    guard !cursorParked, displayID != 0 else { return }
    cursorParked = true
    NSCursor.hide()
    let bounds = CGDisplayBounds(displayID)
    let below = FitLayout.bandHeight + 40
    CGWarpMouseCursorPosition(CGPoint(x: bounds.minX + bounds.width / 2, y: bounds.minY + below))
  }

  private func unpark() {
    guard cursorParked else { return }
    cursorParked = false
    NSCursor.unhide()
  }
}
