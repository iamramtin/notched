// Notched: the menu bar app. Still captures from the menu: the full display, a region or a window chosen on the
// overlay, the preset region after a delay, and the last capture again; and the notch copy on or off.
import AppKit
import NotchAtlasCore
import NotchAtlasMac
import NotchedCapture
import NotchedCore

/// A capture to make, and to make again with Repeat.
struct CaptureRequest {
  enum Kind {
    case display
    case preset
    case region(Rect<DisplayPoints>)
    case window(CGWindowID)
  }
  var kind: Kind
  var displayID: UInt32
  var delayed: Bool
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let store = ConfigStore()
  var statusItem: NSStatusItem!
  let pill = Pill()
  let outline = Outline()
  let overlay = Overlay()
  var last: CaptureRequest?
  var busy = false
  var countdown: Timer?

  func applicationDidFinishLaunching(_ notification: Notification) {
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    menu.delegate = self
    statusItem.menu = menu
    updateIcon()
    try? FileManager.default.createDirectory(at: ProfileStore.folder(), withIntermediateDirectories: true)
    do {
      if let notes = try store.createIfMissing(), !notes.isEmpty {
        pill.show(notes.joined(separator: "\n"), on: nil, seconds: 10)
        FileHandle.standardError.write(Data(("notched: " + notes.joined(separator: "\nnotched: ") + "\n").utf8))
      }
    } catch {
      pill.show("Settings could not be created\n\(error)", on: nil, seconds: 8)
    }
    // a grant in System Settings is noticed when Notched is next active, without relaunching
    NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.updateIcon() } }
  }

  func updateIcon() {
    let symbol = ScreenRecording.allowed ? "camera.viewfinder" : "exclamationmark.triangle"
    statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Notched")
    statusItem.button?.image?.isTemplate = true
  }

  // MARK: menu

  func menuNeedsUpdate(_ menu: NSMenu) {
    updateIcon()
    menu.removeAllItems()
    let (settings, warnings) = store.settings()
    if !ScreenRecording.allowed {
      menu.addItem(item("Allow Screen Recording…", #selector(allowScreenRecording)))
      menu.addItem(.separator())
    }
    menu.addItem(item("Capture Full Screen", #selector(captureFull)))
    menu.addItem(item("Capture Region…", #selector(captureRegion)))
    menu.addItem(item("Capture Window…", #selector(captureWindow)))
    menu.addItem(
      item(
        "Delayed Screenshot (\(settings.preset.title), \(Int(settings.delayedCaptureDelay)) s)",
        #selector(capturePreset)))
    let repeatItem = item("Repeat Last Capture", #selector(repeatLast))
    repeatItem.isEnabled = last != nil
    menu.addItem(repeatItem)
    menu.addItem(.separator())
    let notch = item("Notch Copy", #selector(toggleNotch))
    notch.state = settings.notchCopy ? .on : .off
    menu.addItem(notch)
    let status = NSMenuItem(title: notchStatus(), action: nil, keyEquivalent: "")
    status.isEnabled = false
    menu.addItem(status)
    menu.addItem(.separator())
    menu.addItem(item("Open Settings File", #selector(openSettings)))
    menu.addItem(item("Open Profiles Folder", #selector(openProfiles)))
    if !warnings.isEmpty {
      let w = NSMenuItem(
        title: "⚠︎ \(warnings.count) settings problem(s)", action: #selector(showWarnings), keyEquivalent: "")
      w.target = self
      menu.addItem(w)
    }
    menu.addItem(.separator())
    let version = NSMenuItem(title: "Notched \(Notched.version)", action: nil, keyEquivalent: "")
    version.isEnabled = false
    menu.addItem(version)
    menu.addItem(NSMenuItem(title: "Quit Notched", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
  }

  func item(_ title: String, _ action: Selector) -> NSMenuItem {
    let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
    i.target = self
    return i
  }

  /// The built-in display's profile, for the menu.
  func notchStatus() -> String {
    guard let builtIn = activeDisplayFacts().first(where: \.isBuiltIn) else { return "No built-in display" }
    guard let p = ProfileStore.profile(for: builtIn.key, in: ProfileStore.folder()) else {
      return "No profile for \(builtIn.displayKey)"
    }
    return p.status.isAuthoritative
      ? "Profile \(p.status.rawValue): copies are drawn" : "Profile \(p.status.rawValue): not used until measured"
  }

  // MARK: actions

  @objc func allowScreenRecording() { ScreenRecording.request() }
  @objc func openSettings() {
    _ = try? store.createIfMissing()
    NSWorkspace.shared.open(store.file)
  }
  @objc func openProfiles() { NSWorkspace.shared.open(ProfileStore.folder()) }
  @objc func showWarnings() {
    let alert = NSAlert()
    alert.messageText = "Settings problems"
    alert.informativeText = store.settings().warnings.joined(separator: "\n")
    alert.runModal()
  }

  @objc func toggleNotch() {
    let on = store.settings().settings.notchCopy
    do {
      try store.set(["notch", "copy"], .bool(!on))
      pill.show(on ? "Notch copy off" : "Notch copy on", on: nil, seconds: 2)
    } catch {
      pill.show("Could not change the setting\n\(error)", on: nil, seconds: 6)
    }
  }

  @objc func captureFull() { start(kind: .display, delayed: false) }
  @objc func capturePreset() { start(kind: .preset, delayed: true) }
  @objc func repeatLast() {
    guard let last else { return }
    run(last)
  }

  @objc func captureRegion() { choose(windowMode: false) }
  @objc func captureWindow() { choose(windowMode: true) }

  /// Starts a capture of the display the settings name.
  func start(kind: CaptureRequest.Kind, delayed: Bool) {
    let displays = activeDisplayFacts()
    guard let d = chooseDisplay(store.settings().settings.display, among: displays, pointer: NSEvent.mouseLocation)
    else {
      fail(AtlasError(.display, "the display in capture.display is not active"))
      return
    }
    run(CaptureRequest(kind: kind, displayID: d.displayID, delayed: delayed))
  }

  func choose(windowMode: Bool) {
    guard !busy, permitted() else { return }
    busy = true
    overlay.begin(displays: activeDisplayFacts(), windowMode: windowMode) { [weak self] choice in
      guard let self else { return }
      self.busy = false
      switch choice {
      case .cancelled: return
      case .region(let d, let r, let delayed):
        self.run(CaptureRequest(kind: .region(r), displayID: d.displayID, delayed: delayed))
      case .window(let d, let id, let delayed):
        self.run(CaptureRequest(kind: .window(id), displayID: d.displayID, delayed: delayed))
      }
    }
  }

  /// Whether Screen Recording is allowed; if not, explains why it is needed and offers to open its settings.
  func permitted() -> Bool {
    if ScreenRecording.allowed { return true }
    let alert = NSAlert()
    alert.messageText = "Notched needs Screen Recording"
    alert.informativeText =
      "To capture the screen, Notched must be allowed in System Settings > Privacy & Security > Screen Recording. Notched notices the change on returning to it."
    alert.addButton(withTitle: "Open System Settings")
    alert.addButton(withTitle: "Cancel")
    NSApp.activate(ignoringOtherApps: true)
    if alert.runModal() == .alertFirstButtonReturn { ScreenRecording.request() }
    return false
  }

  /// Makes a capture: the countdown, if any, then the capture, the files, and the feedback.
  func run(_ request: CaptureRequest) {
    guard !busy, permitted() else { return }
    guard let display = activeDisplayFacts().first(where: { $0.displayID == request.displayID }) else {
      fail(AtlasError(.display, "display \(request.displayID) is no longer active"))
      return
    }
    let (settings, _) = store.settings(sections: display.settingsSections)
    let scale = display.geometry.scale
    let target: CaptureTarget
    var regionLabel = "full"
    switch request.kind {
    case .display: target = .display
    case .preset:
      regionLabel = settings.preset.rawValue
      target = .rect(
        regionRect(
          settings.preset, pointWidth: Int(display.geometry.pointWidth), pointHeight: Int(display.geometry.pointHeight),
          scale: scale))
    case .region(let r):
      regionLabel = "region"
      guard
        let px = snappedRect(
          r, pointWidth: Int(display.geometry.pointWidth), pointHeight: Int(display.geometry.pointHeight), scale: scale)
      else {
        fail(AtlasError(.usage, "the region is not on the display"))
        return
      }
      target = .rect(px)
    case .window(let id):
      regionLabel = "window"
      target = .window(id)
    }
    last = request
    busy = true
    let screen = NSScreen.screens.first { screenID($0) == display.displayID }
    let delay = request.delayed ? settings.delayedCaptureDelay : settings.captureDelay
    if delay > 0 {
      if settings.outline, case .rect(let px) = target { outline.show(globalRect(px, on: display)) }
      if settings.outline, case .display = target { outline.show(display.globalFrame) }
      countDown(delay, hud: settings.hud, screen: screen) { [weak self] in
        self?.capture(target, display: display, settings: settings, region: regionLabel)
      }
    } else {
      capture(target, display: display, settings: settings, region: regionLabel)
    }
  }

  /// Shows "Screenshot in N" for each whole second left, then calls `done`: a delay of 2.5 s shows 3 for half a
  /// second, then 2, then 1.
  func countDown(_ delay: Double, hud: Bool, screen: NSScreen?, done: @escaping () -> Void) {
    countdownLeft = Int(delay.rounded(.up))
    countdownDone = done
    countdownHUD = hud
    countdownScreen = screen
    scheduleTick(after: delay - Double(countdownLeft - 1))
  }

  var countdownLeft = 0
  var countdownDone: (() -> Void)?
  var countdownHUD = false
  var countdownScreen: NSScreen?

  func scheduleTick(after seconds: Double) {
    if countdownHUD { pill.show("Screenshot in \(countdownLeft)", on: countdownScreen) }
    countdown = Timer.scheduledTimer(
      timeInterval: seconds, target: self, selector: #selector(countdownTick), userInfo: nil, repeats: false)
  }

  @objc func countdownTick() {
    countdownLeft -= 1
    if countdownLeft > 0 {
      scheduleTick(after: 1)
      return
    }
    let done = countdownDone
    countdownDone = nil
    done?()
  }

  /// A rectangle of a display's pixels in AppKit's global coordinates.
  func globalRect(_ px: PixelRect, on d: DisplayFacts) -> CGRect {
    let s = d.geometry.scale
    let f = d.globalFrame
    return CGRect(
      x: f.minX + Double(px.x) / s, y: f.maxY - Double(px.maxY) / s, width: Double(px.width) / s,
      height: Double(px.height) / s)
  }

  func capture(_ target: CaptureTarget, display: DisplayFacts, settings: Settings, region: String) {
    pill.hide()
    outline.hide()
    // let the window server take the pill and outline off screen before capturing
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      Task { @MainActor in
        defer { self.busy = false }
        do {
          let still = try await captureStill(target, on: display, cursor: settings.captureCursor)
          let profile = ProfileStore.profile(for: display.key, in: ProfileStore.folder())
          let result = try deliver(still, settings: settings, profile: profile, region: region)
          play("Tink", if: settings.sound)
          if settings.hud {
            self.pill.show(
              self.summary(result), on: NSScreen.screens.first { screenID($0) == display.displayID }, seconds: 6)
          }
        } catch let e as AtlasError {
          self.fail(e)
        } catch {
          self.fail(AtlasError(.capture, "\(error)"))
        }
      }
    }
  }

  func summary(_ r: StillResult) -> String {
    var lines = [
      "\(r.still.image.width)×\(r.still.image.height) px" + (r.path.map { " · \($0.lastPathComponent)" } ?? "")
        + (r.clipboard ? " · copied" : "")
    ]
    if r.notch["applied"] == .bool(true) {
      lines.append("Notch copy: \(r.notchPath?.lastPathComponent ?? "on the clipboard")")
    } else if let reason = r.notch["reason"]?.stringValue, r.notch["refusal"] != .string("off") {
      lines.append("No notch copy: \(reason)")
    }
    return lines.joined(separator: "\n")
  }

  func fail(_ e: AtlasError) {
    busy = false
    play("Basso", if: store.settings().settings.sound)
    if e.code == .permission {
      _ = permitted()
      return
    }
    pill.show("Capture failed (\(e.code.rawValue))\n\(e.message)", on: nil, seconds: 8)
  }
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
