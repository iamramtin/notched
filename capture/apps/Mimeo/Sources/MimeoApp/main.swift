// Mimeo: the menu bar app. From the menu, shortcuts, or the socket: still captures of the full display, a region or
// a window chosen on the overlay, the preset region after a delay, and the last capture again; recordings of the full
// display or a region, with the time shown in the menu bar; and the notch copy on or off.
import AppKit
import MimeoCapture
import MimeoCore
import NotchedCore
import NotchedMac
import UserNotifications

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
  /// Settings from the request, as the command-line layer.
  var flags: [String: String] = [:]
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
  /// Answers the request that started the capture in progress, if one did; and the client that sent it.
  var reply: ((Result<JSONValue, NotchedError>) -> Void)?
  var client: String?
  var hotkeys: Hotkeys!
  var installed: (bindings: [HotkeyBinding], hold: Double)?
  var server: LineServer?
  let own = ownIdentity()
  var settingsWindow: NSWindow?
  let bannerClicks = BannerClicks()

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
        FileHandle.standardError.write(Data(("mimeo: " + notes.joined(separator: "\nnotched: ") + "\n").utf8))
      }
    } catch {
      pill.show("Settings could not be created\n\(error)", on: nil, seconds: 8)
    }
    UNUserNotificationCenter.current().delegate = bannerClicks
    hotkeys = Hotkeys(
      perform: { [weak self] in self?.perform($0) }, isRecording: { [weak self] in self?.recorder != nil })
    reloadHotkeys()
    startServer()
    // a menu bar manager, or a full menu bar on a display with a notch, can hide the icon
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.reportHiddenIcon() }
    // a grant in System Settings is noticed when Mimeo is next active, without relaunching
    NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.updateIcon() } }
  }

  /// Opening Mimeo again while it runs shows its menu at the pointer, for when the icon is hidden.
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
      "Mimeo is running, but its menu bar icon is hidden (behind the notch, or by a menu bar manager).\nOpen Mimeo again to show its menu here.",
      on: nil, seconds: 12)
  }

  func updateIcon() {
    let symbol = ScreenRecording.allowed ? "camera.viewfinder" : "exclamationmark.triangle"
    statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Mimeo")
    statusItem.button?.image?.isTemplate = true
  }

  // MARK: menu

  func menuNeedsUpdate(_ menu: NSMenu) {
    updateIcon()
    reloadHotkeys()
    menu.removeAllItems()
    let (settings, settingsWarnings) = store.settings()
    let warnings = appWarnings(
      settings: settingsWarnings, shortcuts: hotkeys.problems, bannersRefused: bannersRefused)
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
    let prefs = item("Settings…", #selector(showSettings))
    prefs.keyEquivalent = ","
    menu.addItem(prefs)
    menu.addItem(item("Open Settings File", #selector(openSettings)))
    menu.addItem(item("Open Profiles Folder", #selector(openProfiles)))
    if !warnings.isEmpty {
      let w = NSMenuItem(
        title: "⚠︎ \(warnings.count) settings or shortcut problem(s)", action: #selector(showWarnings),
        keyEquivalent: "")
      w.target = self
      menu.addItem(w)
    }
    menu.addItem(.separator())
    let version = NSMenuItem(title: "Mimeo \(Mimeo.version)", action: nil, keyEquivalent: "")
    version.isEnabled = false
    menu.addItem(version)
    menu.addItem(NSMenuItem(title: "Quit Mimeo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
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
    alert.messageText = "Settings and shortcut problems"
    alert.informativeText = appWarnings(
      settings: store.settings().warnings, shortcuts: hotkeys.problems, bannersRefused: bannersRefused
    ).joined(separator: "\n\n")
    if bannersRefused {
      alert.addButton(withTitle: "Open Notification Settings")
      alert.addButton(withTitle: "OK")
    }
    if alert.runModal() == .alertFirstButtonReturn && bannersRefused {
      NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }
  }

  /// macOS refused Mimeo's last notification request.
  var bannersRefused = false

  /// Posts a banner and keeps macOS's answer: when it refuses, a pill says so the first time, and the menu's problems
  /// list it, with a button to the setting, until a banner gets through.
  func notify(_ title: String, _ body: String, file: URL?) {
    banner(title, body, file: file) { [weak self] refused in
      guard let self else { return }
      if refused && !self.bannersRefused {
        self.pill.show(
          "Banners are off: macOS doesn't allow notifications from Mimeo\nThe menu's ⚠︎ item opens the setting",
          on: nil, seconds: 8)
      }
      self.bannersRefused = refused
    }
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
  func start(kind: CaptureRequest.Kind, delayed: Bool, record: Bool = false, flags: [String: String] = [:]) {
    let displays = activeDisplayFacts()
    let setting = store.settings(flags: flags).settings.display
    guard let d = chooseDisplay(setting, among: displays, pointer: NSEvent.mouseLocation) else {
      abort(NotchedError(.display, "the display in capture.display (\(setting)) is not active"))
      return
    }
    run(CaptureRequest(kind: kind, displayID: d.displayID, delayed: delayed, record: record, flags: flags))
  }

  func choose(windowMode: Bool, record: Bool = false, flags: [String: String] = [:]) {
    guard !busy else { return refuseWhileBusy() }
    guard !(record && recorder != nil) else { return abort(NotchedError(.capture, "a recording is already running")) }
    guard permitted() else { return abort(NotchedError(.permission, "Screen Recording is not allowed for Mimeo")) }
    busy = true
    let shown = overlay.begin(displays: activeDisplayFacts(), windowMode: windowMode, windows: !record) {
      [weak self] choice in
      guard let self else { return }
      self.busy = false
      switch choice {
      case .cancelled:
        self.finish(.failure(NotchedError(.capture, "cancelled on the overlay")))
      case .region(let d, let r, let delayed):
        self.run(
          CaptureRequest(
            kind: .region(r), displayID: d.displayID, delayed: delayed, record: record, flags: flags))
      case .window(let d, let id, let delayed):
        self.run(CaptureRequest(kind: .window(id), displayID: d.displayID, delayed: delayed, flags: flags))
      }
    }
    if !shown { abort(NotchedError(.display, "no display could show the overlay")) }
  }

  /// Whether Screen Recording is allowed; if not, explains why it is needed and offers to open its settings.
  func permitted() -> Bool {
    if ScreenRecording.allowed { return true }
    let alert = NSAlert()
    alert.messageText = "Mimeo needs Screen Recording"
    alert.informativeText =
      "To capture the screen, Mimeo must be allowed in System Settings > Privacy & Security > Screen Recording. Mimeo notices the change on returning to it."
    alert.addButton(withTitle: "Open System Settings")
    alert.addButton(withTitle: "Cancel")
    NSApp.activate(ignoringOtherApps: true)
    if alert.runModal() == .alertFirstButtonReturn { ScreenRecording.request() }
    return false
  }

  /// Makes a capture: the countdown, if any, then the capture, the files, and the feedback.
  func run(_ request: CaptureRequest) {
    guard !busy else { return refuseWhileBusy() }
    guard !(request.record && recorder != nil) else {
      return abort(NotchedError(.capture, "a recording is already running"))
    }
    guard permitted() else { return abort(NotchedError(.permission, "Screen Recording is not allowed for Mimeo")) }
    guard let display = activeDisplayFacts().first(where: { $0.displayID == request.displayID }) else {
      abort(NotchedError(.display, "display \(request.displayID) is no longer active"))
      return
    }
    let (settings, _) = store.settings(sections: display.settingsSections, flags: request.flags)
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
        abort(NotchedError(.usage, "the region is not on the display"))
        return
      }
      target = .rect(px)
    case .window(let id):
      guard !request.record else {
        abort(NotchedError(.usage, "windows are captured as screenshots only"))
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
    // common modes, so the countdown runs while a menu or an alert is open
    let t = Timer(
      timeInterval: seconds, target: self, selector: #selector(countdownTick), userInfo: nil, repeats: false)
    RunLoop.main.add(t, forMode: .common)
    countdown = t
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
          if settings.banner {
            self.notify(
              self.client.map { "Screenshot for \($0)" } ?? "Screenshot", self.summary(result),
              file: result.notchPath ?? result.path)
          }
          if settings.hud || self.client != nil {
            self.pill.show(
              self.forClient(self.summary(result)), on: NSScreen.screens.first { screenID($0) == display.displayID },
              seconds: 6)
          }
          self.finish(.success(result.json))
        } catch let e as NotchedError {
          self.abort(e)
        } catch {
          self.abort(NotchedError(.capture, "\(error)"))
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
      // Mimeo's windows are left out of recordings, so the outline can stay up
      outline.show(globalRect(px, on: display))
      keepOutline = true
    }
    if !keepOutline { outline.hide() }
    let home = FileManager.default.homeDirectoryForCurrentUser
    let folder =
      settings.save
      ? outputFolder(settings.folder, home: home, screencaptureLocation: screencaptureLocation())
      : FileManager.default.temporaryDirectory.appendingPathComponent("Mimeo", isDirectory: true)
    let name = settings.recordingTemplate.name(
      date: Date(), kind: "recording", display: display.fileLabel, region: region)
    let url = availableURL(in: folder, name: name, ext: recordingExtension, companions: ["notch.\(recordingExtension)"])
    {
      FileManager.default.fileExists(atPath: $0.path)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      Task { @MainActor in
        do {
          let r = try await Recorder.start(target, on: display, settings: settings, to: url) { [weak self] _ in
            Task { @MainActor in self?.stop() }
          }
          self.recorder = r
          self.recording = (display, settings)
          self.busy = false
          // the stream may have ended between starting and here, when stop() had no recorder to stop
          if r.endedEarly != nil { DispatchQueue.main.async { self.stop() } }
          play("Tink", if: settings.sound)
          if self.client != nil { self.pill.show(self.forClient("Recording started"), on: nil, seconds: 3) }
          self.startRecordingTimer()
          self.finish(
            .success(
              .object([
                "recording": .bool(true), "path": .string(url.path), "width": .integer(r.plan.size.width),
                "height": .integer(r.plan.size.height),
              ])))
        } catch let e as NotchedError {
          self.outline.hide()
          self.abort(e)
        } catch {
          self.outline.hide()
          self.abort(NotchedError(.capture, "\(error)"))
        }
      }
    }
  }

  func startRecordingTimer() {
    setTitle(elapsedText(0))
    // common modes, so the time and the limit run while a menu or an alert is open
    let t = Timer(timeInterval: 0.25, target: self, selector: #selector(recordingTick), userInfo: nil, repeats: true)
    RunLoop.main.add(t, forMode: .common)
    recordingTimer = t
  }

  @objc func recordingTick() {
    guard let recorder, let recording else { return }
    let t = recorder.elapsed
    setTitle(elapsedText(t))
    if recording.settings.recordingLimit > 0 && t >= recording.settings.recordingLimit { stop() }
  }

  @objc func stopRecording() { stop() }

  /// Stops the recording and reports the file: on the clipboard, opened, and summed up, as the settings say; `done`
  /// gets the result.
  func stop(by requester: String? = nil, done: ((Result<JSONValue, NotchedError>) -> Void)? = nil) {
    guard let recorder, let (display, settings) = recording else {
      done?(.failure(NotchedError(.capture, "no recording is running")))
      return
    }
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
        let plan = recordingNotchPlan(
          enabled: settings.notchCopy, profile: profile, display: display.key, mode: display.mode,
          size: result.plan.size)
        let record = notchRecord(plan, mode: display.mode)
        // drawn after Stop from the plain file, which is reported now; the copy follows (see makeNotchCopy)
        var copy: (plan: NotchPlan, url: URL)?
        if case .success(let p) = plan { copy = (p, recordingNotchURL(result.url)) }
        var clipboardChange: Int?
        if settings.clipboard {
          copyFile(result.url)
          clipboardChange = NSPasteboard.general.changeCount
        }
        if settings.openAfter && copy == nil { NSWorkspace.shared.open(result.url) }
        let json = result.json.merging([
          "ok": .bool(true), "kind": .string("recording"),
          "notch": copy == nil ? record : recordingNotchRecord(record, written: false),
          "notchPath": copy.map { .string($0.url.path) } ?? .null,
          "display": .integer(Int(display.displayID)), "clipboard": .bool(settings.clipboard),
        ])
        lastResult = json
        play("Glass", if: settings.sound)
        if settings.banner && copy == nil {
          notify(
            requester.map { "Recording for \($0)" } ?? "Recording",
            "\(elapsedText(result.seconds)) · \(result.url.lastPathComponent)", file: result.url)
        }
        done?(.success(json))
        if settings.hud || requester != nil || result.interruption != nil {
          var lines = [
            "\(result.plan.size.width)×\(result.plan.size.height) px · \(elapsedText(result.seconds)) · \(result.url.lastPathComponent)"
              + (settings.clipboard ? " · copied" : "")
          ]
          if let copy {
            lines.append("Notch copy: writing \(copy.url.lastPathComponent)…")
          } else if let reason = record["reason"]?.stringValue, record["refusal"] != .string("off") {
            lines.append("No notch copy: \(reason)")
          }
          if let requester { lines.insert("For \(requester)", at: 0) }
          if let i = result.interruption { lines.append("Ended before Stop: \(i.message)") }
          pill.show(
            lines.joined(separator: "\n"), on: NSScreen.screens.first { screenID($0) == display.displayID },
            seconds: 6)
        }
        if let copy {
          makeNotchCopy(
            of: result, plan: copy.plan, record: record, to: copy.url, reported: json, display: display,
            settings: settings, requester: requester, clipboardChange: clipboardChange)
        }
      } catch let e as NotchedError {
        fail(e)
        done?(.failure(e))
      } catch {
        let e = NotchedError(.capture, "\(error)")
        fail(e)
        done?(.failure(e))
      }
    }
  }

  /// Writes a recording's notch copy from its plain file, off the main thread, then reports it: `last` (while it is
  /// still this recording), the clipboard (while it still holds the plain file), opening it, the banner, and the pill,
  /// as the settings say. A failure removes the partial copy and says why; the plain recording stands either way.
  func makeNotchCopy(
    of result: RecordingResult, plan: NotchPlan, record: JSONValue, to url: URL, reported: JSONValue,
    display: DisplayFacts, settings: Settings, requester: String?, clipboardChange: Int?
  ) {
    let mask = NotchMask(plan)
    let source = result.url
    Task.detached(priority: .utility) {
      let outcome: Result<RecordingNotchCopy, NotchedError>
      do {
        outcome = .success(try await writeRecordingNotchCopy(of: source, mask: mask, record: record, to: url))
      } catch let e as NotchedError {
        outcome = .failure(e)
      } catch {
        outcome = .failure(NotchedError(.file, "\(error)"))
      }
      await MainActor.run {
        self.notchCopyFinished(
          outcome, of: result, record: record, reported: reported, display: display, settings: settings,
          requester: requester, clipboardChange: clipboardChange)
      }
    }
  }

  func notchCopyFinished(
    _ outcome: Result<RecordingNotchCopy, NotchedError>, of result: RecordingResult, record: JSONValue,
    reported: JSONValue, display: DisplayFacts, settings: Settings, requester: String?, clipboardChange: Int?
  ) {
    let screen = NSScreen.screens.first { screenID($0) == display.displayID }
    let finished: JSONValue
    switch outcome {
    case .success(let copy):
      finished = reported.merging(["notch": recordingNotchRecord(record, written: true)])
      if let clipboardChange, NSPasteboard.general.changeCount == clipboardChange { copyFile(copy.url) }
      if settings.openAfter { NSWorkspace.shared.open(copy.url) }
      if settings.banner {
        notify(
          requester.map { "Recording for \($0)" } ?? "Recording",
          "\(elapsedText(result.seconds)) · \(copy.url.lastPathComponent)", file: copy.url)
      }
      if settings.hud || requester != nil {
        pill.show(
          (requester.map { "For \($0)\n" } ?? "") + "Notch copy: \(copy.url.lastPathComponent)", on: screen, seconds: 4)
      }
    case .failure(let e):
      finished = reported.merging(["notch": failedNotchRecord(e, mode: display.mode), "notchPath": .null])
      if settings.openAfter { NSWorkspace.shared.open(result.url) }
      pill.show("No notch copy for \(result.url.lastPathComponent)\n\(e.message)", on: screen, seconds: 8)
    }
    if lastResult?["path"] == reported["path"] { lastResult = finished }
  }

  /// A failure shown, and sent to the request that started the capture. Only for the capture in hand: a capture
  /// asked for while another runs is refused with `refuseWhileBusy`, which leaves the running one alone.
  func abort(_ e: NotchedError) {
    busy = false
    fail(e)
    finish(.failure(e))
  }

  /// A capture asked for from the menu or a shortcut while another is under way: said in a pill, and nothing else
  /// changes. Requests from the socket are refused before they get this far.
  func refuseWhileBusy() {
    play("Basso", if: store.settings().settings.sound)
    pill.show("Mimeo is busy with another capture", on: nil, seconds: 3)
  }

  /// Answers the request that started the capture in progress, if any.
  func finish(_ r: Result<JSONValue, NotchedError>) {
    let r0 = reply
    reply = nil
    client = nil
    r0?(r)
  }

  /// Pill text, saying who the capture was for when a client asked for it.
  func forClient(_ text: String) -> String { client.map { "For \($0)\n\(text)" } ?? text }

  // MARK: shortcuts

  /// Registers the shortcuts in the settings when they have changed.
  func reloadHotkeys() {
    let s = store.settings().settings
    guard installed.map({ $0.bindings != s.bindings || $0.hold != s.holdSeconds }) ?? true else { return }
    hotkeys.install(s.bindings, holdSeconds: s.holdSeconds)
    installed = (s.bindings, s.holdSeconds)
    let problems = hotkeys.problems
    if !problems.isEmpty {
      pill.show("Shortcut problems:\n" + problems.joined(separator: "\n"), on: nil, seconds: 10)
    }
  }

  func perform(_ action: Action) {
    switch action {
    case .full: captureFull()
    case .region: captureRegion()
    case .window: captureWindow()
    case .screenshot: capturePreset()
    case .record:
      if recorder != nil { stop() } else { start(kind: .preset, delayed: false, record: true) }
    case .repeat: repeatLast()
    case .notch: toggleNotch()
    }
  }

  /// Shows a failure. It doesn't change `busy`: the capture that failed resets that itself.
  func fail(_ e: NotchedError) {
    play("Basso", if: store.settings().settings.sound)
    // without Screen Recording, permitted() has already explained; a refusal despite it shows as any failure
    if e.code == .permission && !ScreenRecording.allowed { return }
    pill.show("Capture failed (\(e.code.rawValue))\n\(e.message)", on: nil, seconds: 8)
  }
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
