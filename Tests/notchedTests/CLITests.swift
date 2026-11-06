import Foundation
import NotchedCore
import Testing

/// The built `notched` binary, beside the test bundle (macOS) or test executable (Linux) in the build products
/// directory.
private func binary() throws -> URL {
  #if os(macOS)
    let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    let products = Bundle.main.bundleURL
  #endif
  let url = products.appendingPathComponent("notched")
  try #require(FileManager.default.isExecutableFile(atPath: url.path), "no notched at \(url.path)")
  return url
}

private final class Marker {}

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
private let seedVector = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path

private func runCLI(_ arguments: [String], in directory: URL? = nil) throws -> (
  status: Int32, stdout: String, stderr: String
) {
  let process = Process()
  process.executableURL = try binary()
  process.arguments = arguments
  process.currentDirectoryURL = directory
  let out = Pipe()
  let err = Pipe()
  process.standardOutput = out
  process.standardError = err
  try process.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  let errData = err.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: data, as: UTF8.self), String(decoding: errData, as: UTF8.self))
}

private func scratch() throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-test-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  return dir
}

@Suite struct CLITests {
  @Test func versionPrintsLibraryVersion() throws {
    let result = try runCLI(["--version"])
    #expect(result.status == 0)
    #expect(result.stdout == Notched.version + "\n")
  }

  @Test(arguments: [["--nope"], ["show"], ["export", "x", "--format", "png"]])
  func usageErrorsExitTwo(_ args: [String]) throws {
    #expect(try runCLI(args).status == 2)
  }

  @Test func usageErrorAsJSON() throws {
    let r = try runCLI(["show", "--json"])
    #expect(r.status == 2)
    let v = try JSONValue.parse(r.stdout)
    #expect(v["ok"] == .bool(false) && v["error"] == .string("usage"))
  }

  @Test func validateAndShowTheSeedVector() throws {
    let v = try runCLI(["validate", seedVector, "--json"])
    #expect(v.status == 0, "\(v.stderr)")
    let doc = try JSONValue.parse(v.stdout)
    #expect(doc["ok"] == .bool(true))
    #expect(doc["files"]?.arrayValue?.first?["authoritative"] == .bool(false))
    let s = try JSONValue.parse(try runCLI(["show", seedVector, "--json"]).stdout)
    #expect(s["status"] == .string("seed") && s["authoritative"] == .bool(false))
    #expect(try runCLI(["show", seedVector]).stdout.contains("not authoritative"))
  }

  @Test func tamperedProfileFailsValidation() throws {
    let dir = try scratch()
    var text = try String(contentsOfFile: seedVector, encoding: .utf8)
    text = text.replacingOccurrences(of: "\"synthetic-seed\"", with: "\"renamed\"")
    let path = dir.appendingPathComponent("tampered.json").path
    try text.write(toFile: path, atomically: true, encoding: .utf8)
    let r = try runCLI(["validate", path, "--json"])
    #expect(r.status == 1)
    #expect(r.stdout.contains("digest"))
    let show = try runCLI(["show", path, "--json"])
    let showDoc = try JSONValue.parse(show.stdout)
    #expect(show.status == 1 && showDoc["error"] == .string("profile"))
  }

  @Test func exportsCarryTheirDerivation() throws {
    let profile = try Profile.decode(try JSONValue.parse(try String(contentsOfFile: seedVector, encoding: .utf8)))
    for (format, extra) in [("coverage", ["--mode", "1800x1169"]), ("rows", []), ("svg", [])] {
      let r = try runCLI(["export", seedVector, "--format", format] + extra)
      #expect(r.status == 0, "\(format): \(r.stderr)")
      #expect(r.stdout.contains(profile.digest), "\(format) names the profile digest")
      if format != "svg" {
        let doc = try JSONValue.parse(r.stdout)
        #expect(doc["derivation"]?["profileDigest"] == .string(profile.digest))
        #expect(doc["authoritative"] == .bool(false))
      } else {
        #expect(r.stdout.hasPrefix("<svg") && r.stdout.contains("<metadata>"))
      }
    }
  }

  /// A synthetic edge-integration session written as PFM files: reduce makes a valid measured profile, the same
  /// bytes every time, whatever the order photos are listed in.
  @Test func reduceIsDeterministicEndToEnd() throws {
    let dir = try scratch()
    let panelWidth = 300
    let panelHeight = 160
    let truth = notchOutline(x: 100, width: 100, height: 24, radius: 8, exponent: 2, rightRadius: 9, rightExponent: 4)
    let startContour = notchOutline(
      x: 101, width: 98, height: 23, radius: 7, exponent: 2, rightRadius: 8, rightExponent: 4)
    let key = ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: panelWidth, panelHeight: panelHeight, displayVendor: 0, displayProduct: 0)
    let start = try Profile(
      id: "start", key: key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      contour: startContour.map { ContourVertex(x: $0.x, y: $0.y, sigma: 1) }, status: .seed, scope: .device
    ).sealed()
    try Data(try start.fileBytes()).write(to: dir.appendingPathComponent("start.profile.json"))
    let layout = try targetLayout(
      region: PixelRect(x: 100, y: 0, width: 100, height: 24), panelWidth: panelWidth, panelHeight: panelHeight)
    var scene = SyntheticScene(emission: { x, y in layout.lit(x: x, y: y) ? 0.8 : 0 }, occluder: truth)
    scene.depth = 0
    var options = PhotoOptions()
    options.supersample = 2
    for (i, dx) in [-20.0, 20].enumerated() {
      let cam = SyntheticCamera(
        centre: CameraCentre(x: 150 + dx, y: 40, z: 4000), target: Point(x: 150, y: 40), focal: 3 * 4000,
        width: 260 * 3,
        height: 100 * 3)
      let photo = renderPhoto(scene, camera: cam, options: options, seed: UInt64(40 + i))
      try Data(writePFM(LinearImage(channels: [photo]))).write(to: dir.appendingPathComponent("edge-\(i).pfm"))
    }
    func session(_ photos: [String]) -> String {
      """
      {"method": "edge-integration", "id": null, "scope": "device", "contributor": "test", "date": "2026-11-03",
       "key": {"modelIdentifier": "Test1,1", "panelWidth": 300, "panelHeight": 160, "displayVendor": 0, "displayProduct": 0},
       "fingerprint": {"reportedNotch": null, "scale": 2.0}, "start": "start.profile.json",
       "target": {"margin": 24, "gap": 24, "perSide": 4, "fiducialSide": 8},
       "photos": [\(photos.map { "\"\($0)\"" }.joined(separator: ", "))]}
      """
    }
    try session(["edge-0.pfm", "edge-1.pfm"]).write(
      to: dir.appendingPathComponent("a.session.json"), atomically: true, encoding: .utf8)
    try session(["edge-1.pfm", "edge-0.pfm"]).write(
      to: dir.appendingPathComponent("b.session.json"), atomically: true, encoding: .utf8)
    var outputs: [Data] = []
    for (name, out) in [("a", "one.json"), ("a", "two.json"), ("b", "three.json")] {
      let r = try runCLI([
        "reduce", dir.appendingPathComponent("\(name).session.json").path, "--out",
        dir.appendingPathComponent(out).path, "--json",
      ])
      #expect(r.status == 0, "\(r.stdout) \(r.stderr)")
      let summary = try JSONValue.parse(r.stdout)
      #expect(summary["status"] == .string("measured") && summary["authoritative"] == .bool(true))
      outputs.append(try Data(contentsOf: dir.appendingPathComponent(out)))
    }
    #expect(outputs[0] == outputs[1], "same evidence, same bytes")
    #expect(outputs[0] == outputs[2], "photo order does not change the profile")
    let v = try runCLI(["validate", dir.appendingPathComponent("one.json").path])
    #expect(v.status == 0, "\(v.stdout)")
    let profile = try Profile.decode(try JSONValue.parse([UInt8](outputs[0])))
    #expect(!String(decoding: [UInt8](outputs[0]), as: UTF8.self).contains(dir.path), "no paths in the profile")
    #expect(profile.measurements.first?.method == .edgeIntegration)
  }

  /// A simulated observer session's trial log reduces through the command: a valid profile, never above seed.
  @Test func reduceAnObserverLog() throws {
    let dir = try scratch()
    let truth = notchOutline(x: 1328, width: 368, height: 64, radius: 20)
    let start = notchOutline(x: 1328.25, width: 367.5, height: 63.75, radius: 20.5)
    let key = ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 0, displayProduct: 0)
    let header = SessionHeader(
      date: "2026-11-03", observer: "sim", simulated: true, glass: .glossy, alignment: .reflection,
      colourProfile: "simulated", key: key,
      fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2),
      start: start, plan: try samplePlan(contour: start, panelWidth: 3024, panelHeight: 1964), seed: 3,
      trialsPerPoint: 20, calibrationTrials: 30)
    var observer = SimulatedObserver(truth: truth, eye: CameraCentre(x: 1512, y: 32, z: 5000), seed: 4)
    let run = try simulateSession(header: header, observer: &observer)
    let log = dir.appendingPathComponent("session.jsonl")
    try Data(try run.logBytes()).write(to: log)
    let out = dir.appendingPathComponent("observer.json").path
    let r = try runCLI(["reduce", log.path, "--out", out, "--json"])
    #expect(r.status == 0, "\(r.stdout) \(r.stderr)")
    let summary = try JSONValue.parse(r.stdout)
    #expect(summary["status"] == .string("seed") && summary["eligibleStatus"] == .string("measured"))
    #expect(try runCLI(["validate", out]).status == 0)
    #expect(try runCLI(["show", out]).stdout.contains("Instrument verification: none (observer method)"))
    // a second process, with its own hash seed, writes the same bytes
    let again = dir.appendingPathComponent("observer-again.json").path
    #expect(try runCLI(["reduce", log.path, "--out", again, "--json"]).status == 0)
    #expect(FileManager.default.contents(atPath: again) == FileManager.default.contents(atPath: out))
  }

  /// With --json, a log that fails a blocking check gives exactly one JSON object and exit status 1.
  @Test func blockedObserverLogIsOneJSONObject() throws {
    let dir = try scratch()
    let truth = notchOutline(x: 1328, width: 368, height: 64, radius: 20)
    let start = notchOutline(x: 1328.25, width: 367.5, height: 63.75, radius: 20.5)
    let key = ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 0, displayProduct: 0)
    let header = SessionHeader(
      date: "2026-11-03", observer: "sim", simulated: true, glass: .glossy, alignment: .reflection,
      colourProfile: "simulated", key: key,
      fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2),
      start: start, plan: try samplePlan(contour: start, panelWidth: 3024, panelHeight: 1964), seed: 5,
      trialsPerPoint: 20, calibrationTrials: 30)
    var observer = SimulatedObserver(truth: truth, eye: CameraCentre(x: 1512, y: 32, z: 5000), seed: 6)
    // a dimmed reference biases matching beyond the blocking limit
    observer.referenceGain = 1.3
    let run = try simulateSession(header: header, observer: &observer)
    let log = dir.appendingPathComponent("session.jsonl")
    try Data(try run.logBytes()).write(to: log)
    let r = try runCLI(["reduce", log.path, "--json"])
    #expect(r.status == 1, "\(r.stderr)")
    let doc = try JSONValue.parse(r.stdout)
    #expect(doc["ok"] == .bool(false))
    #expect(
      doc["checks"]?.arrayValue?.contains { $0["name"] == .string("matching-bias") && $0["passed"] == .bool(false) }
        == true)
  }

  @Test func transformRefusesAGeometryBeyondInt() throws {
    let r = try runCLI([
      "transform", "--from", "panel-px", "--to", "display-pt", "--geometry", "1e300x1,1x1,1x1", "1,1",
    ])
    #expect(r.status == 2, "\(r.stderr)")
  }

  @Test func transformRefusesAPointWithANonNumber() throws {
    let r = try runCLI([
      "transform", "--from", "panel-px", "--to", "display-pt", "--geometry", "3024x1964,3024x1964,1512x982", "1,x,2",
    ])
    #expect(r.status == 2, "\(r.stdout)")
  }

  #if !os(macOS)
    @Test func identifyNeedsMacOS() throws {
      let r = try runCLI(["identify", "--json"])
      let doc = try JSONValue.parse(r.stdout)
      #expect(r.status == 1 && doc["error"] == .string("display"))
    }
  #endif
}

/// The MCP server's tools and the command line's --json give the same documents, byte for byte.
@Suite struct AgentInterfaceTests {
  private func mcpBinary() throws -> URL {
    let url = try binary().deletingLastPathComponent().appendingPathComponent("notched-mcp")
    try #require(FileManager.default.isExecutableFile(atPath: url.path), "no notched-mcp at \(url.path)")
    return url
  }

  /// Runs the server on `lines`, returning its output lines.
  private func runServer(_ lines: [String]) throws -> [String] {
    let process = Process()
    process.executableURL = try mcpBinary()
    process.arguments = ["--profiles", packageRoot.appendingPathComponent("vectors").path]
    let input = Pipe()
    let out = Pipe()
    process.standardInput = input
    process.standardOutput = out
    try process.run()
    input.fileHandleForWriting.write(Data((lines.joined(separator: "\n") + "\n").utf8))
    try input.fileHandleForWriting.close()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
  }

  @Test func toolsMatchTheCommandLine() throws {
    let calls: [(tool: String, arguments: String, cli: [String])] = [
      ("get_profile", #"{"profile":"\#(seedVector)"}"#, ["show", seedVector, "--json"]),
      (
        "export_path", #"{"profile":"\#(seedVector)","format":"svg-path","offset":-2}"#,
        ["export", seedVector, "--format", "svg-path", "--offset=-2", "--json"]
      ),
      (
        "transform",
        #"{"points":[[1328,0]],"from":"panel-px","to":"display-pt","geometry":{"panelWidth":3024,"panelHeight":1964,"framebufferWidth":1512,"framebufferHeight":982,"pointWidth":1512,"pointHeight":982}}"#,
        [
          "transform", "--from", "panel-px", "--to", "display-pt", "--geometry", "3024x1964,1512x982,1512x982",
          "--json", "1328,0",
        ]
      ),
      (
        "validate_shape", #"{"profile":"\#(seedVector)","svg_or_path":"M1328 0 H1696 V64 H1328 Z","tolerance":10}"#,
        ["validate-shape", seedVector, "--path", "M1328 0 H1696 V64 H1328 Z", "--tolerance", "10", "--json"]
      ),
    ]
    var lines = [#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#]
    for (i, c) in calls.enumerated() {
      lines.append(
        #"{"jsonrpc":"2.0","id":\#(i + 1),"method":"tools/call","params":{"name":"\#(c.tool)","arguments":\#(c.arguments)}}"#
      )
    }
    let replies = try runServer(lines)
    #expect(replies.count == calls.count + 1)
    for (i, c) in calls.enumerated() {
      let reply = try JSONValue.parse(replies[i + 1])
      let text = try #require(reply["result"]?["content"]?[0]?["text"]?.stringValue, "\(c.tool): \(reply)")
      let cli = try runCLI(c.cli)
      #expect(cli.status == 0, "\(c.cli): \(cli.stderr)")
      #expect(text + "\n" == cli.stdout, "\(c.tool) differs from \(c.cli.first!)")
    }
  }

  @Test func validateShapeExitsOneOutsideTheTolerance() throws {
    let r = try runCLI(["validate-shape", seedVector, "--path", "M1328 0 H1696 V70 H1328 Z", "--tolerance", "0.5"])
    #expect(r.status == 1)
    #expect(r.stdout.hasPrefix("outside"))
  }

  @Test func serverReportsItsVersion() throws {
    let process = Process()
    process.executableURL = try mcpBinary()
    process.arguments = ["--version"]
    let out = Pipe()
    process.standardOutput = out
    try process.run()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    #expect(String(decoding: data, as: UTF8.self) == Notched.version + "\n")
  }
}

/// The commands in docs/recipes.md and the output shown under each: a fenced `sh` block of one `notched` command, then
/// a plain fenced block. Output ending in "…" is the start of a longer line.
private func recipes() throws -> [(command: String, output: String)] {
  let text = try String(contentsOf: packageRoot.appendingPathComponent("docs/recipes.md"), encoding: .utf8)
  let blocks = text.components(separatedBy: "```").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
  var out: [(String, String)] = []
  for (i, block) in blocks.enumerated() where block.hasPrefix("sh\n") && i + 1 < blocks.count {
    let command = block.dropFirst(3).trimmingCharacters(in: .whitespacesAndNewlines)
    out.append((command, String(blocks[i + 1].drop { $0 == "\n" })))
  }
  return out
}

@Suite struct RecipeTests {
  /// Every recipe's command, run from the repository's root, prints what the page shows. `identify` reads the Mac's
  /// own displays, so its output is an example and is not compared.
  @Test func everyRecipePrintsItsDocumentedOutput() throws {
    let all = try recipes()
    #expect(all.count >= 6, "\(all.map(\.command))")
    for (command, documented) in all where command != "notched identify" {
      let words = command.split(separator: " ").map(String.init)
      try #require(words.first == "notched", "\(command)")
      let run = try runCLI(Array(words.dropFirst()), in: packageRoot)
      #expect(run.status == 0, "\(command): \(run.stderr)")
      if documented.hasSuffix(" …\n") {
        #expect(run.stdout.hasPrefix(String(documented.dropLast(3))), "\(command)")
      } else {
        #expect(run.stdout == documented, "\(command)")
      }
    }
  }
}
