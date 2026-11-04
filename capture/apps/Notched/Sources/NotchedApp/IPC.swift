// The app's socket: requests from the notched command line and other clients, checked against their code signature
// and the grants in the config file, and carried out as the menu would.
import AppKit
import NotchAtlasCore
import NotchAtlasMac
import NotchedCapture
import NotchedCore

extension AppController {
  func startServer() {
    let url = socketURL()
    let server = LineServer(url: url) { [weak self] peer, line in
      await RPC.respond(to: line) { command in
        guard let self else { return .failure(AtlasError(.capture, "Notched is quitting")) }
        let client = peer.auditToken.flatMap(clientIdentity(auditToken:))
        return await self.handle(command, from: client)
      }
    }
    do {
      try server.start()
      self.server = server
    } catch let e as AtlasError {
      pill.show("The command line can't reach Notched\n\(e.message)", on: nil, seconds: 10)
    } catch {
      pill.show("The command line can't reach Notched\n\(error)", on: nil, seconds: 10)
    }
  }

  func applicationWillTerminate(_ notification: Notification) { server?.stop() }

  /// Carries out a request once the client may make it.
  func handle(_ command: Command, from client: ClientIdentity?) async -> Result<JSONValue, AtlasError> {
    // refused before any prompt, so a grant is never asked for over the overlay or a countdown
    if isCapture(command), reply != nil || busy {
      return .failure(AtlasError(.capture, "Notched is busy with another capture"))
    }
    switch authorise(command.method, client: client, sameSigner: sameSigner(client, own), grants: store.grants()) {
    case .allowed: break
    case .denied(let why): return .failure(AtlasError(.permission, why))
    case .ask:
      guard let client, ask(client, for: command.method) else {
        return .failure(AtlasError(.permission, "the client was not allowed to capture"))
      }
    }
    // the prompt runs its own event loop, in which another request or a shortcut may have started a capture
    if isCapture(command), reply != nil || busy {
      return .failure(AtlasError(.capture, "Notched is busy with another capture"))
    }
    let name = client.map(\.name) ?? "a client"
    switch command {
    case .status: return .success(status())
    case .last: return .success(lastResult ?? .null)
    case .configGet(let key):
      let json = store.settings().settings.json
      return .success(key.map { json[$0] ?? .null } ?? json)
    case .configSet(let key, let value):
      do {
        try store.set(key.split(separator: ".").map(String.init), value)
        reloadHotkeys()
        return .success(value.json)
      } catch let e as AtlasError {
        return .failure(e)
      } catch {
        return .failure(AtlasError(.file, "\(error)"))
      }
    case .recordStop:
      return await withCheckedContinuation { c in stop(by: name) { c.resume(returning: $0) } }
    case .capture(let spec, let flags), .recordStart(let spec, let flags):
      guard reply == nil, !busy else { return .failure(AtlasError(.capture, "Notched is busy with another capture")) }
      let record: Bool
      if case .recordStart = command { record = true } else { record = false }
      return await withCheckedContinuation { c in
        reply = { c.resume(returning: $0) }
        self.client = name
        begin(spec, record: record, flags: flags)
      }
    }
  }

  func isCapture(_ c: Command) -> Bool {
    switch c {
    case .capture, .recordStart: return true
    default: return false
    }
  }

  /// Starts what a request asks for; the outcome goes to `reply`.
  func begin(_ spec: CaptureSpec, record: Bool, flags: [String: String]) {
    switch spec {
    case .full: start(kind: .display, delayed: false, record: record, flags: flags)
    case .preset(let region):
      var f = flags
      f["capture.preset"] = region.rawValue
      start(kind: .preset, delayed: false, record: record, flags: f)
    case .rect(let r): start(kind: .region(r), delayed: false, record: record, flags: flags)
    case .window(let id):
      guard let d = display(ofWindow: id) else {
        return abort(AtlasError(.capture, "window \(id) is not on screen"))
      }
      run(CaptureRequest(kind: .window(id), displayID: d.displayID, delayed: false, flags: flags))
    case .choose(let windowMode): choose(windowMode: windowMode, record: record, flags: flags)
    }
  }

  /// The display holding most of a window.
  func display(ofWindow id: UInt32) -> DisplayFacts? {
    guard let w = onScreenWindows().first(where: { $0.id == id }) else { return nil }
    return activeDisplayFacts().max { a, b in
      area(CGDisplayBounds(a.displayID).intersection(w.bounds))
        < area(CGDisplayBounds(b.displayID).intersection(w.bounds))
    }
  }

  private func area(_ r: CGRect) -> Double { r.isNull ? 0 : r.width * r.height }

  /// Asks whether a client may capture: Allow and Deny are recorded in the config file; Allow Once is not.
  func ask(_ client: ClientIdentity, for method: NotchedCore.Method) -> Bool {
    let alert = NSAlert()
    alert.messageText = "Allow \(client.name) to use Notched?"
    alert.informativeText =
      "\(client.signingID) asks to \(method == .configSet ? "change a setting" : "capture the screen"). "
      + (client.certificate == nil
        ? "It has no signing certificate, so a rebuilt copy will ask again." : "It is signed with a certificate.")
      + "\n\nGrants are listed in Settings and kept in the config file as \(client.key)."
    // no default button, so a Return meant for something else can't grant; Esc denies
    alert.addButton(withTitle: "Allow").keyEquivalent = ""
    alert.addButton(withTitle: "Allow Once").keyEquivalent = ""
    alert.addButton(withTitle: "Deny").keyEquivalent = "\u{1b}"
    // above Notched's own overlay and pills
    alert.window.level = NSWindow.Level(NSWindow.Level.screenSaver.rawValue + 1)
    NSApp.activate(ignoringOtherApps: true)
    let answer = alert.runModal()
    let decision: GrantDecision? =
      answer == .alertFirstButtonReturn ? .allow : answer == .alertThirdButtonReturn ? .deny : nil
    if let decision {
      do { try store.setGrant(client.key, decision) } catch {
        pill.show("The grant could not be saved\n\(error)", on: nil, seconds: 6)
      }
    }
    return answer != .alertThirdButtonReturn
  }

  /// The app's state for `status`.
  func status() -> JSONValue {
    let (_, warnings) = store.settings()
    let displays: [JSONValue] = activeDisplayFacts().map { d in
      let p = ProfileStore.profile(for: d.key, in: ProfileStore.folder())
      return .object([
        "id": .integer(Int(d.displayID)), "key": .string(d.displayKey), "main": .bool(d.isMain),
        "builtIn": .bool(d.isBuiltIn), "mode": .string(d.mode.description),
        "profile": p.map { .string($0.status.rawValue) } ?? .null,
      ])
    }
    let shortcuts: [JSONValue] = hotkeys.entries.map { e in
      .object([
        "keys": .string(e.binding.keys), "label": .string(e.label),
        "tap": e.binding.tap.map { .string($0.rawValue) } ?? .null,
        "hold": e.binding.hold.map { .string($0.rawValue) } ?? .null,
        "problem": e.problem.map { .string($0) } ?? .null,
      ])
    }
    return .object([
      "version": .string(Notched.version), "permission": .bool(ScreenRecording.allowed), "busy": .bool(busy),
      "recording": recorder.map { r in
        .object(["seconds": .number((r.elapsed * 10).rounded() / 10), "path": .string(r.url.path)])
      } ?? .null,
      "displays": .array(displays), "shortcuts": .array(shortcuts),
      "warnings": .array((warnings + hotkeys.problems).map { .string($0) }),
    ])
  }
}
