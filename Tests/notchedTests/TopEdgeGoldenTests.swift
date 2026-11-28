// Golden files for the command line's output on top-edge profiles: the bytes `design`, `export`, `show` and
// `validate-shape` print for the synthetic seed vector and for the bundled hand-fit profile. They pin what existed
// before interior contours were handled, so a change for interior contours cannot move a top-edge result. Regenerate
// with NOTCHED_WRITE_GOLDEN=1, and review the diff of Golden/ line by line.
import Foundation
import NotchedCore
import Testing

private final class Marker {}

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
private let goldenDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(
  "Golden")

private func goldenBinary() throws -> URL {
  #if os(macOS)
    let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    let products = Bundle.main.bundleURL
  #endif
  let url = products.appendingPathComponent("notched")
  try #require(FileManager.default.isExecutableFile(atPath: url.path), "no notched at \(url.path)")
  return url
}

/// The raw standard output bytes and the exit status of one run.
private func goldenRun(_ arguments: [String]) throws -> (status: Int32, stdout: Data) {
  let process = Process()
  process.executableURL = try goldenBinary()
  process.arguments = arguments
  process.currentDirectoryURL = root
  let out = Pipe()
  process.standardOutput = out
  process.standardError = Pipe()
  try process.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, data)
}

private let seed = "vectors/profile-synthetic-seed.json"
private let handFit = "Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json"
private let picture = "vectors/shape-outline-synthetic.png"

private struct Case: Sendable {
  let name: String
  let profile: String
  /// Arguments after the profile; `{svg}` stands for a scratch file the run writes or reads.
  let arguments: [String]
  var command: String { arguments[0] }
}

/// The cases for one profile: its tag names the golden files.
private func cases(tag: String, profile: String) -> [Case] {
  func make(_ name: String, _ command: String, _ rest: [String]) -> Case {
    Case(name: "\(tag)-\(name)", profile: profile, arguments: [command] + rest)
  }
  var all: [Case] = [
    make("design", "design", []),
    make("design-json", "design", ["--json"]),
    make(
      "design-json-all", "design",
      ["--json", "--fit", "--offsets=-4,8", "--ring", "2,6", "--disc", "1512,74,10"]),
    make("design-fit", "design", ["--fit"]),
    make("design-clearance-0", "design", ["--json", "--clearance", "0"]),
    make("design-clearance-16", "design", ["--json", "--clearance", "16"]),
    make("design-svg", "design", ["--fit", "--svg", "{svg}"]),
    make("export-coverage", "export", ["--format", "coverage"]),
    make("export-coverage-mode", "export", ["--format", "coverage", "--mode", "1512x982"]),
    make("export-rows", "export", ["--format", "rows"]),
    make("export-svg", "export", ["--format", "svg"]),
    make("export-svg-path", "export", ["--format", "svg-path"]),
    make("export-points", "export", ["--format", "points"]),
    make("export-svg-path-offset", "export", ["--format", "svg-path", "--offset=8", "--json"]),
    make("show-json", "show", ["--json"]),
    make("validate-shape", "validate-shape", ["--shape", "{svg}", "--tolerance", "0.5", "--json"]),
  ]
  #if os(macOS)
    if tag == "seed" {
      all.append(make("validate-shape-image", "validate-shape", ["--image", picture, "--ink", "000000", "--json"]))
    }
  #endif
  return all
}

private let allCases = cases(tag: "seed", profile: seed) + cases(tag: "hand-fit", profile: handFit)

private func scrub(_ data: Data) -> Data {
  Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: Notched.version, with: "<version>").utf8)
}

@Suite struct TopEdgeGoldenTests {
  @Test(arguments: allCases.map(\.name))
  func outputMatchesTheGoldenFile(_ name: String) throws {
    let c = try #require(allCases.first { $0.name == name })
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-golden-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let svg = dir.appendingPathComponent("shape.svg").path
    func args(_ rest: [String]) -> [String] { rest.map { $0 == "{svg}" ? svg : $0 } }
    if c.arguments.contains("{svg}"), c.command == "validate-shape" {
      let shape = try goldenRun(["export", c.profile, "--format", "svg-path", "--out", svg])
      #expect(shape.status == 0)
    }
    let first = try goldenRun([c.command, c.profile] + args(Array(c.arguments.dropFirst())))
    let svgBytes =
      c.command == "design" && c.arguments.contains("{svg}") ? try Data(contentsOf: URL(fileURLWithPath: svg)) : nil
    var bytes = scrub(first.stdout)
    if let svgBytes { bytes += scrub(svgBytes) }
    #expect(first.status == 0)
    let file = goldenDirectory.appendingPathComponent("\(c.name).out")
    if ProcessInfo.processInfo.environment["NOTCHED_WRITE_GOLDEN"] == "1" {
      try FileManager.default.createDirectory(at: goldenDirectory, withIntermediateDirectories: true)
      try bytes.write(to: file)
      return
    }
    let expected = try Data(contentsOf: file)
    #expect(bytes == expected, "\(c.name): output differs from \(file.lastPathComponent)")
  }

  @Test func theCasesRunTwiceToTheSameBytes() throws {
    for c in allCases where c.arguments.contains("{svg}") == false && c.command != "validate-shape" {
      let a = try goldenRun([c.command, c.profile] + Array(c.arguments.dropFirst()))
      let b = try goldenRun([c.command, c.profile] + Array(c.arguments.dropFirst()))
      #expect(a.stdout == b.stdout, "\(c.name)")
    }
  }
}
