import Foundation
import NotchedCore
import NotchedProfiles
import NotchedTools
import Testing

private let nativeRecordPath = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-native.json"
)
.path
private let scaledRecordPath = packageRoot.appendingPathComponent(
  "vectors/reported-geometry-1/record-synthetic-scaled.json"
)
.path

private func source(_ id: String) -> ModelCatalogue.Source {
  ModelCatalogue.Source(
    id: id, publisher: "P", title: "T", dated: "2026", read: "2026-11-25", supports: "test",
    url: "https://example.org/\(id)")
}

/// A catalogue of test models: `Test1,1` with the seed vector's panel (3024 x 1964) and expected kind `hole`, `Test2,1`
/// with a panel the seed does not have, `Test3,1` with no panel.
private func testCatalogue(expected: CutoutKind = .hole) -> ModelCatalogue {
  ModelCatalogue(
    sources: [source("s1")],
    models: [
      ModelCatalogue.Model(
        modelIdentifier: "Test1,1", name: "One", identifierSources: ["s1"],
        panel: .init(width: 3024, height: 1964, sources: ["s1"]),
        expectedCutout: .init(kind: expected, sources: ["s1"])),
      ModelCatalogue.Model(
        modelIdentifier: "Test2,1", name: "Two", identifierSources: ["s1"],
        panel: .init(width: 1000, height: 700, sources: ["s1"])),
      ModelCatalogue.Model(modelIdentifier: "Test3,1", name: "Three | pipe", identifierSources: ["s1"]),
    ])
}

private func coverage(
  _ catalogue: ModelCatalogue, profiles: [Profile] = [], records: [ReportedGeometry] = []
) -> ModelCoverage {
  ModelCoverage(catalogue: catalogue, catalogueDigest: "sha256:test", profiles: profiles, records: records)
}

private func seed() throws -> Profile { try loadProfile(atPath: seedVector) }

/// The synthetic seed promoted to `status` with the fields that status needs, sealed again. For tests only.
private func promoted(_ p: Profile, to status: ProfileStatus, id: String, date: String = "2026-11-04") throws -> Profile
{
  var p = p
  p.id = id
  p.status = status
  p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
  p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: date, contributor: "test")]
  p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  return try p.sealed()
}

private func rekeyed(_ p: Profile, model: String, width: Int? = nil, height: Int? = nil, id: String) throws -> Profile {
  var p = p
  p.id = id
  p.key.modelIdentifier = model
  if let width { p.key.panelWidth = width }
  if let height { p.key.panelHeight = height }
  return try p.sealed()
}

private func record(_ path: String = nativeRecordPath, build: String? = nil) throws -> ReportedGeometry {
  let loaded = try loadReportedGeometry(atPath: path)
  guard let build else { return loaded }
  var inputs = loaded.inputs
  inputs.osBuild = build
  return try ReportedGeometry(inputs)
}

@Suite struct ModelCoverageTests {
  /// The seed has no `cutout` block, so it reads as a notch whatever the catalogue expects: the expected kind is shown
  /// beside it and never becomes the profile's kind.
  @Test func expectedNeverBecomesTheProfileKind() throws {
    let plain = try seed()
    #expect(plain.cutout == nil)
    let c = coverage(testCatalogue(expected: .hole), profiles: [plain])
    let row = try #require(c.rows.first)
    #expect(row.model.expectedCutout?.kind == .hole)
    #expect(row.profile?.kind == .notch)
    let none = coverage(testCatalogue(expected: .noCutout), profiles: [plain])
    #expect(none.rows[0].profile?.kind == .notch)
  }

  /// With a seed and a measured profile for one model, the row shows the measured one, with its scope, and both counted.
  @Test func bestStatusAndScope() throws {
    let base = try seed()
    #expect(base.scope == .model)
    let measured = try promoted(base, to: .measured, id: "test-measured")
    var onOneUnit = base
    onOneUnit.scope = .device
    let device = try promoted(onOneUnit, to: .measured, id: "test-device", date: "2026-11-03")
    let c = coverage(testCatalogue(), profiles: [base, measured])
    let best = try #require(c.rows[0].profile)
    #expect(best.id == "test-measured" && best.status == .measured && best.count == 2)
    #expect(best.digest == measured.digest && best.scope == .model)
    // equally trusted: the most recently measured wins, whatever the order, with its own scope
    #expect(coverage(testCatalogue(), profiles: [device, measured]).rows[0].profile?.id == "test-measured")
    #expect(coverage(testCatalogue(), profiles: [measured, device]).rows[0].profile?.id == "test-measured")
    let onlyDevice = try #require(coverage(testCatalogue(), profiles: [base, device]).rows[0].profile)
    #expect(onlyDevice.id == "test-device" && onlyDevice.scope == .device && onlyDevice.count == 2)
    // a row with no profile has none
    #expect(c.rows[1].profile == nil && c.rows[2].profile == nil)
  }

  /// Three files of two builds and two modes, one of them a copy of another: 3 records is wrong, the copy counts once.
  @Test func recordsCountBuildsAndModes() throws {
    let native = try record()
    let scaled = try record(scaledRecordPath)
    let otherBuild = try record(build: "0B1")
    let copy = try record()
    let c = coverage(testCatalogue(), records: [native, scaled, otherBuild, copy])
    let counts = c.rows[0].records
    #expect(counts.records == 3, "native, scaled, and the other build; the copy counts once")
    #expect(counts.osBuilds == 2)
    #expect(counts.modes == 2, "native and scaled; the other build repeats the native mode")
    #expect(c.recordCount == 4)
    #expect(c.rows[1].records.records == 0 && c.rows[1].records.osBuilds == 0 && c.rows[1].records.modes == 0)
  }

  /// A profile or record of a model the catalogue lacks, or of another panel than the catalogue's, is listed apart and
  /// never counted in a row.
  @Test func unmatchedInputsAreListedApart() throws {
    let base = try seed()
    let unknown = try rekeyed(base, model: "Test9,9", id: "test-unknown")
    let otherPanel = try rekeyed(base, model: "Test2,1", id: "test-other-panel")
    let free = try rekeyed(base, model: "Test3,1", width: 1234, height: 567, id: "test-free-panel")
    let c = coverage(testCatalogue(), profiles: [unknown, otherPanel, free])
    #expect(c.uncatalogued.map(\.modelIdentifier) == ["Test2,1", "Test9,9"])
    #expect(c.uncatalogued.map(\.reason) == [.panelDiffers, .notInTheCatalogue])
    #expect(c.uncatalogued[0].profile?.id == "test-other-panel")
    #expect(c.rows[0].profile == nil && c.rows[1].profile == nil)
    // a catalogued model with no panel takes any panel size
    #expect(c.rows[2].profile?.id == "test-free-panel")
    // records follow the same rule
    var inputs = try record().inputs
    inputs.key.modelIdentifier = "Test2,1"
    let other = try ReportedGeometry(inputs)
    let r = coverage(testCatalogue(), records: [other])
    #expect(r.rows[1].records.records == 0)
    #expect(r.uncatalogued.map(\.modelIdentifier) == ["Test2,1"] && r.uncatalogued[0].records.records == 1)
  }

  @Test func uncataloguedAreSortedByIdentifierThenPanel() throws {
    let base = try seed()
    let list = try [
      rekeyed(base, model: "Test9,9", width: 20, height: 5, id: "a"),
      rekeyed(base, model: "Test9,9", width: 10, height: 9, id: "b"),
      rekeyed(base, model: "Test8,8", width: 30, height: 1, id: "c"),
      rekeyed(base, model: "Test9,9", width: 10, height: 2, id: "d"),
    ]
    let u = coverage(testCatalogue(), profiles: list).uncatalogued
    #expect(
      u.map { "\($0.modelIdentifier) \($0.panelWidth)x\($0.panelHeight)" } == [
        "Test8,8 30x1", "Test9,9 10x2", "Test9,9 10x9", "Test9,9 20x5",
      ])
  }

  // MARK: the committed document

  /// `docs/coverage.md` is what the published catalogue, the published profiles, and the records folder give.
  @Test func committedCoverageIsGenerated() throws {
    let generated = try Operations.modelCoverage(
      catalogue: nil, profileDirectories: [], recordDirectories: [packageRoot.appendingPathComponent("records").path]
    ).markdown
    let committed = try String(contentsOf: packageRoot.appendingPathComponent("docs/coverage.md"), encoding: .utf8)
    #expect(
      generated == committed,
      "docs/coverage.md differs: run `notched coverage --markdown --records records > docs/coverage.md` at the repository root"
    )
  }

  @Test func coverageIsDeterministic() throws {
    let records = [packageRoot.appendingPathComponent("vectors/reported-geometry-1").path]
    func run() throws -> (String, [UInt8]) {
      let c = try Operations.modelCoverage(catalogue: nil, profileDirectories: [], recordDirectories: records)
      return (c.markdown, try c.json.canonicalCompact())
    }
    let (m1, j1) = try run()
    let (m2, j2) = try run()
    #expect(m1 == m2 && j1 == j2)
    for text in [m1, String(decoding: j1, as: UTF8.self)] {
      #expect(!text.contains(packageRoot.path) && !text.contains("/Users/") && !text.contains("/tmp"))
    }
    #expect(m1.hasSuffix("\n") && !m1.hasSuffix("\n\n") && !m1.contains("\r"))
  }

  // MARK: Markdown and JSON are one computation

  /// The cells of the Markdown rows equal the values of the JSON rows.
  @Test func markdownAndJSONAgree() throws {
    let base = try seed()
    let measured = try promoted(base, to: .measured, id: "test-measured")
    let unknown = try rekeyed(base, model: "Test9,9", id: "test-unknown")
    let c = coverage(
      testCatalogue(), profiles: [base, measured, unknown], records: [try record(), try record(scaledRecordPath)])
    let json = c.json
    let lines = c.markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    func cells(_ line: String) -> [String] {
      line.dropFirst(2).dropLast(2).components(separatedBy: " | ")
    }
    let header = try #require(lines.firstIndex { $0.hasPrefix("| Model |") })
    let rows = lines[(header + 2)...].prefix { $0.hasPrefix("| ") }.map(cells)
    let models = try #require(json["models"]?.arrayValue)
    #expect(rows.count == models.count && rows.count == 3)
    for (row, model) in zip(rows, models) {
      let profile = model["profile"]
      #expect(row[0].replacingOccurrences(of: "\\|", with: "|") == model["name"]?.stringValue)
      #expect(row[1] == "`\(model["modelIdentifier"]?.stringValue ?? "")`")
      let panel = model["panel"].flatMap { $0.isNull ? nil : $0 }
      #expect(
        row[2] == (panel.map { "\($0["width"]?.intValue ?? 0) × \($0["height"]?.intValue ?? 0)" } ?? "not sourced"))
      #expect(row[3] == (model["expectedCutout"]?["kind"]?.stringValue ?? "not sourced"))
      #expect(row[4] == String(model["records"]?["records"]?.intValue ?? -1))
      #expect(row[5] == String(model["records"]?["osBuilds"]?.intValue ?? -1))
      #expect(row[6] == String(model["records"]?["modes"]?.intValue ?? -1))
      if let profile, !profile.isNull {
        #expect(row[7] == "`\(profile["id"]?.stringValue ?? "")` (\(profile["status"]?.stringValue ?? ""))")
        #expect(row[8] == profile["scope"]?.stringValue && row[9] == profile["kind"]?.stringValue)
      } else {
        #expect(row[7] == "none" && row[8] == "-" && row[9] == "-")
      }
    }
    #expect(models[0]["profile"]?["status"]?.stringValue == "measured")
    #expect(models[0]["records"]?["modes"]?.intValue == 2)
    let uncatalogued = try #require(json["uncatalogued"]?.arrayValue)
    #expect(uncatalogued.count == 1 && c.markdown.contains("| `Test9,9` | 3024 × 1964 | not in the catalogue |"))
    #expect(uncatalogued[0]["reason"]?.stringValue == "not in the catalogue")
    #expect(json["inputs"]?["profiles"]?.intValue == 3 && json["inputs"]?["records"]?.intValue == 2)
    #expect(json["note"]?.stringValue == ModelCoverage.note)
  }

  /// Absent catalogue values are `null` in the JSON and `not sourced` in the Markdown, and a pipe in a name is escaped.
  @Test func absentValuesAreShownAsAbsent() throws {
    let c = coverage(testCatalogue())
    let row = try #require(c.json["models"]?.arrayValue?[2])
    #expect(row["panel"] == .null && row["expectedCutout"] == .null && row["profile"] == .null)
    #expect(
      c.markdown.contains("| Three \\| pipe | `Test3,1` | not sourced | not sourced | 0 | 0 | 0 | none | - | - |"))
    #expect(c.markdown.contains("## Not matching the catalogue\n\nNone.\n"))
  }

  // MARK: strict inputs

  private func folder(_ files: [String: String]) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-cov-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for (name, text) in files { try Data(text.utf8).write(to: dir.appendingPathComponent(name)) }
    return dir
  }

  @Test func anInvalidFileInAFolderIsAnErrorNotASkip() throws {
    let bad = try folder(["bad.json": "{}", "README.md": "not json"])
    defer { try? FileManager.default.removeItem(at: bad) }
    func failure(records: [String] = [], profiles: [String] = [], catalogue: String? = nil) -> NotchedError? {
      do {
        _ = try Operations.modelCoverage(
          catalogue: catalogue, profileDirectories: profiles, recordDirectories: records, publishedProfiles: [])
        return nil
      } catch let e as NotchedError { return e } catch { return NotchedError(.usage, "\(error)") }
    }
    let record = failure(records: [bad.path])
    #expect(record?.code == .file && record?.message.contains("bad.json") == true, "\(String(describing: record))")
    let profile = failure(profiles: [bad.path])
    #expect(profile?.code == .profile && profile?.message.contains("bad.json") == true)
    let catalogue = failure(catalogue: bad.appendingPathComponent("bad.json").path)
    #expect(catalogue?.code == .file && catalogue?.message.contains("bad.json") == true)
    #expect(failure(records: [bad.appendingPathComponent("missing").path])?.code == .file)
    #expect(failure(profiles: [bad.appendingPathComponent("missing").path])?.code == .file)
    // a folder holding only non-JSON files is fine
    let quiet = try folder(["README.md": "text"])
    defer { try? FileManager.default.removeItem(at: quiet) }
    #expect(failure(records: [quiet.path], profiles: [quiet.path]) == nil)
  }

  @Test func profilesInAFolderJoinThePublishedOnesOnce() throws {
    let published = try seed()
    let dir = try folder([:])
    defer { try? FileManager.default.removeItem(at: dir) }
    try Data(try published.fileBytes()).write(to: dir.appendingPathComponent("seed.json"))
    let c = try Operations.modelCoverage(
      catalogue: nil, profileDirectories: [dir.path], recordDirectories: [], publishedProfiles: [published])
    #expect(c.profileCount == 1, "the folder's copy and the published profile are one")
    let other = try promoted(published, to: .measured, id: "test-measured")
    let two = try Operations.modelCoverage(
      catalogue: nil, profileDirectories: [dir.path], recordDirectories: [], publishedProfiles: [published, other])
    #expect(two.profileCount == 2)
  }
}
