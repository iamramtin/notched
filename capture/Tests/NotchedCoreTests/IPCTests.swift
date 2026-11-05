import Foundation
import NotchAtlasCore
import NotchedCore
import Testing

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#endif

@Suite struct HoldMachineTests {
  let hyper = HotkeyBinding(keys: "hyper+r", tap: .screenshot, hold: .record)
  let full = HotkeyBinding(keys: "ctrl+shift+cmd+3", tap: .full, hold: nil)
  let record = HotkeyBinding(keys: "ctrl+shift+cmd+5", tap: .record, hold: nil)

  func machine() -> HoldMachine { HoldMachine(bindings: [1: hyper, 2: full, 3: record], holdSeconds: 0.4) }

  @Test func aTapOnlyShortcutActsOnThePress() {
    var m = machine()
    #expect(m.press(2, recording: false) == [.perform(.full)])
    #expect(m.press(2, recording: false) == [], "key repeat")
    #expect(m.release(2) == [])
    #expect(m.press(2, recording: false) == [.perform(.full)])
  }

  @Test func aQuickReleaseTaps() {
    var m = machine()
    #expect(m.press(1, recording: false) == [.startHoldTimer(id: 1, seconds: 0.4)])
    #expect(m.release(1) == [.cancelHoldTimer(id: 1), .perform(.screenshot)])
    #expect(m.holdElapsed(1) == [], "a timer that fires late does nothing")
  }

  @Test func stayingDownHolds() {
    var m = machine()
    _ = m.press(1, recording: false)
    #expect(m.holdElapsed(1) == [.perform(.record)])
    #expect(m.release(1) == [])
  }

  /// Shot ran the tap action here, taking a screenshot instead of stopping the recording a hold had started.
  @Test func aTapStopsARecordingAHoldStarted() {
    var m = machine()
    _ = m.press(1, recording: false)
    _ = m.holdElapsed(1)
    _ = m.release(1)
    #expect(m.press(1, recording: true) == [.perform(.record)])
    #expect(m.release(1) == [])
    #expect(m.holdElapsed(1) == [])
  }

  @Test func anyRecordShortcutStopsARecording() {
    var m = machine()
    #expect(m.press(3, recording: true) == [.perform(.record)])
    #expect(m.press(2, recording: true) == [.perform(.full)], "other shortcuts still work while recording")
  }

  @Test func anUnknownShortcutDoesNothing() {
    var m = machine()
    #expect(m.press(9, recording: false) == [])
    #expect(m.release(9) == [])
  }
}

@Suite struct CommandTests {
  func decode(_ method: String, _ params: JSONValue? = nil) -> Result<Command, RequestError> {
    decodeCommand(method: method, params: params)
  }

  @Test func capturesDecode() throws {
    #expect(try decode("capture").get() == .capture(.full, settings: [:]))
    #expect(
      try decode("capture", j(#"{"target": "region", "rect": [10, 20.5, 300, 200]}"#)).get()
        == .capture(.rect(Rect(x: 10, y: 20.5, width: 300, height: 200)), settings: [:]))
    #expect(
      try decode("capture", j(#"{"target": "region", "preset": "Top Half"}"#)).get()
        == .capture(.preset(.topHalf), settings: [:]))
    #expect(
      try decode("capture", j(#"{"target": "region"}"#)).get() == .capture(.choose(windowMode: false), settings: [:]))
    #expect(
      try decode("capture", j(#"{"target": "window"}"#)).get() == .capture(.choose(windowMode: true), settings: [:]))
    #expect(
      try decode("capture", j(#"{"target": "window", "window": 4242}"#)).get() == .capture(.window(4242), settings: [:])
    )
    #expect(
      try decode("capture", j(#"{"settings": {"output.folder": "/tmp/x", "capture.delay": "2"}}"#)).get()
        == .capture(.full, settings: ["output.folder": "/tmp/x", "capture.delay": "2"]))
    #expect(
      try decode("record.start", j(#"{"target": "region"}"#)).get()
        == .recordStart(.choose(windowMode: false), settings: [:]))
  }

  @Test func badParamsNameTheField() {
    func message(_ m: String, _ p: JSONValue) -> String? {
      guard case .failure(let e) = decode(m, p) else { return nil }
      #expect(e.code == .invalidParams)
      return e.message
    }
    #expect(message("capture", j(#"{"target": "screen"}"#))?.hasPrefix("target:") == true)
    #expect(message("capture", j(#"{"target": "region", "rect": [1, 2, 3]}"#))?.hasPrefix("rect:") == true)
    #expect(message("capture", j(#"{"target": "region", "rect": [1, 2, 0, 3]}"#))?.hasPrefix("rect:") == true)
    #expect(message("capture", j(#"{"target": "region", "preset": "middle"}"#))?.hasPrefix("preset:") == true)
    #expect(message("capture", j(#"{"rect": [1, 2, 3, 4]}"#))?.contains("needs target") == true)
    #expect(
      message("capture", j(#"{"target": "region", "rect": [1, 2, 3, 4], "preset": "full"}"#))?.contains(
        "not rect and preset")
        == true)
    #expect(message("capture", j(#"{"colour": "red"}"#)) == "unknown param colour")
    #expect(message("capture", j(#"{"settings": {"recording.fps": "500"}}"#))?.contains("recording.fps") == true)
    #expect(message("capture", j(#"{"settings": {"nope": "1"}}"#))?.contains("nope is not a setting") == true)
    #expect(message("record.start", j(#"{"target": "window"}"#))?.contains("screenshots only") == true)
    #expect(message("status", j(#"{"x": 1}"#)) == "unknown param x")
    #expect(message("config.get", j(#"{"key": "capture.colour"}"#))?.hasPrefix("key:") == true)
    #expect(message("config.set", j(#"{"key": "recording.fps", "value": "0"}"#))?.contains("recording.fps") == true)
  }

  @Test func anUnknownMethodIsNotFound() {
    guard case .failure(let e) = decode("shutdown") else {
      Issue.record("decoded")
      return
    }
    #expect(e.code == .methodNotFound)
  }

  @Test func configCommandsDecode() throws {
    #expect(try decode("config.get").get() == .configGet(nil))
    #expect(try decode("config.get", j(#"{"key": "recording.fps"}"#)).get() == .configGet("recording.fps"))
    #expect(
      try decode("config.set", j(#"{"key": "recording.fps", "value": "30"}"#)).get()
        == .configSet("recording.fps", .integer(30)))
    #expect(
      try decode("config.set", j(#"{"key": "output.folder", "value": "~/Shots"}"#)).get()
        == .configSet("output.folder", .string("~/Shots")))
  }

  @Test func settingsAsJSON() {
    let j = resolveSettings(file: nil, flags: ["recording.fps": "24"]).settings.json
    #expect(j["recording.fps"] == .integer(24))
    #expect(j["output.template"] == .string("Notched-{date}_{time}"))
    #expect(j.objectValue?.count == settingKeys.count)
  }
}

@Suite struct GrantTests {
  let signed = ClientIdentity(
    signingID: "com.example.tool", certificate: String(repeating: "ab", count: 32), cdhash: "ff00")
  let adhoc = ClientIdentity(signingID: "my-tool", certificate: nil, cdhash: String(repeating: "0c", count: 20))

  @Test func keysAreShortAndStable() {
    #expect(signed.key == "com.example.tool@cert:abababababababab")
    #expect(adhoc.key == "my-tool@cdhash:0c0c0c0c0c0c0c0c")
    #expect(signed.name == "tool")
  }

  @Test func grantsRoundTripThroughTheConfigFile() throws {
    var doc = try TOMLDocument("# settings\n[capture]\ndelay = 0\n")
    try doc.set(["grants", signed.key], .string("allow"))
    try doc.set(["grants", adhoc.key], .string("deny"))
    let (g, w) = grants(from: try TOMLDocument(doc.text).root)
    #expect(w.isEmpty)
    #expect(g == [signed.key: .allow, adhoc.key: .deny])
    #expect(doc.text.hasPrefix("# settings\n"))
    try doc.remove(["grants", adhoc.key])
    #expect(grants(from: doc.root).grants == [signed.key: .allow])
    // grants are not settings
    #expect(resolveSettings(file: doc.root).warnings.isEmpty)
  }

  @Test func aBadGrantIsSkipped() throws {
    let doc = try TOMLDocument("[grants]\n\"a@cert:1\" = \"maybe\"\n")
    let (g, w) = grants(from: doc.root)
    #expect(g.isEmpty && w.count == 1)
  }

  @Test func refusedBannersAreListedWithTheOtherProblems() {
    #expect(appWarnings(settings: ["a"], shortcuts: ["b"], bannersRefused: false) == ["a", "b"])
    let all = appWarnings(settings: ["a"], shortcuts: [], bannersRefused: true)
    #expect(all == ["a", bannersRefusedWarning])
    #expect(bannersRefusedWarning.contains("System Settings > Notifications"))
  }

  @Test func whoMayDoWhat() {
    let g: [String: GrantDecision] = [signed.key: .allow, adhoc.key: .deny]
    #expect(authorise(.status, client: nil, sameSigner: false, grants: [:]) == .allowed)
    #expect(authorise(.last, client: nil, sameSigner: false, grants: [:]) == .allowed)
    #expect(authorise(.configGet, client: nil, sameSigner: false, grants: [:]) == .allowed)
    #expect(authorise(.capture, client: adhoc, sameSigner: true, grants: g) == .allowed, "same signer")
    #expect(authorise(.capture, client: signed, sameSigner: false, grants: g) == .allowed)
    if case .denied = authorise(.recordStart, client: adhoc, sameSigner: false, grants: g) {
    } else {
      Issue.record("a denied client was not denied")
    }
    if case .denied = authorise(.capture, client: nil, sameSigner: false, grants: g) {
    } else {
      Issue.record("an unsigned client was not denied")
    }
    // the bundled MCP server and command line act for agents and scripts: signed like the app, each still needs a
    // grant, kept against the certificate
    let certificate = String(repeating: "cd", count: 32)
    let mcp = ClientIdentity(signingID: mcpSigningID, certificate: certificate, cdhash: nil)
    let cli = ClientIdentity(signingID: cliSigningID, certificate: certificate, cdhash: nil)
    for helper in [mcp, cli] {
      #expect(authorise(.capture, client: helper, sameSigner: true, grants: [:]) == .ask, "\(helper.name)")
      #expect(authorise(.recordStart, client: helper, sameSigner: true, grants: [:]) == .ask, "\(helper.name)")
      #expect(authorise(.configSet, client: helper, sameSigner: true, grants: [:]) == .ask, "\(helper.name)")
      #expect(authorise(.capture, client: helper, sameSigner: true, grants: [helper.key: .allow]) == .allowed)
      #expect(authorise(.status, client: helper, sameSigner: true, grants: [:]) == .allowed)
      if case .denied = authorise(.capture, client: helper, sameSigner: true, grants: [helper.key: .deny]) {
      } else {
        Issue.record("a denied \(helper.name) was not denied")
      }
    }
    #expect(cli.key == "com.iamramtin.notched.cli@cert:cdcdcdcdcdcdcdcd", "keyed to the certificate, not the build")
    // a grant for one helper doesn't cover the other
    #expect(authorise(.capture, client: cli, sameSigner: true, grants: [mcp.key: .allow]) == .ask)
    #expect(grantPrompt(cli, for: .capture).hasPrefix("The notched command line in Notched.app asks to capture"))
    #expect(
      grantPrompt(mcp, for: .configSet).hasPrefix("The notched-mcp server in Notched.app asks to change a setting"))
    #expect(grantPrompt(cli, for: .capture).contains("outlasts rebuilds"))
    let adhocTool = ClientIdentity(signingID: "my-tool", certificate: nil, cdhash: "0b1c2d3e4f5a6b7c99")
    #expect(
      grantPrompt(adhocTool, for: .recordStart).hasPrefix("my-tool asks to capture the screen. It has no signing"))
    #expect(grantPrompt(adhocTool, for: .recordStart).hasSuffix("my-tool@cdhash:0b1c2d3e4f5a6b7c."))
    // any other client signed like the app needs no grant
    let tool = ClientIdentity(signingID: "com.iamramtin.notched.tool", certificate: certificate, cdhash: nil)
    #expect(authorise(.capture, client: tool, sameSigner: true, grants: [:]) == .allowed)
    #expect(mcp.name == "notched-mcp" && cli.name == "notched")
    let other = ClientIdentity(signingID: "x", certificate: nil, cdhash: "1234")
    #expect(authorise(.configSet, client: other, sameSigner: false, grants: g) == .ask)
  }
}

@Suite struct RespondTests {
  func respond(_ text: String) async throws -> JSONValue? {
    let out = await RPC.respond(to: Array(text.utf8)) { command in
      switch command {
      case .status: return .success(.object(["ok": .bool(true)]))
      case .last: return .failure(AtlasError(.capture, "nothing yet"))
      default: return .success(.null)
      }
    }
    guard !out.isEmpty else { return nil }
    #expect(out.last == 0x0a)
    return try JSONValue.parse(Array(out.dropLast()))
  }

  @Test func repliesFollowJSONRPC() async throws {
    let ok = try #require(try await respond(#"{"jsonrpc":"2.0","id":7,"method":"status"}"#))
    #expect(ok["id"] == .integer(7) && ok["result"]?["ok"] == .bool(true))
    let failed = try #require(try await respond(#"{"jsonrpc":"2.0","id":"a","method":"last"}"#))
    #expect(failed["error"]?["code"] == .integer(-32000) && failed["error"]?["data"]?["error"] == .string("capture"))
    let parse = try #require(try await respond("{not json"))
    #expect(parse["error"]?["code"] == .integer(-32700) && parse["id"] == .null)
    let version = try #require(try await respond(#"{"jsonrpc":"1.0","id":1,"method":"status"}"#))
    #expect(version["error"]?["code"] == .integer(-32600))
    let unknown = try #require(try await respond(#"{"jsonrpc":"2.0","id":1,"method":"reboot"}"#))
    #expect(unknown["error"]?["code"] == .integer(-32601))
    let params = try #require(
      try await respond(#"{"jsonrpc":"2.0","id":1,"method":"capture","params":{"target":"x"}}"#))
    #expect(params["error"]?["code"] == .integer(-32602))
    #expect(try await respond(#"{"jsonrpc":"2.0","method":"status"}"#) == nil, "a notification gets no reply")
  }
}

@Suite(.serialized) struct SocketTests {
  func tempSocket() throws -> URL {
    // short, as socket paths are limited to about 100 bytes
    let dir = URL(fileURLWithPath: "/tmp").appendingPathComponent("nt-\(UUID().uuidString.prefix(8))")
    return dir.appendingPathComponent("s.sock")
  }

  /// A folder that already exists and isn't the app's own keeps its mode; the socket is still 0600.
  @Test func anExistingFolderIsLeftAlone() throws {
    let dir = URL(fileURLWithPath: "/tmp").appendingPathComponent("nt-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    chmod(dir.path, 0o755)
    let server = LineServer(url: dir.appendingPathComponent("s.sock")) { _, _ in [] }
    try server.start()
    defer { server.stop() }
    var st = stat()
    #expect(stat(dir.path, &st) == 0 && st.st_mode & 0o777 == 0o755)
    #expect(stat(dir.appendingPathComponent("s.sock").path, &st) == 0 && st.st_mode & 0o777 == 0o600)
  }

  @Test func aRoundTripOverTheSocket() async throws {
    let url = try tempSocket()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let server = LineServer(url: url) { peer, line in
      #expect(peer.uid == getuid())
      return await RPC.respond(to: line) { command in
        if case .configGet(let key) = command { return .success(.string(key ?? "all")) }
        return .failure(AtlasError(.capture, "unexpected"))
      }
    }
    try server.start()
    defer { server.stop() }
    var st = stat()
    #expect(stat(url.path, &st) == 0 && st.st_mode & 0o777 == 0o600)
    #expect(stat(url.deletingLastPathComponent().path, &st) == 0 && st.st_mode & 0o777 == 0o700)
    let r = await offPool { callApp(.configGet, params: j(#"{"key": "recording.fps"}"#), socket: url, timeout: 5) }
    #expect(try r.get() == .string("recording.fps"))
    let last = await offPool { callApp(.last, socket: url, timeout: 5) }
    guard case .failure(let f) = last else {
      Issue.record("no failure")
      return
    }
    #expect(f.exitStatus == .failed && f.code == "capture")
  }

  @Test func aSecondServerIsRefusedAndAStaleSocketTakenOver() async throws {
    let url = try tempSocket()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let first = LineServer(url: url) { _, _ in [] }
    try first.start()
    #expect(throws: AtlasError.self) { try LineServer(url: url) { _, _ in [] }.start() }
    first.stop()
    #expect(!FileManager.default.fileExists(atPath: url.path))
    // a socket file left behind by a process that ended without removing it
    abandonSocket(at: url.path)
    #expect(FileManager.default.fileExists(atPath: url.path))
    let next = LineServer(url: url) { _, line in await RPC.respond(to: line) { _ in .success(.bool(true)) } }
    try next.start()
    defer { next.stop() }
    #expect(try await offPool { callApp(.status, socket: url, timeout: 5) }.get() == .bool(true))
  }

  /// Binds a socket at `path` and closes it without removing the file.
  func abandonSocket(at path: String) {
    #if canImport(Darwin)
      let s = socket(AF_UNIX, SOCK_STREAM, 0)
    #else
      let s = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
    #endif
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
      let b = Array(path.utf8)
      raw.copyBytes(from: b)
      raw[b.count] = 0
    }
    _ = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    close(s)
  }

  @Test func noAppIsUnreachable() async {
    let url = URL(fileURLWithPath: "/tmp/nt-none-\(UUID().uuidString.prefix(8)).sock")
    let reply = await offPool { callApp(.status, socket: url, timeout: 1) }
    guard case .failure(let f) = reply else {
      Issue.record("reached")
      return
    }
    #expect(f.exitStatus == .unreachable)
  }
}

/// A JSON value from its text.
func j(_ text: String) -> JSONValue {
  guard let v = try? JSONValue.parse(Array(text.utf8)) else { preconditionFailure("not JSON: \(text)") }
  return v
}

/// Runs blocking work, such as a socket call or a child process, on a thread of its own: blocking a shared
/// concurrency thread could starve the in-process test server, whose handler needs one to reply.
func offPool<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
  await withCheckedContinuation { c in Thread { c.resume(returning: body()) }.start() }
}
