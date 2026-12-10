import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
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

/// The committed picture of the seed outline, for the recipes and the command line's own cases.
private let outlinePicture = packageRoot.appendingPathComponent("vectors/shape-outline-synthetic.png").path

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

/// What the binary writes to standard output, byte for byte, for a command that prints a file.
private func runCLIBytes(_ arguments: [String]) throws -> (status: Int32, data: [UInt8], stderr: String) {
  let process = Process()
  process.executableURL = try binary()
  process.arguments = arguments
  let out = Pipe()
  let err = Pipe()
  process.standardOutput = out
  process.standardError = err
  try process.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  let errData = err.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, [UInt8](data), String(decoding: errData, as: UTF8.self))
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

  @Test func validateReadsAVisualCheckRecordAndNamesItsProblems() throws {
    let crisp = packageRoot.appendingPathComponent("vectors/visual-check-1/record-synthetic-crisp.json").path
    let glow = packageRoot.appendingPathComponent("vectors/visual-check-1/record-synthetic-glow-marked.json").path
    let ok = try runCLI(["validate", crisp])
    #expect(ok.status == 0 && ok.stdout.contains("valid visual check, of synthetic-seed"), "\(ok.stdout) \(ok.stderr)")
    let refused = try runCLI(["validate", glow])
    #expect(refused.status == 1 && refused.stdout.contains("glow-not-for-judging"), "\(refused.stdout)")
    let json = try JSONValue.parse(try runCLI(["validate", crisp, glow, "--json"]).stdout)
    let files = try #require(json["files"]?.arrayValue)
    #expect(json["ok"] == .bool(false) && files.count == 2)
    #expect(files[0]["ok"] == .bool(true) && files[0]["schema"] == .string("visual-check-1"))
    #expect(files[1]["ok"] == .bool(false))
    // with a folder of profiles, the record is also held to the profile of its id
    let folder = try scratch()
    var other = try Profile.decode(try JSONValue.parse(try String(contentsOfFile: seedVector, encoding: .utf8)))
    other.key.displayProduct += 1
    try Data(try other.sealed().fileBytes()).write(to: folder.appendingPathComponent("synthetic-seed.json"))
    let mismatch = try runCLI(["validate", crisp, "--profiles", folder.path])
    #expect(mismatch.status == 1 && mismatch.stdout.contains("profile-mismatch"), "\(mismatch.stdout)")
    let same = try scratch()
    try FileManager.default.copyItem(atPath: seedVector, toPath: same.appendingPathComponent("s.json").path)
    #expect(try runCLI(["validate", crisp, "--profiles", same.path]).status == 0)
  }

  @Test func validateProfilesFindsTheProfileByIdAndDigestThenByIdAndNamesAMissingOne() throws {
    let crisp = packageRoot.appendingPathComponent("vectors/visual-check-1/record-synthetic-crisp.json").path
    var edited = try Profile.decode(try JSONValue.parse(try String(contentsOfFile: seedVector, encoding: .utf8)))
    edited.measurements[0].date = "2026-11-04"
    // a folder with an edited copy of the profile, sorted first, and the profile itself: the record's digest is found
    let both = try scratch()
    try Data(try edited.sealed().fileBytes()).write(to: both.appendingPathComponent("a.json"))
    try FileManager.default.copyItem(atPath: seedVector, toPath: both.appendingPathComponent("b.json").path)
    let found = try runCLI(["validate", crisp, "--profiles", both.path])
    #expect(found.status == 0, "\(found.stdout)")
    // only the edited one: the record is of an earlier digest
    let edit = try scratch()
    try Data(try edited.sealed().fileBytes()).write(to: edit.appendingPathComponent("a.json"))
    let earlier = try runCLI(["validate", crisp, "--profiles", edit.path])
    #expect(earlier.status == 1 && earlier.stdout.contains("profile-mismatch"), "\(earlier.stdout)")
    // no profile of its id
    let empty = try scratch()
    let missing = try runCLI(["validate", crisp, "--profiles", empty.path, "--json"])
    #expect(missing.status == 1 && missing.stdout.contains("profile-not-found"), "\(missing.stdout)")
    // without --profiles nothing is looked for
    #expect(try runCLI(["validate", crisp]).status == 0)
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

  @Test func validateRefusesAFabricatedValidatedProfile() throws {
    var p = try Profile.decode(try JSONValue.parse(try String(contentsOfFile: seedVector, encoding: .utf8)))
    p.status = .validated
    p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
    p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
    p.measurements = [
      Measurement(method: .edgeIntegration, version: "0.0.0", date: "2026-11-03", contributor: "test"),
      Measurement(method: .edgeIntegration, version: "0.0.0", date: "2026-11-03", contributor: "test"),
    ]
    let path = try scratch().appendingPathComponent("validated.json").path
    try Data(try p.sealed().fileBytes()).write(to: URL(fileURLWithPath: path))
    let r = try runCLI(["validate", path])
    #expect(r.status == 1, "\(r.stdout) \(r.stderr)")
    let text = r.stdout + r.stderr
    #expect(text.contains("validated-needs-artefact") && text.contains("corroborated-camera-independence"), "\(text)")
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

  /// A simulated observer session's trial log, written into `dir`.
  private func writeObserverLog(in dir: URL) throws -> URL {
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
    return log
  }

  /// A write that fails names the path as given and nothing the system adds, such as the name of the folder.
  @Test func aFailedWriteNamesOnlyThePathGiven() throws {
    let dir = try scratch()
    let log = try writeObserverLog(in: dir)
    let out = dir.appendingPathComponent("missing-folder-x/profile.json").path
    let r = try runCLI(["reduce", log.path, "--out", out])
    #expect(r.status == 1, "\(r.stderr)")
    #expect(r.stderr == "notched: cannot write \(out)\n", "\(r.stderr)")
  }

  /// A simulated observer session's trial log reduces through the command: a valid profile, never above seed.
  @Test func reduceAnObserverLog() throws {
    let dir = try scratch()
    let log = try writeObserverLog(in: dir)
    let out = dir.appendingPathComponent("observer.json").path
    let r = try runCLI(["reduce", log.path, "--out", out, "--json"])
    #expect(r.status == 0, "\(r.stdout) \(r.stderr)")
    let summary = try JSONValue.parse(r.stdout)
    #expect(summary["status"] == .string("seed") && summary["eligibleStatus"] == .string("measured"))
    let reasons = summary["statusCaps"]?.arrayValue?.compactMap { $0["reason"]?.stringValue }
    #expect(reasons == ["simulated-observer", "subpixel-layout-unverified"])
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

  /// A session that is not simulated reduces to seed with a named reason, and to measured with a panel description
  /// whose layout a photo verified. The command refuses the panel option for a camera session, and `export` refuses a
  /// measured observer profile that lacks the verification.
  @Test func reduceWithAVerifiedPanel() throws {
    let dir = try scratch()
    let truth = notchOutline(x: 1328, width: 368, height: 64, radius: 20)
    let start = notchOutline(x: 1328.25, width: 367.5, height: 63.75, radius: 20.5)
    let key = ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 0, displayProduct: 0)
    let header = SessionHeader(
      date: "2026-11-03", observer: "test", simulated: false, glass: .glossy, alignment: .reflection,
      colourProfile: "synthetic", key: key,
      fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2),
      start: start, plan: try samplePlan(contour: start, panelWidth: 3024, panelHeight: 1964), seed: 3,
      trialsPerPoint: 20, calibrationTrials: 30)
    var observer = SimulatedObserver(truth: truth, eye: CameraCentre(x: 1512, y: 32, z: 5000), seed: 4)
    let run = try simulateSession(header: header, observer: &observer)
    let log = dir.appendingPathComponent("session.jsonl")
    try Data(try run.logBytes()).write(to: log)
    let digest = SHA256.hash(Array("synthetic photo".utf8)).prefixed
    let panel = dir.appendingPathComponent("panel.json")
    try Data(
      #"{"technology":"lcd","subpixelLayout":{"name":"rgb-stripe","verification":"photo","photoDigest":"\#(digest)"}}"#
        .utf8
    ).write(to: panel)

    let plain = dir.appendingPathComponent("plain.json").path
    let capped = try runCLI(["reduce", log.path, "--out", plain, "--json"])
    #expect(capped.status == 0, "\(capped.stderr)")
    let cappedSummary = try JSONValue.parse(capped.stdout)
    #expect(cappedSummary["status"] == .string("seed"))
    #expect(cappedSummary["statusCaps"]?[0]?["reason"] == .string("subpixel-layout-unverified"))
    let text = try runCLI(["reduce", log.path, "--out", dir.appendingPathComponent("text.json").path])
    #expect(text.stderr.contains("status capped at seed: subpixel-layout-unverified"), "\(text.stderr)")

    let out = dir.appendingPathComponent("verified.json").path
    let r = try runCLI(["reduce", log.path, "--panel", panel.path, "--out", out, "--json"])
    #expect(r.status == 0, "\(r.stderr)")
    let summary = try JSONValue.parse(r.stdout)
    #expect(summary["status"] == .string("measured") && summary["statusCaps"] == .array([]))
    #expect(try runCLI(["validate", out]).status == 0)
    #expect(try runCLI(["export", out, "--format", "rows"]).status == 0)

    // the same profile claiming measured without a verified layout is invalid and cannot be exported
    var overclaimed = try #require(
      try validateProfile(bytes: [UInt8](try Data(contentsOf: URL(fileURLWithPath: plain)))).profile)
    overclaimed.status = .measured
    overclaimed.error = try #require(
      try validateProfile(bytes: [UInt8](try Data(contentsOf: URL(fileURLWithPath: out)))).profile
    ).error
    let forged = dir.appendingPathComponent("forged.json")
    try Data(try overclaimed.sealed().fileBytes()).write(to: forged)
    let refused = try runCLI(["export", forged.path, "--format", "rows"])
    #expect(refused.status != 0 && (refused.stderr + refused.stdout).contains("observer-layout-unverified"))

    let camera = try runCLI(["reduce", "session.json", "--panel", panel.path], in: dir)
    #expect(camera.status == 2, "\(camera.stderr)")
    let broken = dir.appendingPathComponent("broken.json")
    try Data(#"{"technology":"lcd","extra":1}"#.utf8).write(to: broken)
    #expect(try runCLI(["reduce", log.path, "--panel", broken.path]).status == 1)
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
@Suite struct ProgramInterfaceTests {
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
    let geometry =
      #"{"panelWidth":3024,"panelHeight":1964,"framebufferWidth":1512,"framebufferHeight":982,"pointWidth":1512,"pointHeight":982}"#
    var calls: [(tool: String, arguments: String, cli: [String])] = [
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
      (
        "validate_shape",
        #"{"profile":"\#(seedVector)","svg_or_path":"M664 0 H848 V32 H664 Z","tolerance":10,"space":"framebuffer-px","geometry":\#(geometry)}"#,
        [
          "validate-shape", seedVector, "--path", "M664 0 H848 V32 H664 Z", "--tolerance", "10", "--space",
          "framebuffer-px", "--geometry", "3024x1964,1512x982,1512x982", "--json",
        ]
      ),
    ]
    // the live record: the same document from both sides, when a built-in display is active to report
    if hasActiveBuiltInDisplay { calls.append(("get_reported_geometry", "{}", ["report", "--json"])) }
    #if canImport(ImageIO)
      calls.append(
        (
          "validate_shape",
          #"{"profile":"\#(seedVector)","image":"\#(outlinePicture)","ink":"000000","region":[1200,0,600,80]}"#,
          [
            "validate-shape", seedVector, "--image", outlinePicture, "--ink", "000000", "--region", "1200,0,600,80",
            "--json",
          ]
        ))
      // the tolerance is echoed in the document, so a server that drops it differs from the command line
      calls.append(
        (
          "validate_shape",
          #"{"profile":"\#(seedVector)","image":"\#(outlinePicture)","ink":"000000","ink_tolerance":8,"region":[1200,0,600,80]}"#,
          [
            "validate-shape", seedVector, "--image", outlinePicture, "--ink", "000000", "--ink-tolerance", "8",
            "--region", "1200,0,600,80", "--json",
          ]
        ))
    #endif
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

  /// Without a built-in display the tool and the command give the same display failure document.
  @Test(.enabled(if: !hasActiveBuiltInDisplay, "without a built-in display the record is a display failure"))
  func theLiveRecordIsTheSameDisplayFailureFromBothSides() throws {
    let lines = [
      #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#,
      #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_reported_geometry","arguments":{}}}"#,
    ]
    let replies = try runServer(lines)
    #expect(replies.count == 2)
    let reply = try JSONValue.parse(replies[1])
    let result = try #require(reply["result"])
    let text = try #require(result["content"]?[0]?["text"]?.stringValue)
    let cli = try runCLI(["report", "--json"])
    #expect(result["isError"] == .bool(true) && cli.status == 1)
    let document = try JSONValue.parse(text)
    #expect(document["error"] == .string("display"))
    #expect(text + "\n" == cli.stdout, "the tool and the command differ: \(text) / \(cli.stdout)")
  }

  /// The tools on the hole vector read the same on both sides: coverage, rows, the outline, a transform, and a shape.
  @Test func holeToolsMatchTheCommandLine() throws {
    let geometry =
      #"{"panelWidth":3024,"panelHeight":1964,"framebufferWidth":1512,"framebufferHeight":982,"pointWidth":1512,"pointHeight":982}"#
    let bytes = [UInt8](try #require(FileManager.default.contents(atPath: holeVector)))
    let hole = try #require(try validateProfile(bytes: bytes).profile)
    let outline = pathData([hole.polygon])
    let shifted = pathData([hole.polygon.map { Point(x: $0.x + 0.5, y: $0.y) }])
    let calls: [(tool: String, arguments: String, cli: [String])] = [
      ("get_profile", #"{"profile":"\#(holeVector)"}"#, ["show", holeVector, "--json"]),
      (
        "get_coverage", #"{"profile":"\#(holeVector)"}"#, ["export", holeVector, "--format", "coverage", "--json"]
      ),
      (
        "get_coverage", #"{"profile":"\#(holeVector)","display_mode":"1512x982"}"#,
        ["export", holeVector, "--format", "coverage", "--mode", "1512x982", "--json"]
      ),
      (
        "export_path", #"{"profile":"\#(holeVector)","format":"svg-path","offset":4}"#,
        ["export", holeVector, "--format", "svg-path", "--offset=4", "--json"]
      ),
      (
        "transform",
        #"{"points":[[1512,40]],"from":"panel-px","to":"display-pt","geometry":\#(geometry)}"#,
        [
          "transform", "--from", "panel-px", "--to", "display-pt", "--geometry", "3024x1964,1512x982,1512x982",
          "--json", "1512,40",
        ]
      ),
      (
        "validate_shape", #"{"profile":"\#(holeVector)","svg_or_path":"\#(outline)","tolerance":0.05}"#,
        ["validate-shape", holeVector, "--path", outline, "--tolerance", "0.05", "--json"]
      ),
      (
        "validate_shape", #"{"profile":"\#(holeVector)","svg_or_path":"\#(shifted)","tolerance":0.05}"#,
        ["validate-shape", holeVector, "--path", shifted, "--tolerance", "0.05", "--json"]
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
      // an outline outside the tolerance exits 1 with the same document
      #expect(cli.status == 0 || (c.tool == "validate_shape" && cli.status == 1), "\(c.cli.first!): \(cli.stderr)")
      if c.tool == "get_coverage" {
        // the command prints a coverage raster's values on one line each: the same document, laid out differently
        #expect(
          try JSONValue.parse(text).canonicalCompact() == JSONValue.parse(cli.stdout).canonicalCompact(),
          "\(c.tool) differs from \(c.cli.first!)")
      } else {
        #expect(text + "\n" == cli.stdout, "\(c.tool) differs from \(c.cli.first!)")
      }
    }
    let shiftedReply = try JSONValue.parse(replies[calls.count])
    let doc = try JSONValue.parse(try #require(shiftedReply["result"]?["content"]?[0]?["text"]?.stringValue))
    #expect(doc["within"] == .bool(false) && doc["profile"] == .string("synthetic-hole"))
  }

  /// The same refusal reads the same on both sides: the document's `error` and `message` match, whatever else is wrong.
  @Test func validateShapeRefusesTheSameInputsWithTheSameMessage() throws {
    let path = "M1328 0 H1696 V64 H1328 Z"
    let cases: [(mcp: String, cli: [String])] = [
      // a picture in a space that needs a geometry, with none given
      (
        #""image":"x.png","ink":"000000","space":"framebuffer-px""#,
        ["--image", "x.png", "--ink", "000000", "--space", "framebuffer-px"]
      ),
      (
        #""image":"x.png","ink":"000000","space":"display-pt""#,
        ["--image", "x.png", "--ink", "000000", "--space", "display-pt"]
      ),
      (
        #""image":"x.png","ink":"000000","space":"global-pt""#,
        ["--image", "x.png", "--ink", "000000", "--space", "global-pt"]
      ),
      // a path in a space that needs a geometry, with none given
      (#""svg_or_path":"\#(path)","space":"display-pt""#, ["--path", path, "--space", "display-pt"]),
      // a display or geometry with panel-px, given or by default, is refused rather than ignored
      (#""svg_or_path":"\#(path)","display":1"#, ["--path", path, "--display", "1"]),
      (
        #""svg_or_path":"\#(path)","space":"panel-px","display":1"#,
        ["--path", path, "--space", "panel-px", "--display", "1"]
      ),
      (
        #""svg_or_path":"\#(path)","geometry":{"panelWidth":3024,"panelHeight":1964,"framebufferWidth":3024,"framebufferHeight":1964,"pointWidth":1512,"pointHeight":982}"#,
        ["--path", path, "--geometry", "3024x1964,3024x1964,1512x982"]
      ),
      (
        #""svg_or_path":"\#(path)","space":"panel-px","geometry":{"panelWidth":3024,"panelHeight":1964,"framebufferWidth":3024,"framebufferHeight":1964,"pointWidth":1512,"pointHeight":982}"#,
        ["--path", path, "--space", "panel-px", "--geometry", "3024x1964,3024x1964,1512x982"]
      ),
      (
        #""image":"x.png","ink":"000000","display":1"#, ["--image", "x.png", "--ink", "000000", "--display", "1"]
      ),
      // a bad ink on a picture that does not exist is a usage error, not a file error
      (#""image":"missing.png","ink":"zz""#, ["--image", "missing.png", "--ink", "zz"]),
    ]
    var lines = [#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#]
    for (i, c) in cases.enumerated() {
      lines.append(
        #"{"jsonrpc":"2.0","id":\#(i + 1),"method":"tools/call","params":{"name":"validate_shape","arguments":{"profile":"\#(seedVector)",\#(c.mcp)}}}"#
      )
    }
    let replies = try runServer(lines)
    #expect(replies.count == cases.count + 1)
    for (i, c) in cases.enumerated() {
      let reply = try JSONValue.parse(replies[i + 1])
      let structured = try #require(reply["result"]?["structuredContent"], "\(c.mcp): \(reply)")
      #expect(reply["result"]?["isError"] == .bool(true), "\(c.mcp)")
      let cli = try runCLI(["validate-shape", seedVector] + c.cli + ["--json"])
      #expect(cli.status == 2, "\(c.cli): \(cli.stdout)")
      let doc = try JSONValue.parse(cli.stdout)
      #expect(structured["error"] == .string("usage") && doc["error"] == .string("usage"), "\(c.cli)")
      #expect(
        structured["message"]?.stringValue != nil && structured["message"] == doc["message"],
        "\(c.cli): \(structured) \(doc)")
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

private let holeVector = packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-hole.json").path

@Suite struct HoleDesignCLITests {
  @Test func designRingsAHoleWithFourFreeRectangles() throws {
    let r = try runCLI(["design", holeVector, "--json", "--clearance", "4"])
    #expect(r.status == 0, "\(r.stderr)")
    let doc = try JSONValue.parse(r.stdout)
    let rects = try #require(doc["freeRectangles"]?.arrayValue)
    #expect(rects.compactMap { $0["side"]?.stringValue } == ["left", "right", "below", "above"])
    // the vector's circle: centre (1512, 40), radius 12
    func box(_ side: String) throws -> [Double] {
      let v = try #require(rects.first { $0["side"]?.stringValue == side }?["rect"])
      return ["x", "y", "width", "height"].map { v[$0]?.doubleValue ?? .nan }
    }
    let above = try box("above")
    #expect(above == [0, 0, 3024, 24])
    let left = try box("left")
    #expect(left == [0, 24, 1496, 32])
    #expect(try box("right") == [1528, 24, 1496, 32])
    #expect(try box("below") == [0, 56, 3024, 1908])
  }

  @Test func designFitsACircleAndAStadiumToAHole() throws {
    let r = try runCLI(["design", holeVector, "--json", "--fit"])
    #expect(r.status == 0, "\(r.stderr)")
    let fits = try #require(try JSONValue.parse(r.stdout)["fits"]?.arrayValue)
    #expect(fits.compactMap { $0["kind"]?.stringValue } == ["circle", "stadium", "bezier"])
    let circle = try #require(fits.first?["model"])
    let centre = try #require(circle["centre"]?.arrayValue)
    #expect(centre.count == 2 && circle["centreX"] == nil, "the centre is one array, as a disc's is")
    #expect(abs((centre[0].doubleValue ?? 0) - 1512) < 0.01)
    #expect(abs((centre[1].doubleValue ?? 0) - 40) < 0.01)
    #expect(abs((circle["radius"]?.doubleValue ?? 0) - 12) < 0.01)
    #expect((fits[0]["maxDeviation"]?.doubleValue ?? 1) < 0.01)
    // a circle has no straight part: the stadium fit says so with the circle's keys
    #expect(fits[1]["model"]?["halfLength"] == nil && fits[1]["model"]?["radius"] != nil)
    #expect(fits[1]["model"]?["centre"]?.arrayValue?.count == 2 && fits[1]["model"]?["centreX"] == nil)
    #expect((fits[2]["curves"]?.doubleValue ?? 0) >= 1)
    let text = try runCLI(["design", holeVector, "--fit"]).stdout
    #expect(text.contains("fit circle: centre 1512.000, 40.000, radius 12.000; max deviation 0.0"))
    #expect(text.contains("fit stadium: no straight part, centre 1512.000, 40.000, radius 12.000; max deviation"))
    #expect(!text.contains("fit superellipse") && text.contains("fit bezier:"))
  }

  @Test func designTextAndPreviewOnAHole() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let svg = dir.appendingPathComponent("hole.svg").path
    let r = try runCLI(["design", holeVector, "--svg", svg])
    #expect(r.status == 0, "\(r.stderr)")
    #expect(r.stdout.contains("free above at 4.00 px clearance: x 0.000, y 0.000, 3024.000 × 24.000 px"))
    let picture = try String(contentsOfFile: svg, encoding: .utf8)
    #expect(picture.contains("free-above") && picture.contains("free-left") && !picture.contains("free-below"))
    let top = try runCLI(["design", seedVector, "--svg", svg])
    let topPicture = try String(contentsOfFile: svg, encoding: .utf8)
    #expect(top.status == 0 && !topPicture.contains("free-above"))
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
    try check(all.filter { $0.command != "notched identify" && !$0.command.contains(" --image ") })
  }

  /// The recipes that read a picture need ImageIO, so they run on macOS only.
  @Test(.enabled(if: imageIO, "recipes that read a picture need macOS (ImageIO)"))
  func everyPictureRecipePrintsItsDocumentedOutput() throws {
    let pictures = try recipes().filter { $0.command.contains(" --image ") }
    #expect(!pictures.isEmpty)
    try check(pictures)
  }

  private func check(_ recipes: [(command: String, output: String)]) throws {
    for (command, documented) in recipes {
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

private let imageIO: Bool = {
  #if canImport(ImageIO)
    return true
  #else
    return false
  #endif
}()

/// `validate-shape --image` through the built binary: pictures are written at test time.
@Suite struct ValidateShapeImageCLITests {
  static let profile = try! loadProfile(atPath: seedVector)
  static let width = 1800
  static let height = 80

  @Test(.enabled(if: !imageIO, "off macOS --image is refused, which is all that can be checked"))
  func aPictureNeedsMacOSElsewhere() throws {
    let r = try runCLI(["validate-shape", seedVector, "--image", "x.png", "--ink", "000000", "--json"])
    #expect(r.status == 2)
    let doc = try JSONValue.parse(r.stdout)
    #expect(doc["error"] == .string("usage") && doc["message"] == .string("reading a picture needs macOS (ImageIO)"))
  }

  @Test(.enabled(if: !imageIO, "off macOS --image is refused, which is all that can be checked"))
  func theMacOSMessageComesBeforeAnythingElseIsChecked() throws {
    for extra in [
      ["no-such-profile.json"], [seedVector, "--space", "nowhere"], [seedVector, "--space", "framebuffer-px"],
    ] {
      let r = try runCLI(["validate-shape"] + extra + ["--image", "x.png", "--json"])
      #expect(r.status == 2, "\(extra)")
      let doc = try JSONValue.parse(r.stdout)
      #expect(doc["message"] == .string("reading a picture needs macOS (ImageIO)"), "\(extra): \(r.stdout)")
    }
  }

  @Test func bothFormsOrNoneIsAUsageError() throws {
    for arguments in [
      ["validate-shape", seedVector, "--json"],
      ["validate-shape", seedVector, "--image", "x.png", "--path", "M0 0 H1 V1 Z", "--ink", "000000", "--json"],
      ["validate-shape", seedVector, "--path", "M0 0 H1 V1 Z", "--ink", "000000", "--json"],
      ["validate-shape", seedVector, "--path", "M0 0 H1 V1 Z", "--region", "0,0,1,1", "--json"],
      ["validate-shape", seedVector, "--path", "M0 0 H1 V1 Z", "--ink-tolerance", "16", "--json"],
      ["validate-shape", seedVector, "--path", "M0 0 H1 V1 Z", "--space", "framebuffer-px", "--json"],
    ] {
      let r = try runCLI(arguments)
      #expect(r.status == 2, "\(arguments): \(r.stdout)")
    }
  }

  #if canImport(ImageIO)
    /// Writes `image` as a PNG in a fresh directory and returns its path.
    private func write(_ image: SRGBImage, into dir: URL, name: String = "shape.png") throws -> String {
      let file = dir.appendingPathComponent(name)
      try pngData(image).write(to: file)
      return file.path
    }

    private func json(_ arguments: [String]) throws -> (status: Int32, doc: JSONValue) {
      let r = try runCLI(arguments + ["--json"])
      return (r.status, try JSONValue.parse(r.stdout))
    }
  #endif

  @Test(.enabled(if: imageIO, "writing and reading pictures needs macOS (ImageIO)"))
  func aTracedRingIsOffByItsOuterOffset() throws {
    #if canImport(ImageIO)
      let dir = try scratch()
      defer { try? FileManager.default.removeItem(at: dir) }
      let ring = try NotchContour(profile: Self.profile).ring(inner: 2, outer: 6)
      let file = try write(picture(of: ring.loops, width: Self.width, height: Self.height), into: dir)
      let r = try json(["validate-shape", seedVector, "--image", file, "--ink", "000000"])
      #expect(r.status == 1)
      let known = try offsetDeviation(of: Self.profile, by: 6)
      let gap = r.doc["maxDeviation"]?.doubleValue ?? 0
      #expect(abs(gap - known) <= 0.15, "\(gap) against \(known)")
      #expect(r.doc["traced"]?["blobs"] == .integer(1))
      #expect((r.doc["traced"]?["vertices"]?.intValue ?? 0) > 0)
      #expect(
        try json(["validate-shape", seedVector, "--image", file, "--ink", "000000", "--tolerance", "\(known + 0.2)"])
          .status == 0)
    #endif
  }

  @Test(.enabled(if: imageIO, "writing and reading pictures needs macOS (ImageIO)"))
  func aShapeOffByAKnownDistanceAgreesWithItsPathForm() throws {
    #if canImport(ImageIO)
      let dir = try scratch()
      defer { try? FileManager.default.removeItem(at: dir) }
      let shifted = moved([Self.profile.polygon], dx: 1.25, dy: 0)
      let file = try write(picture(of: shifted, width: Self.width, height: Self.height), into: dir)
      let byImage = try json(["validate-shape", seedVector, "--image", file, "--ink", "000000"])
      #expect(byImage.status == 1)
      let gap = byImage.doc["maxDeviation"]?.doubleValue ?? 0
      #expect(abs(gap - 1.25) <= 0.2, "\(gap)")
      let byPath = try json(["validate-shape", seedVector, "--path", pathData(shifted)])
      #expect(abs(gap - (byPath.doc["maxDeviation"]?.doubleValue ?? 0)) <= 0.2)
    #endif
  }

  @Test(.enabled(if: imageIO, "writing and reading pictures needs macOS (ImageIO)"))
  func aPictureWithNoInkExitsTwoNamingTheRegion() throws {
    #if canImport(ImageIO)
      let dir = try scratch()
      defer { try? FileManager.default.removeItem(at: dir) }
      let blank = picture(
        coverage: [Double](repeating: 0, count: Self.width * Self.height), width: Self.width, height: Self.height)
      let file = try write(blank, into: dir)
      let r = try json(["validate-shape", seedVector, "--image", file, "--ink", "000000"])
      #expect(r.status == 2)
      #expect(r.doc["error"] == .string("usage"))
      let message = r.doc["message"]?.stringValue ?? ""
      #expect(
        message.hasPrefix("no pixel within 16 of 000000 in region 0,0,\(Self.width),\(Self.height)"), "\(message)")
    #endif
  }

  @Test(.enabled(if: imageIO, "writing and reading pictures needs macOS (ImageIO)"))
  func inkOnATransparentBackgroundExitsTwoAskingForASolidOne() throws {
    #if canImport(ImageIO)
      let dir = try scratch()
      defer { try? FileManager.default.removeItem(at: dir) }
      let onTransparent = transparent(picture(of: [Self.profile.polygon], width: Self.width, height: Self.height))
      let file = try write(onTransparent, into: dir)
      let r = try json(["validate-shape", seedVector, "--image", file, "--ink", "000000"])
      #expect(r.status == 2)
      #expect(r.doc["error"] == .string("usage"))
      #expect(
        r.doc["message"]
          == .string("the background is transparent; flatten the picture onto a solid colour first"),
        "\(r.doc)")
    #endif
  }

  @Test(.enabled(if: imageIO, "writing and reading pictures needs macOS (ImageIO)"))
  func aHalfScalePictureIsCheckedInFramebufferPixels() throws {
    #if canImport(ImageIO)
      let dir = try scratch()
      defer { try? FileManager.default.removeItem(at: dir) }
      let half = [Self.profile.polygon].map { $0.map { Point<PanelPixels>(x: $0.x / 2, y: $0.y / 2) } }
      let file = try write(picture(of: half, width: 900, height: 50), into: dir)
      let fb = ["--space", "framebuffer-px", "--geometry", "3024x1964,1512x982,1512x982"]
      let r = try json(["validate-shape", seedVector, "--image", file, "--ink", "000000", "--tolerance", "1"] + fb)
      #expect(r.status == 0)
      #expect(r.doc["space"] == .string("framebuffer-px"))
      #expect((r.doc["maxDeviation"]?.doubleValue ?? 9) <= 1)
      let panel = try json(["validate-shape", seedVector, "--image", file, "--ink", "000000"])
      #expect(panel.status == 1 && (panel.doc["maxDeviation"]?.doubleValue ?? 0) > 100)
      let big = try write(
        picture(of: [Self.profile.polygon], width: Self.width, height: Self.height), into: dir, name: "big.png")
      #expect(try json(["validate-shape", seedVector, "--image", big, "--ink", "000000"] + fb).status == 2)
    #endif
  }

  @Test(.enabled(if: imageIO, "writing and reading pictures needs macOS (ImageIO)"))
  func theInkToleranceAndRegionAreOptions() throws {
    #if canImport(ImageIO)
      let dir = try scratch()
      defer { try? FileManager.default.removeItem(at: dir) }
      let image = painting(
        picture(of: [Self.profile.polygon], width: Self.width, height: Self.height),
        PixelRect(x: 100, y: 10, width: 400, height: 60),
        (0, 0, 0))
      let file = try write(image, into: dir)
      #expect(try json(["validate-shape", seedVector, "--image", file, "--ink", "000000"]).status == 1)
      let r = try json([
        "validate-shape", seedVector, "--image", file, "--ink", "#000000", "--ink-tolerance", "8", "--region",
        "1200,0,600,80",
      ])
      #expect(r.status == 0)
      #expect(r.doc["traced"]?["region"]?["width"] == .integer(600))
      #expect(r.doc["traced"]?["inkTolerance"] == .number(8))
      for bad in [
        "1,2,3", "0,0,0,5", "-1,0,5,5", "a,b,c,d", "1700,0,200,80", "9223372036854775807,0,1,1",
        "0,9223372036854775807,1,1", "0,0,9223372036854775807,1", "0,0,1,9223372036854775807",
        "1,1,9223372036854775807,9223372036854775807",
      ] {
        #expect(
          try json(["validate-shape", seedVector, "--image", file, "--ink", "000000", "--region", bad]).status == 2,
          "\(bad)")
      }
    #endif
  }
}

/// `notched target`: the frames of a camera session, drawn at panel resolution, and the photographs of them reduced.
@Suite(.serialized) struct TargetCommandTests {
  static let panelWidth = 600
  static let panelHeight = 300
  /// The housing the synthetic photographs show: a 200×40 px notch, left corner a circle of radius 12, right corner a
  /// superellipse of exponent 4 and radius 14. Not a measurement of any device.
  static let truth = notchOutline(
    x: 200, width: 200, height: 40, radius: 12, exponent: 2, rightRadius: 14, rightExponent: 4)
  /// The start contour: inside the housing by 1.5 px at the sides and 1 px at the bottom.
  static let start = notchOutline(
    x: 201.5, width: 197, height: 39, radius: 11, exponent: 2, rightRadius: 13, rightExponent: 4)

  /// Writes `start.json` and `session.json` in `dir`; `extra` adds or replaces session keys. The session's key is the
  /// rig's; the start profile's is `startKey` when given.
  private func writeSession(
    in dir: URL, method: String, extra: [String: JSONValue] = [:], startKey: ProfileKey? = nil
  ) throws {
    let key = ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: Self.panelWidth, panelHeight: Self.panelHeight, displayVendor: 0,
      displayProduct: 0)
    let start = try Profile(
      id: "start", key: startKey ?? key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      contour: Self.start.map { ContourVertex(x: $0.x, y: $0.y, sigma: 1) }, status: .seed, scope: .device
    ).sealed()
    try Data(try start.fileBytes()).write(to: dir.appendingPathComponent("start.json"))
    var session: [String: JSONValue] = [
      "method": .string(method), "scope": .string("device"), "contributor": .string("test"),
      "date": .string("2026-11-03"),
      "key": .object([
        "modelIdentifier": .string(key.modelIdentifier), "panelWidth": .integer(key.panelWidth),
        "panelHeight": .integer(key.panelHeight), "displayVendor": .integer(key.displayVendor),
        "displayProduct": .integer(key.displayProduct),
      ]), "fingerprint": start.json["fingerprint"]!, "start": .string("start.json"),
    ]
    session.merge(extra) { _, new in new }
    try Data(try JSONValue.object(session).canonicalPretty()).write(to: dir.appendingPathComponent("session.json"))
  }

  private func files(_ dir: URL) throws -> [String: [UInt8]] {
    var out: [String: [UInt8]] = [:]
    for name in try FileManager.default.contentsOfDirectory(atPath: dir.path) {
      out[name] = [UInt8](try Data(contentsOf: dir.appendingPathComponent(name)))
    }
    return out
  }

  /// Two runs of the binary write the same files with the same bytes, the bytes are the core's frames, and the JSON
  /// lists each file's digest.
  @Test func targetCommandWritesFramesTwiceTheSame() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    try writeSession(in: dir, method: "photometry")
    let session = dir.appendingPathComponent("session.json").path
    let first = try runCLI(["target", session, "--out", dir.appendingPathComponent("a").path, "--json"])
    let second = try runCLI(["target", session, "--out", dir.appendingPathComponent("b").path, "--json"])
    #expect(first.status == 0 && second.status == 0, "\(first.stderr + second.stderr)")
    let a = try files(dir.appendingPathComponent("a"))
    let b = try files(dir.appendingPathComponent("b"))
    #expect(a == b)
    #expect(first.stdout.replacingOccurrences(of: "/a", with: "/b") == second.stdout)
    let names = ["edge.png", "dark.png"] + (0..<4).flatMap { dy in (0..<4).map { dx in "phase-\(dx)-\(dy).png" } }
    #expect(Set(a.keys) == Set(names), "\(a.keys.sorted())")
    // the bytes are the core's frames
    let spec = try TargetSpec.decode(try JSONValue.parse(try readFileBytes(session)))
    let start = try Profile.decode(
      try JSONValue.parse(try readFileBytes(dir.appendingPathComponent("start.json").path)))
    let plan = try targetPlan(spec, start: start)
    for frame in plan.frames {
      let levels = targetLevels(frame, plan: plan, panelWidth: Self.panelWidth, panelHeight: Self.panelHeight)
      #expect(
        a[frame.name] == GreyscalePNG.encode(width: Self.panelWidth, height: Self.panelHeight, levels: levels),
        "\(frame.name)")
    }
    // the summary
    let doc = try JSONValue.parse(Array(first.stdout.utf8))
    #expect(doc["ok"] == .bool(true) && doc["method"] == .string("photometry"))
    #expect(
      doc["panel"]?["width"] == .integer(Self.panelWidth) && doc["panel"]?["height"] == .integer(Self.panelHeight))
    #expect(doc["layout"]?["sides"] == .array([.string("left"), .string("right"), .string("bottom")]))
    #expect(doc["layout"]?["fiducialSide"] == .integer(8))
    #expect(doc["photometryArea"] != .null)
    let frames = try #require(doc["frames"]?.arrayValue)
    #expect(frames.compactMap { $0["file"]?.stringValue } == names)
    for f in frames {
      let name = try #require(f["file"]?.stringValue)
      let frameBytes = try #require(a[name])
      #expect(f["sha256"]?.stringValue == SHA256.hash(frameBytes).prefixed, "\(name)")
    }
    #expect(frames[2]["dx"] == .integer(0) && frames[3]["dx"] == .integer(1) && frames[6]["dy"] == .integer(1))
    // text output: one line per file; edge integration draws the edge frame only
    let text = try runCLI(["target", session, "--out", dir.appendingPathComponent("c").path])
    #expect(
      text.status == 0 && text.stdout.hasPrefix("edge.png  edge target\ndark.png  dark frame\n"), "\(text.stdout)")
    try writeSession(in: dir, method: "edge-integration")
    let edge = try runCLI(["target", session, "--out", dir.appendingPathComponent("d").path, "--json"])
    #expect(edge.status == 0, "\(edge.stderr)")
    #expect(try files(dir.appendingPathComponent("d")).keys.sorted() == ["edge.png"])
    #expect(try JSONValue.parse(Array(edge.stdout.utf8))["photometryArea"] == .null)
  }

  @Test func targetCommandErrors() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let out = dir.appendingPathComponent("out").path
    let session = dir.appendingPathComponent("session.json").path
    func code(_ r: (status: Int32, stdout: String, stderr: String)) -> String? {
      (try? JSONValue.parse(Array(r.stdout.utf8)))?["error"]?.stringValue
    }
    // no session file
    var r = try runCLI(["target", session, "--out", out, "--json"])
    #expect(r.status == 1 && code(r) == "file", "\(r.stdout)")
    // a session that is not JSON
    try Data("{".utf8).write(to: URL(fileURLWithPath: session))
    r = try runCLI(["target", session, "--out", out, "--json"])
    #expect(r.status == 1 && code(r) == "file", "\(r.stdout)")
    // a method the target does not serve
    try writeSession(in: dir, method: "row-mask")
    r = try runCLI(["target", session, "--out", out, "--json"])
    #expect(r.status == 2 && code(r) == "usage", "\(r.stdout)")
    // a missing start profile
    try writeSession(in: dir, method: "edge-integration")
    try FileManager.default.removeItem(at: dir.appendingPathComponent("start.json"))
    r = try runCLI(["target", session, "--out", out, "--json"])
    #expect(r.status == 1 && code(r) == "file", "\(r.stdout)")
    // a start for another panel
    try writeSession(
      in: dir, method: "edge-integration",
      startKey: ProfileKey(
        modelIdentifier: "Test1,1", panelWidth: Self.panelWidth + 2, panelHeight: Self.panelHeight, displayVendor: 0,
        displayProduct: 0))
    r = try runCLI(["target", session, "--out", out, "--json"])
    #expect(r.status == 1 && code(r) == "profile", "\(r.stdout)")
    // a region with fewer than three sides of room
    try writeSession(
      in: dir, method: "edge-integration",
      extra: [
        "target": .object([
          "margin": .integer(Self.panelHeight / 2 - 1), "gap": .integer(Self.panelHeight / 2 - 1),
        ])
      ])
    r = try runCLI(["target", session, "--out", out, "--json"])
    #expect(
      r.status == 2 && code(r) == "usage" && r.stdout.contains("sides of the region"), "\(r.status) \(r.stdout)")
    // fields out of range: a usage error naming the field, never a trap
    let shorter = min(Self.panelWidth, Self.panelHeight)
    let distance = (shorter - 1) / 2
    for (field, extra, says) in [
      ("target perSide", ["target": JSONValue.object(["perSide": .integer(-1)])], "at least 1"),
      ("target fiducialSide", ["target": .object(["fiducialSide": .integer(0)])], "at least 1"),
      ("target margin", ["target": .object(["margin": .integer(-1)])], "at least 0"),
      ("target gap", ["target": .object(["gap": .integer(-1)])], "at least 0"),
      ("photometry margin", ["photometry": .object(["margin": .integer(-500)])], "at least 0"),
      ("target margin", ["target": .object(["margin": .integer(1 << 62)])], "at most \(distance)"),
      ("target gap", ["target": .object(["gap": .integer(1 << 62)])], "at most \(distance)"),
      ("photometry margin", ["photometry": .object(["margin": .integer(1 << 62)])], "at most \(distance)"),
      ("target fiducialSide", ["target": .object(["fiducialSide": .integer(1 << 40)])], "at most \(shorter)"),
      ("target perSide", ["target": .object(["perSide": .integer(4_000_000_000_000)])], "at most \(shorter / 8)"),
      ("photometry pitch", ["photometry": .object(["pitch": .integer(4000)])], "at most \(TargetSpec.maxPitch)"),
      ("target margin", ["target": .object(["margin": .string("30")])], "must be an integer"),
      ("photometry margin", ["photometry": .object(["margin": .number(12.5)])], "must be an integer"),
    ] {
      try writeSession(in: dir, method: "photometry", extra: extra)
      r = try runCLI(["target", session, "--out", out, "--json"])
      let message = (try? JSONValue.parse(Array(r.stdout.utf8)))?["message"]?.stringValue ?? ""
      #expect(
        r.status == 2 && code(r) == "usage" && message.contains(field) && message.contains(says),
        "\(field): \(r.status) \(r.stdout)")
    }
    // a directory that cannot be made: its parent is a file
    try writeSession(in: dir, method: "edge-integration")
    r = try runCLI(["target", session, "--out", session + "/frames", "--json"])
    #expect(r.status == 1 && code(r) == "file", "\(r.stdout)")
    // none of the failures left a frame, and without --json the message goes to standard error
    #expect(!FileManager.default.fileExists(atPath: out))
    r = try runCLI(["target", session, "--out", session + "/frames"])
    #expect(r.status == 1 && r.stdout.isEmpty)
    #expect(r.stderr == "notched: cannot create \(session)/frames\n", "\(r.stderr)")
    // no --out
    #expect(try runCLI(["target", session]).status == 2)
  }

  /// The tool's frames, photographed by the forward model through three known cameras, reduce to the housing within
  /// the profile's own stated error: the edge target drawn with non-default parameters, the housing occluding it, a
  /// homography per photo, blur and noise.
  @Test func targetPhotographsReduceToTheHousing() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let photos = (1...3).map { "photo-\($0).pfm" }
    try writeSession(
      in: dir, method: "edge-integration",
      extra: [
        "target": .object([
          "margin": .integer(20), "gap": .integer(20), "perSide": .integer(5), "fiducialSide": .integer(6),
        ]), "photos": .array(photos.map { .string($0) }),
      ])
    let session = dir.appendingPathComponent("session.json").path
    let target = try runCLI(["target", session, "--out", dir.appendingPathComponent("target").path])
    #expect(target.status == 0, "\(target.stderr)")
    // what the tool wrote is the frame the forward model emits
    let png = [UInt8](try Data(contentsOf: dir.appendingPathComponent("target/edge.png")))
    let spec = try TargetSpec.decode(try JSONValue.parse(try readFileBytes(session)))
    let start = try Profile.decode(
      try JSONValue.parse(try readFileBytes(dir.appendingPathComponent("start.json").path)))
    let plan = try targetPlan(spec, start: start)
    let levels = targetLevels(plan.frames[0], plan: plan, panelWidth: Self.panelWidth, panelHeight: Self.panelHeight)
    #expect(png == GreyscalePNG.encode(width: Self.panelWidth, height: Self.panelHeight, levels: levels))
    var scene = SyntheticScene(
      emission: { x, y in
        x >= 0 && x < Self.panelWidth && y >= 0 && y < Self.panelHeight && levels[y * Self.panelWidth + x] == 255
          ? 0.8 : 0
      }, occluder: Self.truth)
    scene.depth = 0
    let poses: [(dx: Double, roll: Double)] = [(-150, -0.02), (0, 0), (150, 0.03)]
    for (i, pose) in poses.enumerated() {
      // 4 photo px per panel px, from 400 mm at a 0.1 mm pitch
      let camera = SyntheticCamera(
        centre: CameraCentre(x: 300 + pose.dx, y: 40, z: 4000), target: Point(x: 300, y: 40), focal: 16000,
        roll: pose.roll, width: 1320, height: 520)
      var options = PhotoOptions()
      options.blur = 1.5
      options.noise = 0.01
      let photo = renderPhoto(scene, camera: camera, options: options, seed: UInt64(901 + i))
      try Data(writePFM(LinearImage(channels: [photo]))).write(to: dir.appendingPathComponent(photos[i]))
    }
    let profilePath = dir.appendingPathComponent("profile.json").path
    let reduced = try runCLI(["reduce", session, "--out", profilePath, "--json"])
    #expect(reduced.status == 0, "\(reduced.stdout + reduced.stderr)")
    let summary = try JSONValue.parse(Array(reduced.stdout.utf8))
    #expect(summary["status"] == .string("measured"), "\(summary)")
    let profile = try Profile.decode(try JSONValue.parse(try readFileBytes(profilePath)))
    let curved = curvedVertices(profile.polygon)
    var errors: [Bool: [Double]] = [:]
    var inside: [Bool: Int] = [:]
    for (i, v) in profile.contour.enumerated() where (v.sigma ?? 0) > 0 && v.y >= 1.5 {
      let e = abs(Self.distance(from: v.point, to: Self.truth))
      errors[curved[i], default: []].append(e)
      if e <= 1.96 * (v.sigma ?? 0) { inside[curved[i], default: 0] += 1 }
    }
    let stated = [false: profile.error.contourMax95Straight, true: profile.error.contourMax95Corner]
    for corner in [false, true] {
      let name = corner ? "corner" : "straight"
      let e = errors[corner, default: []].sorted()
      #expect(e.count > 50, "\(name): \(e.count) vertices")
      guard !e.isEmpty else { continue }
      let p95 = e[max(0, Int((0.95 * Double(e.count)).rounded(.up)) - 1)]
      let statedError: Double? = stated[corner] ?? nil
      let figure = try #require(statedError, "\(name): no stated error")
      print(
        "target e2e \(name): n \(e.count), p95 \(p95), stated \(figure), max \(e.last!), within 1.96 sigma \(inside[corner, default: 0])"
      )
      #expect(p95 <= figure, "\(name): 95th percentile \(p95) px above the stated \(figure) px")
      #expect(figure <= 0.5, "\(name): the stated error \(figure) px is above 0.5 px")
      #expect(Double(inside[corner, default: 0]) / Double(e.count) >= 0.90, "\(name): within 1.96 sigma")
      #expect(e.last! <= 0.3, "\(name): worst vertex \(e.last!) px")
    }
  }

  /// Distance from `p` to the closed polygon, positive outside it.
  static func distance(from p: Point<PanelPixels>, to poly: [Point<PanelPixels>]) -> Double {
    var best = Double.infinity
    var inside = false
    for i in poly.indices {
      let a = poly[i]
      let b = poly[(i + 1) % poly.count]
      let ab = b - a
      let t = max(0, min(1, (p - a).dot(ab) / max(1e-12, ab.dot(ab))))
      best = min(best, p.distance(to: a + ab * t))
      if (a.y > p.y) != (b.y > p.y), p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) { inside.toggle() }
    }
    return inside ? -best : best
  }
}

private func readFileBytes(_ path: String) throws -> [UInt8] {
  [UInt8](try Data(contentsOf: URL(fileURLWithPath: path)))
}

/// `export --format coverage-png` and the svg document the command shares with the release assets.
@Suite struct ExportCoveragePNGCommandTests {
  @Test func coveragePNGIsTheCoreFile() throws {
    let run = try runCLIBytes(["export", seedVector, "--format", "coverage-png"])
    let seed = try loadProfile(atPath: seedVector)
    let expected = try coveragePNG(seed, mode: DisplayMode(width: seed.key.panelWidth, height: seed.key.panelHeight))
    #expect(run.status == 0 && run.data == expected.bytes, "\(run.stderr)")
  }

  /// `--mode` sets the frame, `-o` writes the file, and `--json` describes the file instead of printing it.
  @Test func modeOutputAndJSON() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("c.png").path
    let written = try runCLI(["export", seedVector, "--format", "coverage-png", "--mode", "1512x982", "-o", file])
    #expect(written.status == 0 && written.stdout.isEmpty, "\(written.stderr)")
    let seed = try loadProfile(atPath: seedVector)
    let expected = try coveragePNG(seed, mode: DisplayMode(width: 1512, height: 982))
    #expect(try readFileBytes(file) == expected.bytes)
    let json = try runCLI(["export", seedVector, "--format", "coverage-png", "--mode", "1512x982", "--json"])
    let doc = try JSONValue.parse(Array(json.stdout.utf8))
    #expect(json.status == 0 && doc["ok"] == .bool(true), "\(json.stdout)")
    #expect(doc["sha256"]?.stringValue == SHA256.hash(expected.bytes).prefixed)
    #expect(doc["bytes"] == .integer(expected.bytes.count))
    #expect(doc["derivation"]?["operation"] == .string("coverage-png/1"))
    #expect(doc["derivation"]?["parameters"]?["framebufferWidth"] == .integer(1512))
    let bad = try runCLI(["export", seedVector, "--format", "coverage-png", "--mode", "wide"])
    #expect(bad.status == 2, "\(bad.stderr)")
  }

  /// A side over 16384 px is a usage error naming the limit, for both raster formats, before anything is allocated.
  @Test func modeIsCappedPerSide() throws {
    for format in ["coverage", "coverage-png"] {
      for mode in ["16385x10", "10x16385", "4611686018427387904x4"] {
        let run = try runCLI(["export", seedVector, "--format", format, "--mode", mode, "--json"])
        #expect(run.status == 2, "\(format) \(mode): \(run.stdout) \(run.stderr)")
        #expect(run.stdout.contains("\"error\":\"usage\"") && run.stdout.contains("16384"), "\(run.stdout)")
      }
    }
    let atLimit = try runCLI(["export", seedVector, "--format", "coverage-png", "--mode", "16384x1", "--json"])
    #expect(atLimit.status == 0, "\(atLimit.stdout) \(atLimit.stderr)")
  }

  /// `--offset` belongs to svg, svg-path, and points; the raster formats and rows refuse it.
  @Test func offsetWithARasterFormatIsAUsageError() throws {
    for format in ["coverage", "coverage-png", "rows"] {
      let run = try runCLI(["export", seedVector, "--format", format, "--offset", "5", "--json"])
      #expect(run.status == 2, "\(format): \(run.stdout) \(run.stderr)")
      #expect(run.stdout.contains("\"error\":\"usage\"") && run.stdout.contains("--offset"), "\(run.stdout)")
    }
    let fine = try runCLI(["export", seedVector, "--format", "svg-path", "--offset", "5"])
    #expect(fine.status == 0, "\(fine.stderr)")
  }

  @Test func noneProfileIsRefused() throws {
    let none = packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-none.json").path
    let run = try runCLI(["export", none, "--format", "coverage-png"])
    #expect(run.status == 1 && run.stderr.contains("cutout-none-refused"), "\(run.stderr)")
  }

  /// The svg document's bytes, captured from the command before its builder moved into the operations, with the
  /// library version blanked so a version bump does not change the pin.
  @Test func svgDocumentIsUnchanged() throws {
    let run = try runCLIBytes(["export", seedVector, "--format", "svg"])
    #expect(run.status == 0)
    let text = String(decoding: run.data, as: UTF8.self)
      .replacingOccurrences(of: "\"libraryVersion\":\"\(Notched.version)\"", with: "\"libraryVersion\":\"VERSION\"")
    #expect(SHA256.hash(Array(text.utf8)).hex == "54e0cd33052d37e0081c1b691c8cabfa1a2feee03281f708d943d9c7d0f91abe")
  }
}

/// `release-assets` through the built binary.
@Suite struct ReleaseAssetsCommandTests {
  private static let vectors = packageRoot.appendingPathComponent("vectors/schema-0.4")

  /// A folder holding copies of the seed and hole vectors.
  private func profileFolder(in dir: URL) throws -> URL {
    let folder = dir.appendingPathComponent("profiles")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for source in [
      URL(fileURLWithPath: seedVector), Self.vectors.appendingPathComponent("profile-synthetic-hole.json"),
    ] {
      try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent(source.lastPathComponent))
    }
    return folder
  }

  /// The seed vector under another id, sealed again.
  private func seed(withID id: String) throws -> [UInt8] {
    var p = try Profile.decode(JSONValue.parse(try readFileBytes(seedVector)))
    p.id = id
    return try p.sealed().fileBytes()
  }

  private func files(_ dir: URL) throws -> [String: [UInt8]] {
    var out: [String: [UInt8]] = [:]
    for name in try FileManager.default.contentsOfDirectory(atPath: dir.path) {
      out[name] = try readFileBytes(dir.appendingPathComponent(name).path)
    }
    return out
  }

  /// Two runs, one into a new folder and one into an existing empty folder, write the same names and bytes, for the
  /// given folder and for the published profiles.
  @Test func twoRunsAreByteIdentical() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let folder = try profileFolder(in: dir)
    let empty = dir.appendingPathComponent("b")
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    let first = try runCLI(["release-assets", "--out", dir.appendingPathComponent("a").path, "--profiles", folder.path])
    let second = try runCLI(["release-assets", "--out", empty.path, "--profiles", folder.path])
    #expect(first.status == 0 && second.status == 0, "\(first.stderr + second.stderr)")
    let a = try files(dir.appendingPathComponent("a"))
    let fromEmpty = try files(empty)
    #expect(a == fromEmpty)
    #expect(a.count == 4 + 4 + 1, "\(a.keys.sorted())")
    #expect(first.stdout == second.stdout)
    #expect(
      first.stdout
        == "synthetic-hole: 4 files\nsynthetic-seed: 4 files\n",
      "\(first.stdout)")
    // the published profiles, twice
    let p1 = try runCLI(["release-assets", "--out", dir.appendingPathComponent("p1").path])
    let p2 = try runCLI(["release-assets", "--out", dir.appendingPathComponent("p2").path])
    #expect(p1.status == 0 && p2.status == 0, "\(p1.stderr + p2.stderr)")
    #expect(try files(dir.appendingPathComponent("p1")) == (try files(dir.appendingPathComponent("p2"))))
    // no written file holds the output path, the profiles path, the home folder, or the host name
    let secrets = [
      dir.path, folder.path, NSHomeDirectory(), ProcessInfo.processInfo.hostName,
      dir.resolvingSymlinksInPath().path,
    ].filter { !$0.isEmpty && $0 != "/" }
    for folderName in ["a", "p1"] {
      for (name, bytes) in try files(dir.appendingPathComponent(folderName)) {
        for secret in secrets {
          #expect(Data(bytes).range(of: Data(secret.utf8)) == nil, "\(folderName)/\(name) holds \(secret)")
        }
      }
    }
  }

  /// With no --profiles the set is one per profile file the module publishes.
  @Test func defaultSourceIsThePublishedProfiles() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let run = try runCLI(["release-assets", "--out", dir.appendingPathComponent("o").path, "--json"])
    #expect(run.status == 0, "\(run.stderr)")
    let published = packageRoot.appendingPathComponent("Sources/NotchedProfiles/Profiles")
    let ids = try FileManager.default.contentsOfDirectory(atPath: published.path).filter { $0.hasSuffix(".json") }
      .map { String($0.dropLast(5)) }.sorted()
    #expect(!ids.isEmpty)
    let doc = try JSONValue.parse(Array(run.stdout.utf8))
    #expect(doc["ok"] == .bool(true))
    #expect(doc["profiles"]?.arrayValue?.compactMap { $0["id"]?.stringValue } == ids)
    let written = try files(dir.appendingPathComponent("o"))
    for id in ids {
      let source = try readFileBytes(published.appendingPathComponent(id + ".json").path)
      #expect(written[id + ".json"] == source)
    }
  }

  /// The coverage picture of a release is the picture `export --format coverage-png` prints, and the outline is
  /// `export --format svg`.
  @Test func assetsEqualTheExportCommands() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let run = try runCLI(["release-assets", "--out", dir.path + "/o", "--profiles", try profileFolder(in: dir).path])
    #expect(run.status == 0, "\(run.stderr)")
    let written = try files(dir.appendingPathComponent("o"))
    let png = try runCLIBytes(["export", seedVector, "--format", "coverage-png"])
    #expect(written["synthetic-seed.coverage.png"] == png.data)
    let svg = try runCLIBytes(["export", seedVector, "--format", "svg"])
    #expect(written["synthetic-seed.svg"] == svg.data)
  }

  /// A folder holding the none vector is refused whole, with the named problem, and nothing is written.
  @Test func aNoneProfileInTheFolderIsRefused() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let folder = try profileFolder(in: dir)
    let none = Self.vectors.appendingPathComponent("profile-synthetic-none.json")
    try FileManager.default.copyItem(at: none, to: folder.appendingPathComponent(none.lastPathComponent))
    let out = dir.appendingPathComponent("o")
    let run = try runCLI(["release-assets", "--out", out.path, "--profiles", folder.path])
    #expect(run.status == 1 && run.stderr.contains("cutout-none-refused"), "\(run.stderr)")
    #expect(!FileManager.default.fileExists(atPath: out.path))
  }

  @Test func refusals() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let folder = try profileFolder(in: dir)
    // a folder with files in it is never written into
    let full = dir.appendingPathComponent("full")
    try FileManager.default.createDirectory(at: full, withIntermediateDirectories: true)
    try Data("old".utf8).write(to: full.appendingPathComponent("stale.txt"))
    let used = try runCLI(["release-assets", "--out", full.path, "--profiles", folder.path])
    #expect(used.status == 2 && used.stderr.contains("is not empty"), "\(used.stderr)")
    #expect(try files(full).keys.sorted() == ["stale.txt"])
    // --out and --check together, and neither
    let both = try runCLI(["release-assets", "--out", dir.path + "/x", "--check", dir.path])
    #expect(both.status == 2 && both.stderr.contains("exactly one"), "\(both.stderr)")
    #expect(try runCLI(["release-assets"]).status == 2)
    #expect(try runCLI(["release-assets", "--check", dir.path, "--profiles", folder.path]).status == 2)
    // an --out that cannot be made names the folder as written, with no system reason
    let blocker = dir.appendingPathComponent("blocker")
    try Data("x".utf8).write(to: blocker)
    let under = try runCLI(["release-assets", "--out", blocker.path + "/o", "--profiles", folder.path])
    #expect(under.status == 1 && under.stderr == "notched: cannot create \(blocker.path)/o\n", "\(under.stderr)")
    // an invalid file stops the run before anything is written
    try Data("{}".utf8).write(to: folder.appendingPathComponent("bad.json"))
    let bad = try runCLI(["release-assets", "--out", dir.path + "/y", "--profiles", folder.path])
    #expect(bad.status == 1 && bad.stderr.contains("bad.json is not a valid profile"), "\(bad.stderr)")
    #expect(!FileManager.default.fileExists(atPath: dir.path + "/y"))
    // output names that clash stop the run before anything is written: exit 1, `profile`, both files named
    let clash = dir.appendingPathComponent("clash")
    try FileManager.default.createDirectory(at: clash, withIntermediateDirectories: true)
    try Data(try seed(withID: "x")).write(to: clash.appendingPathComponent("a.json"))
    try Data(try seed(withID: "x.digests")).write(to: clash.appendingPathComponent("b.json"))
    // an id ending in .digests is refused, naming its file, before anything is written
    let exact = try runCLI(["release-assets", "--out", dir.path + "/c1", "--profiles", clash.path])
    #expect(exact.status == 1 && exact.stderr.contains("b.json has the profile id x.digests"), "\(exact.stderr)")
    let exactJSON = try runCLI(["release-assets", "--out", dir.path + "/c1", "--profiles", clash.path, "--json"])
    #expect(exactJSON.status == 1 && exactJSON.stdout.contains("\"error\":\"profile\""), "\(exactJSON.stdout)")
    #expect(!FileManager.default.fileExists(atPath: dir.path + "/c1"))
    try Data(try seed(withID: "X")).write(to: clash.appendingPathComponent("b.json"))
    let folded = try runCLI(["release-assets", "--out", dir.path + "/c2", "--profiles", clash.path])
    #expect(folded.status == 1 && folded.stderr.contains("X.json and x.json"), "\(folded.stderr)")
    #expect(!FileManager.default.fileExists(atPath: dir.path + "/c2"))
    // no profile file
    let none = dir.appendingPathComponent("none")
    try FileManager.default.createDirectory(at: none, withIntermediateDirectories: true)
    let empty = try runCLI(["release-assets", "--out", dir.path + "/z", "--profiles", none.path, "--json"])
    #expect(empty.status == 1 && empty.stdout.contains("\"error\":\"profile\""), "\(empty.stdout)")
  }

  /// A missing or unreadable `--profiles` folder, an unreadable `--out` folder, and an `--out` that is a file, are
  /// `file` errors with the tool's own message naming the folder: exit 1, the same for `--check`.
  @Test func unreadableFoldersAreFileErrors() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let missing = dir.appendingPathComponent("nope").path
    let aFile = dir.appendingPathComponent("plain.txt")
    try Data("x".utf8).write(to: aFile)
    let out = dir.appendingPathComponent("o").path
    for source in [missing, aFile.path] {
      let run = try runCLI(["release-assets", "--out", out, "--profiles", source, "--json"])
      let doc = try JSONValue.parse(Array(run.stdout.utf8))
      #expect(run.status == 1, "\(run.stdout) \(run.stderr)")
      #expect(doc["error"] == .string("file") && doc["ok"] == .bool(false), "\(run.stdout)")
      #expect(doc["message"] == .string("cannot read the folder \(source)"), "\(run.stdout)")
      let plain = try runCLI(["release-assets", "--out", out, "--profiles", source])
      #expect(plain.status == 1 && plain.stderr.contains("cannot read the folder \(source)"), "\(plain.stderr)")
    }
    #expect(!FileManager.default.fileExists(atPath: out))
    // an --out that is a file
    let folder = try profileFolder(in: dir)
    let asFile = try runCLI(["release-assets", "--out", aFile.path, "--profiles", folder.path, "--json"])
    #expect(asFile.status == 1 && asFile.stdout.contains("\"error\":\"file\""), "\(asFile.stdout)")
    #expect(asFile.stdout.contains("is a file, not a folder"), "\(asFile.stdout)")
    // an existing --out folder that cannot be read (a superuser reads any folder, so the case is skipped then)
    if getuid() != 0 {
      let locked = dir.appendingPathComponent("locked")
      try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: false)
      try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
      defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
      let run = try runCLI(["release-assets", "--out", locked.path, "--profiles", folder.path, "--json"])
      #expect(run.status == 1 && run.stdout.contains("\"error\":\"file\""), "\(run.stdout)")
      #expect(run.stdout.contains("cannot read the folder \(locked.path)"), "\(run.stdout)")
    }
    // --check of a missing folder is the same contract
    let check = try runCLI(["release-assets", "--check", missing, "--json"])
    #expect(check.status == 1 && check.stdout.contains("\"error\":\"file\""), "\(check.stdout)")
  }

  /// The profile folder is read by the rule `--check` uses: a dot-file or a digests file in it is not a profile file.
  @Test func profileFolderSkipsDotFilesAndDigestsFiles() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let folder = try profileFolder(in: dir)
    try Data("junk".utf8).write(to: folder.appendingPathComponent(".junk.json"))
    try Data("junk".utf8).write(to: folder.appendingPathComponent("stale.digests.json"))
    let out = dir.appendingPathComponent("o")
    let run = try runCLI(["release-assets", "--out", out.path, "--profiles", folder.path])
    #expect(run.status == 0, "\(run.stderr)")
    let written = try files(out).keys
    #expect(!written.contains { $0.hasPrefix(".") || $0 == "stale.digests.json" })
    let check = try runCLI(["release-assets", "--check", out.path])
    #expect(check.status == 0, "\(check.stderr)")
  }

  /// A written set passes; a changed file fails with exit 1 and its name, whether or not the hashes follow it.
  @Test func checkPassesAWrittenSetAndFailsAChangedOne() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let out = dir.appendingPathComponent("o")
    #expect(
      try runCLI(["release-assets", "--out", out.path, "--profiles", try profileFolder(in: dir).path]).status == 0)
    let ok = try runCLI(["release-assets", "--check", out.path])
    #expect(ok.status == 0 && ok.stdout.hasPrefix("ok: "), "\(ok.stdout)")
    #expect(
      try runCLI(["release-assets", "--check", out.path, "--json"]).stdout == #"{"ok":true,"problems":[]}"# + "\n")
    var png = try readFileBytes(out.appendingPathComponent("synthetic-seed.coverage.png").path)
    png[png.count - 20] ^= 1
    try Data(png).write(to: out.appendingPathComponent("synthetic-seed.coverage.png"))
    let bad = try runCLI(["release-assets", "--check", out.path])
    #expect(bad.status == 1 && bad.stderr.contains("synthetic-seed.coverage.png: differs"), "\(bad.stderr)")
    let json = try JSONValue.parse(Array(try runCLI(["release-assets", "--check", out.path, "--json"]).stdout.utf8))
    #expect(json["ok"] == .bool(false) && json["problems"]?.arrayValue?.count == 1)
  }

  /// A dot-file such as Finder's `.DS_Store` neither makes a folder non-empty for `--out` nor fails `--check`; it is
  /// never written into the set and never listed.
  @Test func dotFilesAreIgnored() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let out = dir.appendingPathComponent("o")
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    try Data("x".utf8).write(to: out.appendingPathComponent(".DS_Store"))
    let run = try runCLI(["release-assets", "--out", out.path, "--profiles", try profileFolder(in: dir).path])
    #expect(run.status == 0, "\(run.stderr)")
    let check = try runCLI(["release-assets", "--check", out.path])
    #expect(check.status == 0, "\(check.stderr)")
    try Data("y".utf8).write(to: out.appendingPathComponent(".hidden"))
    #expect(try runCLI(["release-assets", "--check", out.path]).status == 0)
    // a visible stray file still fails
    try Data("z".utf8).write(to: out.appendingPathComponent("stray.txt"))
    let stray = try runCLI(["release-assets", "--check", out.path])
    #expect(stray.status == 1 && stray.stderr.contains("stray.txt: not part of the set"), "\(stray.stderr)")
  }

  /// `shasum -a 256 -c SHA256SUMS` in the folder passes: the checksum file needs no Notched to read.
  @Test func shasumAcceptsTheChecksumFile() throws {
    let shasum = "/usr/bin/shasum"
    guard FileManager.default.isExecutableFile(atPath: shasum) else { return }
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let out = dir.appendingPathComponent("o")
    #expect(
      try runCLI(["release-assets", "--out", out.path, "--profiles", try profileFolder(in: dir).path]).status == 0)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: shasum)
    process.arguments = ["-a", "256", "-c", "SHA256SUMS"]
    process.currentDirectoryURL = out
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    #expect(process.terminationStatus == 0, "\(text)")
    #expect(text.split(separator: "\n").filter { $0.hasSuffix(": OK") }.count == 8, "\(text)")
  }
}

/// The commands the README, the install, command line, MCP, check-a-Mac, check-a-profile, checking, contribution, and
/// review guides, the
/// issue forms, and the pull request template show name real
/// subcommands and real flags.
@Suite struct GuideCommandTests {
  private static let texts = [
    "README.md", "docs/checking.md", "docs/contributing-profiles.md", "docs/reviewing-profiles.md",
    "docs/install.md", "docs/cli.md", "docs/mcp.md", "docs/check-a-mac.md", "docs/check-a-profile.md",
    ".github/pull_request_template.md",
    ".github/ISSUE_TEMPLATE/bug_report.yml",
    ".github/ISSUE_TEMPLATE/submit-profile.yml", ".github/ISSUE_TEMPLATE/submit-record.yml",
  ]

  /// The subcommand and flags of one `notched ...` command, up to a pipe or redirect.
  private static func command(_ text: String) -> (sub: String, flags: [String])? {
    let words = text.split(separator: " ").map(String.init)
    guard words.first == "notched" else { return nil }
    let end = words.firstIndex { $0 == "|" || $0 == ">" } ?? words.count
    let used = words[1..<end]
    guard var sub = used.first else { return nil }
    // `notched help SUB` names SUB; a bare `notched help` is the overview and names nothing to check
    if sub == "help" {
      guard let named = used.dropFirst().first, !named.hasPrefix("-") else { return nil }
      sub = named
    }
    return (sub, used.filter { $0.hasPrefix("--") })
  }

  /// The `notched ...` commands of the fenced `sh` blocks and of the inline code spans: subcommand, then flags.
  private static func commands(in text: String) -> [(sub: String, flags: [String])] {
    var found: [(sub: String, flags: [String])] = []
    var fence: String?
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.hasPrefix("```") {
        fence = fence == nil ? String(trimmed.dropFirst(3)) : nil
        continue
      }
      if fence == "sh" {
        if let one = command(trimmed) { found.append(one) }
      } else if fence == nil {
        let parts = line.split(separator: "`", omittingEmptySubsequences: false)
        for span in parts.indices.dropFirst().filter({ $0 % 2 == 1 && $0 < parts.count - 1 }) {
          if let one = command(parts[span].trimmingCharacters(in: .whitespaces)) { found.append(one) }
        }
      }
    }
    return found
  }

  /// The `--flag` words a help text declares: those at the start of an option row in its OPTIONS section, so a flag
  /// named only in prose, wrapped lines included, does not count.
  private static func flags(in help: String) -> Set<String> {
    var set = Set<String>()
    var inOptions = false
    for line in help.split(separator: "\n", omittingEmptySubsequences: false) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.hasSuffix(":") && !line.hasPrefix(" ") {
        inOptions = trimmed == "OPTIONS:"
        continue
      }
      // an option row starts two spaces in; a wrapped description line is indented deeper
      guard inOptions, line.hasPrefix("  -") else { continue }
      let spec = trimmed.split(separator: " ", omittingEmptySubsequences: true)
      for word in spec.prefix(while: { $0.hasPrefix("-") }) {
        let name = word.trimmingCharacters(in: CharacterSet(charactersIn: ","))
        if name.hasPrefix("--") { set.insert(name) }
      }
    }
    return set
  }

  @Test func guideCommandsExist() throws {
    let root = try runCLI(["--help"]).stdout
    let rootFlags = Self.flags(in: root)
    var seen = 0
    for path in Self.texts {
      let text = try String(contentsOf: packageRoot.appendingPathComponent(path), encoding: .utf8)
      for (sub, used) in Self.commands(in: text) {
        seen += 1
        if sub.hasPrefix("--") {
          #expect(rootFlags.contains(sub), "\(path): `notched` has no \(sub)")
          continue
        }
        let listed = root.contains("\n  \(sub) ")
        #expect(listed, "\(path): no subcommand \(sub)")
        guard listed else { continue }
        let help = try runCLI(["help", sub]).stdout
        let known = Self.flags(in: help)
        for flag in used {
          #expect(known.contains(flag), "\(path): `notched \(sub)` has no \(flag)")
        }
      }
    }
    #expect(seen >= 40, "only \(seen) commands found")
  }
}

/// The unknown-id message names the folders searched only when there are some.
@Suite struct UnknownProfileMessageTests {
  @Test func noFolderIsNotNamedAsNoDirectories() throws {
    let none = try runCLI(["compare", "no-such-profile"])
    #expect(none.status == 2 || none.status == 1, "\(none.stderr)")
    #expect(
      none.stderr.contains("no profile file or id no-such-profile among the published profiles"), "\(none.stderr)")
    #expect(!none.stderr.contains("no directories"), "\(none.stderr)")
  }
}

/// `notched check` opens an app, so these cases never reach the launch: help, and a flag refused before the app is
/// looked for.
@Suite struct CheckCommandTests {
  @Test func isListedUnderEverydayWithItsOptions() throws {
    let root = try runCLI(["--help"]).stdout
    let everyday = try #require(root.range(of: "EVERYDAY SUBCOMMANDS:"))
    let design = try #require(root.range(of: "DESIGN SUBCOMMANDS:"))
    let listed = try #require(root.range(of: "\n  check "))
    #expect(everyday.upperBound < listed.lowerBound && listed.upperBound < design.lowerBound)
    let help = try runCLI(["help", "check"]).stdout
    for flag in ["--profile", "--profiles", "--checks", "--style"] { #expect(help.contains(flag), "\(flag)") }
    #expect(help.contains("NotchFit.app") && help.contains("never changes a profile"))
  }

  #if os(macOS)
    @Test func aStyleThatIsNeitherCrispNorGlowIsRefusedBeforeAnythingIsOpened() throws {
      let r = try runCLI(["check", "--style", "soft"])
      #expect(r.status == 2)
      #expect(r.stderr.contains("--style is soft; use crisp or glow"))
      let j = try JSONValue.parse(try runCLI(["check", "--style", "soft", "--json"]).stdout)
      #expect(j["error"] == .string("usage"))
    }

    @Test func anUnknownOptionIsAUsageError() throws {
      #expect(try runCLI(["check", "--nope"]).status == 2)
    }
  #endif
}
