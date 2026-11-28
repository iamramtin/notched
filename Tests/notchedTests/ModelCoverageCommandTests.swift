import Foundation
import NotchedCore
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
private let catalogueFile = packageRoot.appendingPathComponent("Sources/NotchedProfiles/Catalogue/models.json").path

private func run(_ arguments: [String], in directory: URL? = nil) throws -> (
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

private func scratch(_ files: [String: String] = [:]) throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-cov-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  for (name, text) in files { try Data(text.utf8).write(to: dir.appendingPathComponent(name)) }
  return dir
}

@Suite struct ModelCoverageCommandTests {
  /// The committed table is what the command prints from the repository root.
  @Test func committedCoverageIsGenerated() throws {
    let r = try run(["coverage", "--markdown", "--records", "records"], in: packageRoot)
    #expect(r.status == 0, "\(r.stderr)")
    let committed = try String(contentsOf: packageRoot.appendingPathComponent("docs/coverage.md"), encoding: .utf8)
    #expect(
      r.stdout == committed,
      "docs/coverage.md differs: run `notched coverage --markdown --records records > docs/coverage.md` at the repository root"
    )
  }

  /// Two runs of each format are the same bytes, and nothing of the machine, the directory, or the run is in them.
  @Test func coverageIsDeterministic() throws {
    for format in ["--markdown", "--json"] {
      let first = try run(["coverage", format, "--records", "records"], in: packageRoot)
      let second = try run(["coverage", format, "--records", "records"], in: packageRoot)
      #expect(first.status == 0 && first.stdout == second.stdout && !first.stdout.isEmpty, "\(format) \(first.stderr)")
      for forbidden in [packageRoot.path, "/Users/", "/tmp", "/private"] {
        #expect(!first.stdout.contains(forbidden), "\(format) names \(forbidden)")
      }
    }
    let elsewhere = try scratch()
    defer { try? FileManager.default.removeItem(at: elsewhere) }
    let root = try run(["coverage", "--json"], in: packageRoot)
    let other = try run(["coverage", "--json"], in: elsewhere)
    #expect(root.stdout == other.stdout, "the working directory changes the output")
  }

  /// The JSON has a row for every catalogue model and says where its numbers come from.
  @Test func jsonCarriesTheRowsAndTheNote() throws {
    let r = try run(["coverage", "--json", "--records", "records"], in: packageRoot)
    let doc = try JSONValue.parse(r.stdout)
    #expect(doc["ok"] == .bool(true) && doc["models"]?.arrayValue?.count == 21)
    #expect(doc["catalogue"]?["models"]?.intValue == 21)
    #expect(doc["catalogue"]?["digest"]?.stringValue?.hasPrefix("sha256:") == true)
    #expect(doc["note"]?.stringValue == ModelCoverage.note)
    let committed = try Data(contentsOf: URL(fileURLWithPath: catalogueFile))
    #expect(doc["catalogue"]?["digest"]?.stringValue == SHA256.hash([UInt8](committed)).prefixed)
  }

  @Test func coverageArgumentsAndFailures() throws {
    func failure(_ arguments: [String]) throws -> (status: Int32, code: String?, message: String) {
      let r = try run(arguments + ["--json"], in: packageRoot)
      let doc = try? JSONValue.parse(r.stdout)
      return (r.status, doc?["error"]?.stringValue, doc?["message"]?.stringValue ?? r.stdout + r.stderr)
    }
    let neither = try run(["coverage"], in: packageRoot)
    #expect(neither.status == 2 && neither.stdout.isEmpty && neither.stderr.contains("exactly one of"))
    let both = try failure(["coverage", "--markdown"])
    #expect(both.status == 2 && both.code == "usage")
    let positional = try failure(["coverage", "profile.json", "--markdown"])
    #expect(positional.status == 2 && positional.code == "usage")
    #expect(positional.message.contains("export PROFILE --format coverage"), "\(positional.message)")

    let bad = try scratch(["bad.json": "{}", "README.md": "text"])
    defer { try? FileManager.default.removeItem(at: bad) }
    let record = try failure(["coverage", "--records", bad.path])
    #expect(record.status == 1 && record.code == "file" && record.message.contains("bad.json"), "\(record.message)")
    let profile = try failure(["coverage", "--profiles", bad.path])
    #expect(
      profile.status == 1 && profile.code == "profile" && profile.message.contains("bad.json"), "\(profile.message)")
    let catalogue = try failure(["coverage", "--catalogue", bad.appendingPathComponent("bad.json").path])
    #expect(catalogue.status == 1 && catalogue.code == "file" && catalogue.message.contains("bad.json"))
    let missing = try failure(["coverage", "--records", bad.appendingPathComponent("missing").path])
    #expect(missing.status == 1 && missing.code == "file")
  }

  /// `--profiles` adds a profile to the published ones, and a record folder is counted.
  @Test func profilesAndRecordsFromFoldersAreCounted() throws {
    let records = packageRoot.appendingPathComponent("vectors/reported-geometry-1").path
    let r = try run(["coverage", "--json", "--records", records], in: packageRoot)
    let doc = try JSONValue.parse(r.stdout)
    #expect(doc["inputs"]?["records"]?.intValue == 2, "\(r.stdout)")
    // the synthetic records are for a model the catalogue lacks: listed apart
    let apart = try #require(doc["uncatalogued"]?.arrayValue)
    #expect(apart.count == 1 && apart[0]["modelIdentifier"]?.stringValue == "Test1,1")
    #expect(apart[0]["records"]?["records"]?.intValue == 2 && apart[0]["records"]?["modes"]?.intValue == 2)
    #expect(apart[0]["reason"]?.stringValue == "not in the catalogue")
  }

  @Test func validateAcceptsTheCatalogue() throws {
    let r = try run(["validate", catalogueFile])
    #expect(r.status == 0 && r.stdout == "\(catalogueFile): valid catalogue, 21 models\n", "\(r.stdout)\(r.stderr)")
    let j = try run(["validate", "--json", catalogueFile])
    let doc = try JSONValue.parse(j.stdout)
    #expect(doc["ok"] == .bool(true) && doc["files"]?[0]?["schema"]?.stringValue == "model-catalogue/1")
    let compact = try scratch()
    defer { try? FileManager.default.removeItem(at: compact) }
    let catalogue = try loadModelCatalogue(atPath: catalogueFile)
    let file = compact.appendingPathComponent("compact.json")
    try Data(try catalogue.json.canonicalCompact()).write(to: file)
    let bad = try run(["validate", file.path])
    #expect(bad.status == 1 && bad.stdout.contains("not-canonical"), "\(bad.stdout)")
  }
}
