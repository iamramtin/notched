import Foundation
import MimeoCore
import NotchedCore
import Testing

/// The built `mimeo` binary, beside the test bundle (macOS) or test executable (Linux).
private func binary() throws -> URL {
  #if os(macOS)
    let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    let products = Bundle.main.bundleURL
  #endif
  let url = products.appendingPathComponent("mimeo")
  try #require(FileManager.default.isExecutableFile(atPath: url.path), "no mimeo at \(url.path)")
  return url
}

private final class Marker {}

/// Runs `mimeo` with `args`, talking to the socket at `socket`.
private func runBlocking(_ args: [String], socket: URL?) throws -> (status: Int32, out: String, err: String) {
  let process = Process()
  process.executableURL = try binary()
  process.arguments = args
  var env = ProcessInfo.processInfo.environment
  env["MIMEO_SOCKET"] =
    socket?.path ?? "/tmp/nt-none-\(UUID().uuidString.prefix(8)).sock"
  process.environment = env
  let out = Pipe()
  let err = Pipe()
  process.standardOutput = out
  process.standardError = err
  try process.run()
  let o = out.fileHandleForReading.readDataToEndOfFile()
  let e = err.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
}

/// Records what a fake app was asked, and answers.
/// Runs `mimeo` off the shared concurrency threads, which the in-process fake app needs to reply.
private func run(_ args: [String], socket: URL? = nil) async throws -> (status: Int32, out: String, err: String) {
  try await withCheckedThrowingContinuation { c in
    Thread { c.resume(with: Result { try runBlocking(args, socket: socket) }) }.start()
  }
}

private final class Requests: @unchecked Sendable {
  private let lock = NSLock()
  private var commands: [Command] = []
  func add(_ c: Command) { lock.withLock { commands.append(c) } }
  var all: [Command] { lock.withLock { commands } }
}

/// A fake app on a temporary socket.
private func fakeApp(_ answer: @escaping @Sendable (Command) -> Result<JSONValue, NotchedError>) throws -> (
  LineServer, URL, Requests
) {
  let url = URL(fileURLWithPath: "/tmp/nt-\(UUID().uuidString.prefix(8))/s.sock")
  let requests = Requests()
  let server = LineServer(url: url) { _, line in
    await RPC.respond(to: line) { c in
      requests.add(c)
      return answer(c)
    }
  }
  try server.start()
  return (server, url, requests)
}

@Suite(.serialized) struct CLITests {
  @Test func versionPrintsTheVersion() async throws {
    let r = try await run(["--version"])
    #expect(r.status == 0)
    #expect(r.out == Mimeo.version + "\n")
  }

  @Test func usageErrorsExitTwo() async throws {
    for args in [
      ["capture", "region", "--rect", "1,2,3"], ["record", "start", "--fps", "500"],
      ["capture", "full", "--set", "nope=1"], ["config", "get", "capture.colour"], ["frobnicate"],
      ["capture", "region", "--rect", "0,0,10,10", "--preset", "full"],
    ] {
      let r = try await run(args)
      #expect(r.status == 2, "\(args)")
      #expect(r.out.isEmpty)
    }
    let j = try await run(["capture", "region", "--rect", "1,2,3", "--json"])
    #expect(j.status == 2)
    let reply = try JSONValue.parse(Array(j.out.utf8.dropLast()))
    #expect(reply["ok"] == .bool(false) && reply["error"] == .string("usage"))
    #expect(reply["message"]?.stringValue?.contains("--rect") == true)
  }

  @Test func noAppExitsThree() async throws {
    let r = try await run(["status"])
    #expect(r.status == 3)
    #expect(r.err.contains("not running"))
    let j = try await run(["status", "--json"])
    #expect(j.status == 3)
    let reply = try JSONValue.parse(Array(j.out.utf8.dropLast()))
    #expect(reply["ok"] == .bool(false) && reply["error"] == .string("unreachable"))
  }

  @Test func aCaptureSendsItsSettingsAndPrintsItsFiles() async throws {
    let (server, url, requests) = try fakeApp { _ in
      .success(
        .object([
          "path": .string("/tmp/a.png"), "notchPath": .null, "clipboard": .bool(true),
          "notch": .object([
            "applied": .bool(false), "refusal": .string("not-authoritative"), "reason": .string("seed"),
          ]),
        ]))
    }
    defer { server.stop() }
    let r = try await run(
      [
        "capture", "region", "--rect", "10,20,300,200", "--folder", "shots", "--no-clipboard", "--delay", "2",
        "--template", "Shot {time}",
      ],
      socket: url)
    #expect(r.status == 0)
    #expect(r.out == "/tmp/a.png\n")
    #expect(r.err.contains("no notch copy: seed"))
    let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("shots")
      .standardized.path
    #expect(
      requests.all == [
        .capture(
          .rect(Rect(x: 10, y: 20, width: 300, height: 200)),
          settings: [
            "output.folder": folder, "output.clipboard": "false", "capture.delay": "2.0",
            "output.template": "Shot {time}",
          ])
      ])
  }

  @Test func recordingsAndFailures() async throws {
    let (server, url, requests) = try fakeApp { c in
      switch c {
      case .recordStart: return .success(.object(["path": .string("/tmp/r.mp4")]))
      case .recordStop: return .failure(NotchedError(.capture, "no recording is running"))
      default: return .failure(NotchedError(.permission, "Screen Recording is not allowed for Mimeo"))
      }
    }
    defer { server.stop() }
    let start = try await run(
      [
        "record", "start", "region", "--preset", "top-half", "--fps", "30", "--limit", "5", "--template", "Clip {time}",
      ],
      socket: url)
    #expect(start.status == 0 && start.out == "recording to /tmp/r.mp4\n")
    #expect(
      requests.all.first
        == .recordStart(
          .preset(.topHalf),
          settings: ["recording.fps": "30", "recording.limit": "5.0", "recording.template": "Clip {time}"]))
    let stop = try await run(["record", "stop", "--json"], socket: url)
    #expect(stop.status == 1)
    let reply = try JSONValue.parse(Array(stop.out.utf8.dropLast()))
    #expect(reply["error"] == .string("capture") && reply["ok"] == .bool(false))
    let window = try await run(["capture", "window"], socket: url)
    #expect(window.status == 1 && window.err.contains("Screen Recording"))
  }

  @Test func aRecordingSaysItsNotchCopyIsBeingWritten() async throws {
    let (server, url, _) = try fakeApp { _ in
      .success(
        .object([
          "kind": .string("recording"), "path": .string("/tmp/r.mp4"), "notchPath": .string("/tmp/r.notch.mp4"),
          "notch": .object(["applied": .bool(true), "written": .bool(false)]),
        ]))
    }
    defer { server.stop() }
    let stop = try await run(["record", "stop"], socket: url)
    #expect(stop.status == 0 && stop.out == "/tmp/r.mp4\n/tmp/r.notch.mp4\n")
    #expect(stop.err.contains("the notch copy is being written"))
  }

  @Test func configAndLast() async throws {
    let (server, url, _) = try fakeApp { c in
      switch c {
      case .configGet("recording.fps"): return .success(.integer(30))
      case .configGet(nil): return .success(resolveSettings(file: nil).settings.json)
      case .configSet(let k, let v): return .success(k == "output.folder" ? v.json : .integer(24))
      case .last: return .success(.null)
      default: return .failure(NotchedError(.usage, "unexpected"))
      }
    }
    defer { server.stop() }
    #expect(try await run(["config", "get", "recording.fps"], socket: url).out == "30\n")
    let all = try await run(["config", "get"], socket: url)
    #expect(all.out.contains("output.template = \"Screenshot {date} at {time}\"\n"))
    #expect(all.out.contains("recording.template = \"Screen Recording {date} at {time}\"\n"))
    #expect(all.out.split(separator: "\n").count == settingKeys.count)
    #expect(try await run(["config", "set", "recording.fps", "24"], socket: url).out == "recording.fps = 24\n")
    let folder = try await run(["config", "set", "output.folder", "~/Shots"], socket: url)
    #expect(folder.out == "output.folder = \"\(FileManager.default.homeDirectoryForCurrentUser.path)/Shots\"\n")
    #expect(try await run(["config", "set", "recording.fps", "0"], socket: url).status == 2)
    let last = try await run(["last"], socket: url)
    #expect(last.status == 1 && last.err.contains("no capture yet"))
    let lastJSON = try await run(["last", "--json"], socket: url)
    #expect(lastJSON.status == 1)
    #expect(lastJSON.out == #"{"error":"capture","message":"no capture yet","ok":false}"# + "\n")
  }
}
