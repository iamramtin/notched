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

  /// A quit during a recording finalises it first: the recording is stopped through `stop`, and the quit goes ahead
  /// once the plain file is written, without waiting for its notch copy.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard recorder != nil else { return .terminateNow }
    // stop calls `done` exactly once, on the main actor, whether recorder.stop() returns or throws
    stop { _ in NSApp.reply(toApplicationShouldTerminate: true) }
    return .terminateLater
  }

  func applicationWillTerminate(_ notification: Notification) { server?.stop() }

  /// Carries out a request once the client may make it. The decision is NotchedCore's `admission`; busy means a
  /// capture is under way or a request is waiting on one.
  func handle(_ command: Command, from client: ClientIdentity?) async -> Result<JSONValue, AtlasError> {
    let method = command.method
    let decision = admission(
      for: method, client: client, sameSigner: sameSigner(client, own), grants: store.grants(),
      busy: reply != nil || busy)
    switch decision {
    case .allow: break
    case .refuse(let e): return .failure(e)
    case .ask(let asking):
      let answer = ask(asking, for: method)
      // the prompt ran its own event loop, in which another request or a shortcut may have started a capture
      if let refused = refusal(after: answer, for: method, busy: reply != nil || busy) { return .failure(refused) }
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
      let record: Bool
      if case .recordStart = command { record = true } else { record = false }
      return await withCheckedContinuation { c in
        reply = { c.resume(returning: $0) }
        self.client = name
        begin(spec, record: record, flags: flags)
      }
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

  /// Asks whether a client may capture, and records the answer as `GrantAnswer.saved` says: Allow and Deny in the
  /// config file, Allow Once nowhere. The text names the verified signer and program, since the name is the client's
  /// own choice.
  func ask(_ client: ClientIdentity, for method: NotchedCore.Method) -> GrantAnswer {
    let alert = NSAlert()
    alert.messageText = "Allow \(client.name) to use Notched?"
    alert.informativeText = grantPrompt(client, for: method)
    // no default button, so a Return meant for something else can't grant; Esc denies
    alert.addButton(withTitle: "Allow").keyEquivalent = ""
    alert.addButton(withTitle: "Allow Once").keyEquivalent = ""
    alert.addButton(withTitle: "Deny").keyEquivalent = "\u{1b}"
    // above Notched's own overlay and pills
    alert.window.level = NSWindow.Level(NSWindow.Level.screenSaver.rawValue + 1)
    NSApp.activate(ignoringOtherApps: true)
    let pressed = alert.runModal()
    let answer: GrantAnswer =
      pressed == .alertFirstButtonReturn ? .allow : pressed == .alertThirdButtonReturn ? .deny : .allowOnce
    if let decision = answer.saved {
      do { try store.setGrant(client.key, decision) } catch {
        pill.show("The grant could not be saved\n\(error)", on: nil, seconds: 6)
      }
    }
    return answer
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
      "warnings": .array(
        appWarnings(settings: warnings, shortcuts: hotkeys.problems, bannersRefused: bannersRefused).map {
          .string($0)
        }),
    ])
  }
}
