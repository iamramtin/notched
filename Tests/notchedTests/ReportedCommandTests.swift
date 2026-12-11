import Foundation
import NotchedCore
import NotchedTestSupport
import Testing

private final class Marker {}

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

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
private let seedVector = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path
private let noneVector = packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-none.json").path
private let nativeRecord = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-native.json"
)
.path
private let scaledRecord = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-scaled.json"
)
.path

private func run(_ arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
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
  return (process.terminationStatus, String(decoding: data, as: UTF8.self), String(decoding: errData, as: UTF8.self))
}

private func scratch() throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-reported-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  return dir
}

@Suite struct ReportedCommandTests {
  // MARK: compare

  @Test func compareTheSeedWithTheNativeRecord() throws {
    let r = try run(["compare", seedVector, "--record", nativeRecord])
    #expect(r.status == 0, "\(r.stderr)")
    #expect(r.stdout.hasPrefix("profile synthetic-seed (seed, not authoritative) against record reported-Test1,1-"))
    #expect(r.stdout.contains("left +0.000, top +0.000, right +0.000, bottom +0.000, width +0.000, height +0.000"))
    #expect(r.stdout.hasSuffix(ReportedComparison.note + "\n"))
    let j = try run(["compare", seedVector, "--record", nativeRecord, "--json"])
    #expect(j.status == 0)
    let doc = try JSONValue.parse(j.stdout)
    #expect(doc["ok"] == .bool(true) && doc["difference"]?["left"]?.doubleValue == 0)
  }

  /// A record 50 px from the profile still exits 0: the command reports a figure, never a verdict.
  @Test func aLargeDifferenceStillExitsZero() throws {
    var inputs = syntheticReportedInputsForCLI()
    inputs.shift = 25
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("shifted.json")
    try Data(try inputs.recordJSONBytes()).write(to: file)
    let r = try run(["compare", seedVector, "--record", file.path, "--json"])
    #expect(r.status == 0, "\(r.stdout)\(r.stderr)")
    let doc = try JSONValue.parse(r.stdout)
    #expect(doc["difference"]?["left"]?.doubleValue == -50 && doc["difference"]?["right"]?.doubleValue == -50)
    for word in ["within", "pass", "fail", "tolerance"] { #expect(!r.stdout.contains("\"\(word)\"")) }
  }

  @Test func compareRefusesWhatItCannotCompare() throws {
    // an invalid record: exit 1, code file, the problems listed
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let bad = dir.appendingPathComponent("bad.json")
    var doc = try JSONValue.parse(try String(contentsOfFile: nativeRecord, encoding: .utf8))
    doc = edited(doc, ["cutoutRectangle", "y"], to: .number(3))
    try Data(try doc.canonicalPretty()).write(to: bad)
    let invalid = try run(["compare", seedVector, "--record", bad.path, "--json"])
    #expect(invalid.status == 1)
    let e = try JSONValue.parse(invalid.stdout)
    #expect(e["error"] == .string("file") && e["message"]?.stringValue?.contains("rectangle-mismatch") == true)
    // a profile of kind none is refused by validation: exit 1, code profile
    let none = try run(["compare", noneVector, "--record", nativeRecord, "--json"])
    let noneDoc = try JSONValue.parse(none.stdout)
    #expect(none.status == 1 && noneDoc["error"] == .string("profile"))
    // a record for another panel: exit 2, code usage, both keys named
    let other = dir.appendingPathComponent("other.json")
    var inputs = syntheticReportedInputsForCLI()
    inputs.product = 41228
    try Data(try inputs.recordJSONBytes()).write(to: other)
    let mismatch = try run(["compare", seedVector, "--record", other.path, "--json"])
    #expect(mismatch.status == 2)
    let m = try JSONValue.parse(mismatch.stdout)
    #expect(m["error"] == .string("usage"))
    #expect(
      m["message"]?.stringValue?.contains("41227") == true && m["message"]?.stringValue?.contains("41228") == true)
    // a record with no notch: exit 1, code display
    var bare = syntheticReportedInputsForCLI()
    bare.notch = false
    let noNotch = dir.appendingPathComponent("bare.json")
    try Data(try bare.recordJSONBytes()).write(to: noNotch)
    let display = try run(["compare", seedVector, "--record", noNotch.path, "--json"])
    let displayDoc = try JSONValue.parse(display.stdout)
    #expect(display.status == 1 && displayDoc["error"] == .string("display"))
    // an unreadable record
    #expect(try run(["compare", seedVector, "--record", dir.appendingPathComponent("none.json").path]).status == 1)
    // no argument: this display's best profile; the exit status depends on the Mac, but never a missing argument
    let noArgument = try run(["compare", "--record", noNotch.path])
    #expect(!noArgument.stderr.contains("Missing expected argument"), "\(noArgument.stderr)")
  }

  // MARK: validate

  @Test func validateAcceptsRecords() throws {
    let r = try run(["validate", nativeRecord, scaledRecord])
    #expect(r.status == 0, "\(r.stdout)\(r.stderr)")
    #expect(r.stdout.contains("valid record, reported-Test1,1-3024x1964-0A0-3024x1964-1512x982-60hz"))
    let j = try JSONValue.parse(try run(["validate", nativeRecord, seedVector, "--json"]).stdout)
    #expect(j["ok"] == .bool(true) && j["files"]?.arrayValue?.count == 2)
    #expect(j["files"]?[0]?["schema"] == .string("reported-geometry/1"))
    #expect(j["files"]?[1]?["status"] == .string("seed"), "a profile still validates as one")
  }

  @Test func validateRefusesATamperedRecord() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("tampered.json")
    let doc = edited(
      try JSONValue.parse(try String(contentsOfFile: nativeRecord, encoding: .utf8)), ["id"], to: .string("reported-x"))
    try Data(try doc.canonicalPretty()).write(to: file)
    let r = try run(["validate", file.path])
    #expect(r.status == 1)
    #expect(
      r.stdout.contains("invalid record") && r.stdout.contains("id-mismatch") && r.stdout.contains("digest-mismatch"))
  }

  // MARK: report

  @Test(.enabled(if: !hasActiveBuiltInDisplay, "without a built-in display the command is a display error"))
  func reportWithoutABuiltInDisplayIsADisplayError() throws {
    let r = try run(["report", "--json"])
    #expect(r.status == 1)
    #expect(try JSONValue.parse(r.stdout)["error"] == .string("display"))
  }

  @Test(.enabled(if: hasActiveBuiltInDisplay, "needs an active built-in display"))
  func reportIsDeterministicAndPrivate() throws {
    let text = try run(["report"])
    #expect(text.status == 0, "\(text.stderr)")
    #expect(text.stdout.hasSuffix("reported geometry: what macOS says, never the real outline\n"))
    let a = try run(["report", "--json"])
    let b = try run(["report", "--json"])
    #expect(a.status == 0 && a.stdout == b.stdout, "two reads, one document")
    let doc = try JSONValue.parse(a.stdout)
    #expect(doc["ok"] == .bool(true))
    let record = try ReportedGeometry.decode(try #require(doc["record"]))
    #expect(validateReportedGeometry(try #require(doc["record"])).ok)
    #expect(record.libraryVersion == Notched.version)
    // --out writes the file form; standard output never names the path
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("record.json")
    let out = try run(["report", "--out", file.path])
    let outJSON = try run(["report", "--json", "--out", file.path])
    #expect(out.status == 0 && outJSON.status == 0)
    let written = [UInt8](try Data(contentsOf: file))
    let canonical = try record.fileBytes()
    #expect(written == canonical, "the file is the record's canonical form")
    for output in [text.stdout, a.stdout, out.stdout, outJSON.stdout, String(decoding: written, as: UTF8.self)] {
      #expect(privateFieldsFound(in: output, extra: [file.path, dir.path]) == [])
    }
    #expect(!out.stdout.contains("record.json") && !outJSON.stdout.contains("record.json"))
    // the record this Mac made validates through the command, and compares as figures
    let validated = try run(["validate", file.path])
    #expect(validated.status == 0 && validated.stdout.contains("valid record, \(record.id)"))
    let compared = try run(["compare", seedVector])
    // the synthetic seed is for another panel key unless this Mac is the synthetic one
    #expect(compared.status == 2 || compared.status == 0)
    for output in [compared.stdout, compared.stderr] { #expect(privateFieldsFound(in: output) == []) }
  }

  @Test func compareOutputsAreFreeOfPrivateFields() throws {
    for args in [
      ["compare", seedVector, "--record", nativeRecord], ["compare", seedVector, "--record", scaledRecord, "--json"],
    ] {
      let r = try run(args)
      #expect(r.status == 0)
      #expect(privateFieldsFound(in: r.stdout) == [])
    }
  }
}

/// The synthetic inputs as the CLI tests need them: a record file's bytes from a few knobs.
private struct SyntheticRecord {
  var shift = 0.0
  var product = 41227
  var notch = true

  func recordJSONBytes() throws -> [UInt8] {
    let top = 32.0
    let left = 664 + shift
    let right = 664 - shift
    let inputs = ReportedInputs(
      key: ProfileKey(
        modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: product),
      osVersion: "0.0", osBuild: "0A0", framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
      pointHeight: 982,
      backingScale: 2, refreshRate: 60, screenFrame: Rect(x: 0, y: 0, width: 1512, height: 982),
      visibleFrame: Rect(x: 0, y: 0, width: 1512, height: 982 - top),
      safeAreaInsets: ReportedGeometry.Insets(top: notch ? top : 0, left: 0, bottom: 0, right: 0),
      auxiliaryTopLeftArea: notch ? Rect(x: 0, y: 950, width: left, height: top) : nil,
      auxiliaryTopRightArea: notch ? Rect(x: 1512 - right, y: 950, width: right, height: top) : nil)
    return try ReportedGeometry(inputs, libraryVersion: "0.3.0").fileBytes()
  }
}

private func syntheticReportedInputsForCLI() -> SyntheticRecord { SyntheticRecord() }

private func edited(_ document: JSONValue, _ path: [String], to value: JSONValue?) -> JSONValue {
  guard let head = path.first, var o = document.objectValue else { return value ?? document }
  if path.count == 1 {
    o[head] = value
  } else {
    o[head] = edited(o[head] ?? .null, Array(path.dropFirst()), to: value)
  }
  return .object(o)
}

/// The 0.5 command-line changes: `models` with `coverage` as a hidden alias, `notched mcp`, and grouped help.
@Suite struct CommandLineBatchTests {
  @Test func modelsAndItsHiddenAliasPrintTheSameJSON() throws {
    let models = try run(["models", "--json"])
    let coverage = try run(["coverage", "--json"])
    #expect(models.status == 0 && coverage.status == 0, "\(models.stderr) \(coverage.stderr)")
    #expect(models.stdout == coverage.stdout && !models.stdout.isEmpty)
    let help = try run(["--help"]).stdout
    #expect(help.contains("  models "), "\(help)")
    #expect(!help.contains("  coverage "), "the alias is hidden")
  }

  @Test func theHelpIsInFourGroups() throws {
    let help = try run(["--help"]).stdout
    let order = ["EVERYDAY SUBCOMMANDS:", "DESIGN SUBCOMMANDS:", "MEASURING SUBCOMMANDS:", "MAINTENANCE SUBCOMMANDS:"]
    let positions = order.compactMap { help.range(of: $0)?.lowerBound }
    #expect(positions.count == 4 && positions == positions.sorted(), "\(help)")
    #expect(help.range(of: "  mcp ") != nil, "mcp is listed")
  }

  @Test func notchedMcpAnswersAnInitializeRequest() throws {
    let process = Process()
    process.executableURL = try binary()
    process.arguments = ["mcp"]
    let input = Pipe()
    let out = Pipe()
    process.standardInput = input
    process.standardOutput = out
    try process.run()
    input.fileHandleForWriting.write(
      Data(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#.utf8 + [0x0a]))
    try input.fileHandleForWriting.close()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let doc = try JSONValue.parse(Array(data))
    #expect(process.terminationStatus == 0)
    #expect(doc["result"]?["serverInfo"]?["name"] != nil, "\(String(decoding: data, as: UTF8.self))")
  }

  @Test func theErrorCodesAreTheFourInUse() {
    #expect(ErrorCode.allCases.map(\.rawValue) == ["display", "profile", "file", "usage"])
  }
}

/// `--no-open` only qualifies `--contribute`.
@Suite struct ReportContributeFlagTests {
  @Test func noOpenWithoutContributeIsAUsageError() throws {
    let r = try run(["report", "--no-open"])
    #expect(r.status == 2 && r.stderr.contains("--no-open goes with --contribute"), "\(r.stderr)")
  }
}

/// `notched doctor` on a record file, so it runs on any platform: the report, `--json`, and the distinct exit status
/// when no profile matches.
@Suite struct DoctorCommandTests {
  private let vectors = packageRoot.appendingPathComponent("vectors").path

  @Test func aMatchingProfileExitsZeroAndSaysWhatItIsGoodFor() throws {
    let r = try run(["doctor", "--record", nativeRecord, "--profiles", vectors])
    #expect(r.status == 0, "\(r.stderr)")
    let lines = r.stdout.split(separator: "\n").map(String.init)
    #expect(lines.count == 4, "\(lines)")
    #expect(lines[0].hasPrefix("This Mac: Test1,1, panel 3024×1964, macOS "), "\(lines[0])")
    #expect(lines[1] == "Profile: synthetic-seed: seed (not authoritative)", "\(lines[1])")
    #expect(lines[2].hasPrefix("Good for: A hand fit or other starting point"), "\(lines[2])")
    #expect(lines[3] == "Next: Measure it properly: docs/measuring.md", "\(lines[3])")
  }

  @Test func noMatchingProfileExitsFourAndStillReports() throws {
    let r = try run(["doctor", "--record", nativeRecord])
    #expect(r.status == 4, "\(r.stderr)")
    #expect(r.stdout.contains("Profile: none published for Test1,1"), "\(r.stdout)")
    #expect(r.stdout.contains("Next: Make a profile: docs/check-a-mac.md"), "\(r.stdout)")
    let j = try run(["doctor", "--record", nativeRecord, "--json"])
    #expect(j.status == 4)
    let doc = try JSONValue.parse(Array(j.stdout.utf8))
    #expect(doc["ok"] == .bool(true) && doc["profile"] == .null && doc["model"] == .string("Test1,1"))
  }

  @Test func theJSONNamesTheProfile() throws {
    let j = try run(["doctor", "--record", nativeRecord, "--profiles", vectors, "--json"])
    #expect(j.status == 0, "\(j.stderr)")
    let doc = try JSONValue.parse(Array(j.stdout.utf8))
    #expect(doc["profile"]?["id"] == .string("synthetic-seed") && doc["profile"]?["status"] == .string("seed"))
    #expect(doc["reportedRectangle"]?["width"] != nil && doc["os"]?["build"] != nil)
  }
}

/// A binary copied away from its resource bundle still finds the published profiles and catalogue.
@Suite struct CopiedBinaryTests {
  @Test func aCopiedBinaryKnowsThePublishedProfilesAndCatalogue() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let copy = dir.appendingPathComponent("notched")
    try FileManager.default.copyItem(at: try binary(), to: copy)
    let process = Process()
    process.executableURL = copy
    process.arguments = ["coverage", "--json"]
    process.currentDirectoryURL = dir
    let out = Pipe()
    process.standardOutput = out
    try process.run()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let text = String(decoding: data, as: UTF8.self)
    #expect(process.terminationStatus == 0, "\(text)")
    #expect(text.contains("Mac17,2-3024x1964-hand-fit-2026-11-07"), "the published profile is counted")
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["notched"])
  }
}
