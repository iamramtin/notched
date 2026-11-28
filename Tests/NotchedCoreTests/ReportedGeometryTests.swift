import Foundation
import NotchedCore
import Testing

private let vectorDir = packageRoot.appendingPathComponent("vectors/reported-geometry-1")
private let writing = ProcessInfo.processInfo.environment["NOTCHED_WRITE_VECTORS"] == "1"

/// The vectors are built with a fixed library version, so a version bump does not change them.
private func vectorRecord(scaled: Bool) throws -> ReportedGeometry {
  try ReportedGeometry(syntheticReportedInputs(scaled: scaled), libraryVersion: "0.3.0")
}

private func problems(_ document: JSONValue) -> [String] { validateReportedGeometry(document).problems }

@Suite struct ReportedGeometryTests {
  /// One panel in two modes gives two valid records with one panel key.
  @Test func twoModesOnePanelKey() throws {
    let native = try ReportedGeometry(syntheticReportedInputs())
    let scaled = try ReportedGeometry(syntheticReportedInputs(scaled: true))
    for r in [native, scaled] {
      let report = validateReportedGeometry(r.json)
      #expect(report.ok, "\(report.problems)")
      #expect(report.record == r)
    }
    #expect(native.key == scaled.key)
    #expect(native.key.panelWidth == 3024 && native.key.panelHeight == 1964)
    #expect(native.id != scaled.id && native.digest != scaled.digest)
    #expect(native.id == "reported-Test1,1-3024x1964-0A0-3024x1964-1512x982-60hz")
    #expect(scaled.id == "reported-Test1,1-3024x1964-0A0-2268x1473-1134x736.5-60hz")
    #expect(native.mode.native && !scaled.mode.native)
    // the notch is the same 368×64 px of the panel in both modes
    #expect(native.cutoutRectangle == Rect(x: 1328, y: 0, width: 368, height: 64))
    #expect(scaled.cutoutRectangle == native.cutoutRectangle)
  }

  /// A record's points are the display's: origin top-left, y down, whatever the display's place among others.
  @Test func pointsAreDisplayRelative() throws {
    var inputs = syntheticReportedInputs()
    let here = try ReportedGeometry(inputs)
    func shifted(_ r: Rect<GlobalPoints>) -> Rect<GlobalPoints> {
      Rect(x: r.x - 1512, y: r.y + 300, width: r.width, height: r.height)
    }
    inputs.screenFrame = shifted(inputs.screenFrame)
    inputs.visibleFrame = shifted(inputs.visibleFrame)
    inputs.auxiliaryTopLeftArea = inputs.auxiliaryTopLeftArea.map(shifted)
    inputs.auxiliaryTopRightArea = inputs.auxiliaryTopRightArea.map(shifted)
    #expect(try ReportedGeometry(inputs) == here, "the arrangement of displays is not in the record")
    #expect(here.visibleFrame == Rect(x: 0, y: 32, width: 1512, height: 950))
    #expect(here.auxiliaryTopLeftArea == Rect(x: 0, y: 0, width: 664, height: 32))
    #expect(here.auxiliaryTopRightArea == Rect(x: 848, y: 0, width: 664, height: 32))
  }

  @Test func sameInputsSameBytes() throws {
    let a = try ReportedGeometry(syntheticReportedInputs(scaled: true))
    let b = try ReportedGeometry(syntheticReportedInputs(scaled: true))
    #expect(try a.fileBytes() == b.fileBytes())
    #expect(try a.json.canonicalCompact() == b.json.canonicalCompact())
    #expect(a.digest == b.digest && a == b)
  }

  /// A Mac without a notch reports no areas: the record is valid, and says so with null.
  @Test func noReportedNotchGivesNullRectangle() throws {
    let r = try ReportedGeometry(syntheticReportedInputs(notch: false))
    #expect(r.cutoutRectangle == nil && r.auxiliaryTopLeftArea == nil && r.auxiliaryTopRightArea == nil)
    #expect(r.json["cutoutRectangle"] == .null)
    #expect(validateReportedGeometry(r.json).ok)
  }

  @Test func aZeroRefreshRateIsNullAndLeavesTheIdSegmentOut() throws {
    var inputs = syntheticReportedInputs()
    inputs.refreshRate = 0
    let r = try ReportedGeometry(inputs)
    #expect(r.mode.refreshRate == nil && r.json["mode"]?["refreshRate"] == .null)
    #expect(r.id == "reported-Test1,1-3024x1964-0A0-3024x1964-1512x982")
    #expect(validateReportedGeometry(r.json).ok)
  }

  /// An external display's inputs make no record: the key's model identifier is for a Mac.
  @Test func inputsThatMakeNoValidRecordAreADisplayError() {
    var inputs = syntheticReportedInputs()
    inputs.key.modelIdentifier = "external"
    do {
      _ = try ReportedGeometry(inputs)
      Issue.record("a record was made")
    } catch let e as NotchedError {
      #expect(e.code == .display, "\(e)")
    } catch { Issue.record("\(error)") }
  }

  @Test func everyLengthIsKeptAtAThousandth() throws {
    var inputs = syntheticReportedInputs()
    inputs.pointHeight = 982.0004
    inputs.backingScale = 2.0004
    let r = try ReportedGeometry(inputs)
    #expect(r.mode.pointHeight == 982 && r.mode.backingScale == 2)
    #expect(try r.fileBytes() == (try ReportedGeometry(syntheticReportedInputs()).fileBytes()))
  }

  // MARK: vectors

  @Test func recordVectorsRoundTrip() throws {
    for (name, scaled) in [("record-synthetic-native.json", false), ("record-synthetic-scaled.json", true)] {
      let r = try vectorRecord(scaled: scaled)
      let url = vectorDir.appendingPathComponent(name)
      if writing {
        try FileManager.default.createDirectory(at: vectorDir, withIntermediateDirectories: true)
        try Data(try r.fileBytes()).write(to: url)
      }
      let stored = [UInt8](try #require(FileManager.default.contents(atPath: url.path), "missing \(name)"))
      let canonical = try r.fileBytes()
      #expect(stored == canonical, "\(name) differs from this implementation")
      let report = validateReportedGeometry(bytes: stored)
      #expect(report.problems == [], "\(name)")
      #expect(report.record == r)
      #expect(try report.record?.fileBytes() == stored, "\(name) re-encodes byte for byte")
      #expect(r.libraryVersion == "0.3.0")
    }
    #expect(
      try vectorRecord(scaled: false).digest == "sha256:\(pinnedDigests.native)"
        && vectorRecord(scaled: true).digest == "sha256:\(pinnedDigests.scaled)")
  }

  /// Records written on real hardware are fixtures, not published records: they pin that a real OS build, refresh
  /// rate, and visible frame pass the schema and survive a decode and encode unchanged.
  @Test func hardwareRecordValidates() throws {
    let readme = try #require(
      Bundle.module.url(forResource: "README", withExtension: "md", subdirectory: "Resources/hardware-records"))
    let folder = readme.deletingLastPathComponent()
    let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
    #expect(urls.map(\.lastPathComponent) == ["reported-Mac15,13-2880x1864-25F84-2880x1864-1440x932-60hz.json"])
    for url in urls {
      let name = url.lastPathComponent
      let stored = [UInt8](try Data(contentsOf: url))
      let report = validateReportedGeometry(bytes: stored)
      #expect(report.problems == [], Comment(rawValue: name))
      let record = try #require(report.record)
      let canonical = try record.fileBytes()
      #expect(canonical == stored, "\(name) re-encodes byte for byte")
      #expect(name == record.id + ".json")
      #expect(record.key.modelIdentifier == "Mac15,13")
      let text = String(decoding: stored, as: UTF8.self)
      for marker in ["/Users/", "/private/", "/var/", "/home/", "~/", "@"] {
        #expect(!text.contains(marker), "\(name) holds \(marker)")
      }
    }
  }

  @Test func everyVectorRecordValidates() throws {
    let names = try FileManager.default.contentsOfDirectory(atPath: vectorDir.path).filter { $0.hasSuffix(".json") }
    #expect(names.sorted() == ["record-synthetic-native.json", "record-synthetic-scaled.json"])
    for name in names {
      let report = validateReportedGeometry(
        bytes: [UInt8](try Data(contentsOf: vectorDir.appendingPathComponent(name))))
      #expect(report.problems == [], Comment(rawValue: name))
    }
  }

  // MARK: schema

  @Test func schemaRefusesMalformedRecords() throws {
    let good = try vectorRecord(scaled: true).json
    #expect(problems(good) == [])
    let cases: [(String, JSONValue)] = [
      ("an extra field", edited(good, ["host"], to: .string("x"))),
      ("an extra field in the key", edited(good, ["key", "serial"], to: .integer(1))),
      ("a missing field", edited(good, ["frame"], to: nil)),
      ("a missing key field", edited(good, ["mode", "native"], to: nil)),
      ("a wrong schema", edited(good, ["schema"], to: .string("reported-geometry/2"))),
      ("a zero refresh rate", edited(good, ["mode", "refreshRate"], to: .number(0))),
      ("a bad build", edited(good, ["os", "build"], to: .string("25b78"))),
      ("a bad version", edited(good, ["os", "version"], to: .string("26"))),
      ("a bad digest", edited(good, ["digest"], to: .string("sha256:abc"))),
      ("a bad library version", edited(good, ["libraryVersion"], to: .string("0.3"))),
      ("a model that is not a Mac's", edited(good, ["key", "modelIdentifier"], to: .string("external"))),
      ("a negative inset", edited(good, ["safeAreaInsets", "top"], to: .number(-1))),
      ("a date", edited(good, ["capturedAt"], to: .string("2026-11-27"))),
    ]
    for (name, doc) in cases {
      let report = validateReportedGeometry(doc)
      #expect(!report.ok, "\(name) is refused")
      #expect(report.record == nil, "\(name): no record from a document that fails the schema")
    }
  }

  /// One area null with the other present is a schema-valid document that fails its own rule.
  @Test func semanticProblemsAreNamed() throws {
    let good = try vectorRecord(scaled: true).json
    func named(_ doc: JSONValue) -> [String] { problems(doc).map { String($0.prefix { $0 != ":" }) } }
    #expect(
      named(edited(good, ["digest"], to: .string("sha256:" + String(repeating: "0", count: 64)))) == ["digest-mismatch"]
    )
    // the others are sealed again, so the digest is right and only the named rule fails
    func resealed(_ doc: JSONValue) throws -> JSONValue {
      var r = try ReportedGeometry.decode(doc)
      r = try ReportedGeometry.decode(edited(r.json, ["digest"], to: .string(try r.computedDigest())))
      return r.json
    }
    #expect(
      named(try resealed(edited(good, ["id"], to: .string("reported-Test1,1-3024x1964-0A0-wrong")))) == ["id-mismatch"])
    #expect(named(try resealed(edited(good, ["mode", "native"], to: .bool(true)))) == ["native-mismatch"])
    #expect(named(try resealed(edited(good, ["cutoutRectangle", "y"], to: .number(1)))) == ["rectangle-mismatch"])
    #expect(
      named(try resealed(edited(good, ["cutoutRectangle", "width"], to: .number(369)))) == ["rectangle-mismatch"])
    #expect(named(try resealed(edited(good, ["cutoutRectangle"], to: .null))) == ["rectangle-mismatch"])
    #expect(named(try resealed(edited(good, ["auxiliaryTopRightArea"], to: .null))).contains("areas-unpaired"))
    // the rectangle agrees with the areas and the inset to 0.001 px
    #expect(problems(try resealed(edited(good, ["cutoutRectangle", "x"], to: .number(1328.001)))) == [])
  }

  @Test func theNamedProblemsTellWhatDiffers() throws {
    let good = try vectorRecord(scaled: false).json
    let text = problems(edited(good, ["cutoutRectangle", "y"], to: .number(1))).joined(separator: "\n")
    #expect(
      text.contains("368.0×64.0 px at (1328.0, 1.0)") && text.contains("368.0×64.0 px at (1328.0, 0.0)"), "\(text)")
  }

  @Test func aDocumentThatIsNotJSONIsAProblemNotAThrow() {
    let report = validateReportedGeometry(bytes: Array("{".utf8))
    #expect(!report.ok && report.record == nil)
  }
}

/// The digests of the two vectors, pinned: a change to the record's bytes must be intended.
private let pinnedDigests = (
  native: "1a25bc254529e827196642e90d10440a108023921913c1e02c6e3be8b47bb81c",
  scaled: "78ad27eb82e4d45efca1bfc8584f142653193024235f9b6078359e58a073c6d2"
)

@Suite struct ReportedSchemaTests {
  static func schema() throws -> JSONValue {
    try JSONValue.parse(
      try String(
        contentsOf: packageRoot.appendingPathComponent("schema/reported-geometry.schema.json"), encoding: .utf8))
  }

  @Test func embeddedCopyEqualsTheFile() throws {
    let file = try String(
      contentsOf: packageRoot.appendingPathComponent("schema/reported-geometry.schema.json"), encoding: .utf8)
    #expect(reportedGeometrySchemaText + "\n" == file, "run scripts/embed-schema.sh")
  }

  @Test func schemaLoadsWithSupportedKeywordsOnly() throws {
    _ = try JSONSchema(try Self.schema())
  }

  /// The key is the profile schema's, copied because the validator resolves local references only.
  @Test func keyDefinitionMatchesTheProfileSchemas() throws {
    let profile = try JSONValue.parse(profileSchemaText)
    #expect(try Self.schema()["$defs"]?["key"] == profile["$defs"]?["key"])
    #expect(try Self.schema()["$defs"]?["digest"] == profile["$defs"]?["digest"])
    #expect(try Self.schema()["$defs"]?["rect"] == profile["$defs"]?["rect"])
  }

  /// Every object is closed, every string is bound by a pattern or a constant, and no property is named for a private
  /// field.
  @Test func recordSchemaHasNoFreeText() throws {
    var objects = 0
    var strings = 0
    var names: [String] = []
    func bound(_ s: JSONValue) -> Bool {
      if s["pattern"] != nil || s["const"] != nil || s["enum"] != nil { return true }
      if let any = s["anyOf"]?.arrayValue, !any.isEmpty { return any.allSatisfy(bound) }
      return false
    }
    func walk(_ s: JSONValue, _ path: String) {
      guard let o = s.objectValue else { return }
      let types = o["type"]?.arrayValue?.compactMap(\.stringValue) ?? [o["type"]?.stringValue].compactMap { $0 }
      if types.contains("object") {
        objects += 1
        #expect(o["additionalProperties"] == .bool(false), "\(path) is closed")
      }
      if types.contains("string") {
        strings += 1
        #expect(bound(s), "\(path) is a string with no pattern or constant")
      }
      if o["const"]?.stringValue != nil { strings += 1 }
      for (name, p) in o["properties"]?.objectValue ?? [:] {
        names.append(name)
        walk(p, "\(path)/\(name)")
      }
      for (name, d) in o["$defs"]?.objectValue ?? [:] { walk(d, "\(path)/$defs/\(name)") }
      for key in ["oneOf", "anyOf", "allOf"] {
        for (i, sub) in (o[key]?.arrayValue ?? []).enumerated() { walk(sub, "\(path)/\(key)/\(i)") }
      }
    }
    walk(try Self.schema(), "#")
    #expect(objects >= 7 && strings >= 7, "the walk reached the schema's objects and strings: \(objects), \(strings)")
    let forbidden = try #require(
      try? NSRegularExpression(pattern: "serial|host|user|name|path|uuid", options: .caseInsensitive))
    for name in names where name != "modelIdentifier" {
      #expect(
        forbidden.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) == nil,
        "\(name) names a private field")
    }
    #expect(names.contains("modelIdentifier") && names.contains("cutoutRectangle"))
  }
}
