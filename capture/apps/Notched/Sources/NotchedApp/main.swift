// Notched: the menu bar app. From the menu: still captures of the full display, a region or a window chosen on the
// overlay, the preset region after a delay, and the last capture again; recordings of the full display or a region,
// with the time shown in the menu bar; and the notch copy on or off.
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
  var record = false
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
  /// The recording in progress, the display it is on, and the settings it started with.
  var recorder: Recorder?
  var recording: (display: DisplayFacts, settings: Settings)?
  var recordingTimer: Timer?
  /// The last capture's result, as the app reports it.
  var lastResult: JSONValue?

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
    // a menu bar manager, or a full menu bar on a display with a notch, can hide the icon
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.reportHiddenIcon() }
    // a grant in System Settings is noticed when Notched is next active, without relaunching
    NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.updateIcon() } }
  }

  /// Opening Notched again while it runs shows its menu at the pointer, for when the icon is hidden.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    showMenuAtPointer()
    return false
  }

  func showMenuAtPointer() {
    guard let menu = statusItem.menu else { return }
    NSApp.activate(ignoringOtherApps: true)
    menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
  }

  /// Says so when the menu bar icon can't be seen.
  func reportHiddenIcon() {
    guard let w = statusItem.button?.window else { return }
    let onScreen = NSScreen.screens.contains { $0.frame.intersects(w.frame) }
    guard !onScreen || !w.occlusionState.contains(.visible) else { return }
    pill.show(
      "Notched is running, but its menu bar icon is hidden (behind the notch, or by a menu bar manager).\nOpen Notched again to show its menu here.",
      on: nil, seconds: 12)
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
    repeatItem.isEnabled = last != nil && (last?.record != true || recorder == nil)
    menu.addItem(repeatItem)
    menu.addItem(.separator())
    if let recorder {
      menu.addItem(item("Stop Recording (\(elapsedText(recorder.elapsed)))", #selector(stopRecording)))
    } else {
      menu.addItem(item("Record Full Screen", #selector(recordFull)))
      menu.addItem(item("Record Region…", #selector(recordRegion)))
    }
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
  @objc func recordFull() { start(kind: .display, delayed: false, record: true) }
  @objc func recordRegion() { choose(windowMode: false, record: true) }
  @objc func capturePreset() { start(kind: .preset, delayed: true) }
  @objc func repeatLast() {
    guard let last else { return }
    run(last)
  }

  @objc func captureRegion() { choose(windowMode: false) }
  @objc func captureWindow() { choose(windowMode: true) }

  /// Starts a capture of the display the settings name.
  func start(kind: CaptureRequest.Kind, delayed: Bool, record: Bool = false) {
    let displays = activeDisplayFacts()
    guard let d = chooseDisplay(store.settings().settings.display, among: displays, pointer: NSEvent.mouseLocation)
    else {
      fail(AtlasError(.display, "the display in capture.display is not active"))
      return
    }
    run(CaptureRequest(kind: kind, displayID: d.displayID, delayed: delayed, record: record))
  }

  func choose(windowMode: Bool, record: Bool = false) {
    guard !busy, !(record && recorder != nil), permitted() else { return }
    busy = true
    overlay.begin(displays: activeDisplayFacts(), windowMode: windowMode, windows: !record) { [weak self] choice in
      guard let self else { return }
      self.busy = false
      switch choice {
      case .cancelled: return
      case .region(let d, let r, let delayed):
        self.run(CaptureRequest(kind: .region(r), displayID: d.displayID, delayed: delayed, record: record))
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
    guard !busy, !(request.record && recorder != nil), permitted() else { return }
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
      guard !request.record else {
        fail(AtlasError(.usage, "windows are captured as screenshots only"))
        return
      }
      regionLabel = "window"
      target = .window(id)
    }
    last = request
    busy = true
    let screen = NSScreen.screens.first { screenID($0) == display.displayID }
    let delay =
      request.delayed
      ? settings.delayedCaptureDelay : request.record ? settings.recordingDelay : settings.captureDelay
    let go = { [weak self] in
      guard let self else { return }
      if request.record {
        self.record(target, display: display, settings: settings, region: regionLabel)
      } else {
        self.capture(target, display: display, settings: settings, region: regionLabel)
      }
    }
    if delay > 0 {
      if settings.outline, case .rect(let px) = target { outline.show(globalRect(px, on: display)) }
      if settings.outline, case .display = target { outline.show(display.globalFrame) }
      countDown(delay, label: request.record ? "Recording" : "Screenshot", hud: settings.hud, screen: screen, done: go)
    } else {
      go()
    }
  }

  /// Shows "Screenshot in N" (or "Recording in N") and N in the menu bar for each whole second left, then calls
  /// `done`: a delay of 2.5 s shows 3 for half a second, then 2, then 1.
  func countDown(_ delay: Double, label: String, hud: Bool, screen: NSScreen?, done: @escaping () -> Void) {
    countdownLabel = label
    countdownLeft = Int(delay.rounded(.up))
    countdownDone = done
    countdownHUD = hud
    countdownScreen = screen
    scheduleTick(after: delay - Double(countdownLeft - 1))
  }

  var countdownLeft = 0
  var countdownLabel = ""
  var countdownDone: (() -> Void)?
  var countdownHUD = false
  var countdownScreen: NSScreen?

  func scheduleTick(after seconds: Double) {
    if countdownHUD { pill.show("\(countdownLabel) in \(countdownLeft)", on: countdownScreen) }
    setTitle("\(countdownLeft)")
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
    setTitle(nil)
    done?()
  }

  /// Text beside the menu bar icon: the countdown, then the recording's time.
  func setTitle(_ text: String?) {
    guard let button = statusItem.button else { return }
    button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    button.imagePosition = .imageLeft
    button.title = text.map { " ● \($0)" } ?? ""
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
          self.lastResult = result.json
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

  // MARK: recording

  /// Starts recording; the time runs in the menu bar until Stop Recording, the limit, or a failure.
  func record(_ target: CaptureTarget, display: DisplayFacts, settings: Settings, region: String) {
    pill.hide()
    var keepOutline = false
    if settings.outline, case .rect(let px) = target {
      // Notched's windows are left out of recordings, so the outline can stay up
      outline.show(globalRect(px, on: display))
      keepOutline = true
    }
    if !keepOutline { outline.hide() }
    let home = FileManager.default.homeDirectoryForCurrentUser
    let folder =
      settings.save
      ? outputFolder(settings.folder, home: home, screencaptureLocation: screencaptureLocation())
      : FileManager.default.temporaryDirectory.appendingPathComponent("Notched", isDirectory: true)
    let name = settings.template.name(date: Date(), kind: "recording", display: display.fileLabel, region: region)
    let url = availableURL(in: folder, name: name, ext: recordingExtension) {
      FileManager.default.fileExists(atPath: $0.path)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      Task { @MainActor in
        do {
          let r = try await Recorder.start(target, on: display, settings: settings, to: url) { [weak self] _ in
            Task { @MainActor in self?.stopRecording() }
          }
          self.recorder = r
          self.recording = (display, settings)
          self.busy = false
          play("Tink", if: settings.sound)
          self.startRecordingTimer()
        } catch let e as AtlasError {
          self.outline.hide()
          self.fail(e)
        } catch {
          self.outline.hide()
          self.fail(AtlasError(.capture, "\(error)"))
        }
      }
    }
  }

  func startRecordingTimer() {
    setTitle(elapsedText(0))
    recordingTimer = Timer.scheduledTimer(
      timeInterval: 0.25, target: self, selector: #selector(recordingTick), userInfo: nil, repeats: true)
  }

  @objc func recordingTick() {
    guard let recorder, let recording else { return }
    let t = recorder.elapsed
    setTitle(elapsedText(t))
    if recording.settings.recordingLimit > 0 && t >= recording.settings.recordingLimit { stopRecording() }
  }

  /// Stops the recording and reports the file: on the clipboard, opened, and summed up, as the settings say.
  @objc func stopRecording() {
    guard let recorder, let (display, settings) = recording else { return }
    self.recorder = nil
    self.recording = nil
    recordingTimer?.invalidate()
    recordingTimer = nil
    setTitle(nil)
    outline.hide()
    Task { @MainActor in
      do {
        let result = try await recorder.stop()
        let profile = ProfileStore.profile(for: display.key, in: ProfileStore.folder())
        let notch = recordingNotchRecord(
          notchPlan(
            enabled: settings.notchCopy, profile: profile, display: display.key, mode: display.mode,
            capture: result.plan.size.source), mode: display.mode)
        if settings.clipboard { copyFile(result.url) }
        if settings.openAfter { NSWorkspace.shared.open(result.url) }
        var json = result.json
        if case .object(var o) = json {
          o["ok"] = .bool(true)
          o["kind"] = .string("recording")
          o["notch"] = notch
          o["display"] = .integer(Int(display.displayID))
          o["clipboard"] = .bool(settings.clipboard)
          json = .object(o)
        }
        lastResult = json
        play("Glass", if: settings.sound)
        if settings.hud {
          var lines = [
            "\(result.plan.size.width)×\(result.plan.size.height) px · \(elapsedText(result.seconds)) · \(result.url.lastPathComponent)"
              + (settings.clipboard ? " · copied" : "")
          ]
          if notch["refusal"] == .string("recording"), let reason = notch["reason"]?.stringValue {
            lines.append("No notch copy: \(reason)")
          }
          pill.show(
            lines.joined(separator: "\n"), on: NSScreen.screens.first { screenID($0) == display.displayID },
            seconds: 6)
        }
      } catch let e as AtlasError {
        fail(e)
      } catch {
        fail(AtlasError(.capture, "\(error)"))
      }
    }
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
