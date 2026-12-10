import Foundation
import NotchedCore
import Testing

/// A small valid catalogue as JSON: two models, two sources, every source cited.
private func catalogueDocument() throws -> JSONValue {
  try JSONValue.parse(
    """
    {
      "schema": "model-catalogue/1",
      "sources": [
        {"id": "a-source", "publisher": "P", "title": "T", "dated": "2026", "read": "2026-11-25", "supports": "ids",
         "url": "https://example.org/a"},
        {"id": "b-source", "publisher": "P", "title": "T2", "dated": "2026", "read": "2026-11-25", "supports": "panels",
         "url": "https://example.org/b", "reference": "page 2", "quote": "3024-by-1964"}
      ],
      "models": [
        {"modelIdentifier": "Test1,1", "name": "One", "identifierSources": ["a-source"],
         "panel": {"width": 3024, "height": 1964, "sources": ["b-source"]},
         "expectedCutout": {"kind": "hole", "sources": ["b-source"]}},
        {"modelIdentifier": "Test2,1", "name": "Two", "identifierSources": ["a-source"]}
      ]
    }
    """)
}

private func problems(_ document: JSONValue) -> [String] { validateModelCatalogue(document).problems }

private func schemaFileText() throws -> String {
  try String(
    contentsOf: packageRoot.appendingPathComponent("schema/model-catalogue.schema.json"), encoding: .utf8)
}

@Suite struct ModelCatalogueTests {
  @Test func aValidCatalogueIsAccepted() throws {
    let report = validateModelCatalogue(try catalogueDocument())
    #expect(report.ok, "\(report.problems)")
    let catalogue = try #require(report.catalogue)
    #expect(catalogue.models.count == 2 && catalogue.sources.count == 2)
    #expect(catalogue.model("Test1,1")?.panel == ModelCatalogue.Panel(width: 3024, height: 1964, sources: ["b-source"]))
    #expect(catalogue.model("Test1,1")?.expectedCutout?.kind == .hole)
    #expect(catalogue.model("Test2,1")?.panel == nil && catalogue.model("Test2,1")?.expectedCutout == nil)
  }

  /// A value that is absent has no key, and the file form decodes back to the same catalogue.
  @Test func theFileFormRoundTripsAndOmitsAbsentValues() throws {
    let catalogue = try #require(validateModelCatalogue(try catalogueDocument()).catalogue)
    let bytes = try catalogue.fileBytes()
    let text = String(decoding: bytes, as: UTF8.self)
    #expect(text.hasSuffix("\n") && !text.contains("null"))
    let report = validateModelCatalogue(bytes: bytes)
    #expect(report.ok, "\(report.problems)")
    #expect(report.catalogue == catalogue)
    #expect(try catalogue.digest() == SHA256.hash(bytes).prefixed)
  }

  /// A source whose page prints no date has no `dated` key, is accepted, round-trips, and shows no `Dated` in the
  /// Markdown; a null date is refused, and a source that has one still shows it.
  @Test func aSourceWithoutADateOmitsIt() throws {
    let base = try catalogueDocument()
    let undated = editing(base, ["sources", "0", "dated"], to: nil)
    let report = validateModelCatalogue(undated)
    #expect(report.ok, "\(report.problems)")
    let catalogue = try #require(report.catalogue)
    #expect(catalogue.sources[0].dated == nil && catalogue.sources[1].dated == "2026")
    let bytes = try catalogue.fileBytes()
    #expect(String(decoding: bytes, as: UTF8.self).components(separatedBy: "\"dated\"").count == 2)
    #expect(validateModelCatalogue(bytes: bytes).catalogue == catalogue)
    #expect(!problems(editing(base, ["sources", "0", "dated"], to: .null)).isEmpty)
    let markdown = ModelCoverage(catalogue: catalogue, catalogueDigest: "sha256:0", profiles: [], records: []).markdown
    #expect(
      markdown.contains("1. P, T. Cited for: ids. Read 2026-11-25. <https://example.org/a>.\n"),
      Comment(rawValue: markdown))
    #expect(
      markdown.contains(
        "2. P, T2. Cited for: panels. Where: page 2. Dated 2026. Read 2026-11-25. <https://example.org/b>."),
      Comment(rawValue: markdown))
  }

  // MARK: every value cites a source

  /// A panel or a kind without sources, with an empty list, or a model without identifier sources is refused by the
  /// schema, and a null is never a way to say a value is absent.
  @Test func everyValueCitesASource() throws {
    let base = try catalogueDocument()
    func refused(_ path: [String], to value: JSONValue?, _ label: String) {
      let p = problems(editing(base, path, to: value))
      #expect(!p.isEmpty, "\(label) was accepted")
    }
    for field in ["panel", "expectedCutout"] {
      refused(["models", "0", field, "sources"], to: nil, "\(field) without sources")
      refused(["models", "0", field, "sources"], to: .array([]), "\(field) with empty sources")
      refused(["models", "0", field], to: .null, "\(field) null")
    }
    refused(["models", "0", "identifierSources"], to: nil, "model without identifierSources")
    refused(["models", "0", "identifierSources"], to: .array([]), "model with empty identifierSources")
    refused(["sources"], to: .array([]), "no sources")
    refused(["models"], to: .array([]), "no models")
    refused(["models", "0", "expectedCutout", "kind"], to: .string("circle"), "unknown kind")
    refused(["models", "0", "panel", "width"], to: .integer(0), "zero width")
    refused(["models", "0", "extra"], to: .string("x"), "unknown model key")
    refused(["sources", "0", "read"], to: .string("2026-11"), "read without a day")
    refused(["sources", "1", "url"], to: .string("http://example.org"), "url without https")
    refused(["sources", "0", "url"], to: nil, "source without a url")
    refused(["sources", "1", "url"], to: .null, "source with a null url")
    refused(["sources", "1", "url"], to: .string(""), "source with an empty url")
    refused(["models", "0", "modelIdentifier"], to: .string("Mac-1"), "identifier of no Mac shape")
  }

  /// `edited` replaces an object key; arrays are addressed by editing a copy of the whole array.
  private func editing(_ document: JSONValue, _ path: [String], to value: JSONValue?) -> JSONValue {
    guard let head = path.first else { return value ?? document }
    if let index = Int(head), var a = document.arrayValue {
      a[index] = editing(a[index], Array(path.dropFirst()), to: value)
      return .array(a)
    }
    guard var o = document.objectValue else { return document }
    if path.count == 1 {
      o[head] = value
    } else {
      o[head] = editing(o[head] ?? .null, Array(path.dropFirst()), to: value)
    }
    return .object(o)
  }

  private func hasRule(_ rule: String, _ document: JSONValue) -> Bool {
    problems(document).contains { $0.hasPrefix("\(rule): ") }
  }

  @Test func namedRulesCatchWhatTheSchemaCannot() throws {
    let base = try catalogueDocument()
    #expect(problems(base).isEmpty)

    let unknown = editing(base, ["models", "1", "identifierSources"], to: .array([.string("zz-source")]))
    #expect(hasRule("unknown-source", unknown), "\(problems(unknown))")

    let unused = editing(base, ["models", "1", "identifierSources"], to: .array([.string("a-source")]))
    let unusedSources = editing(
      unused, ["sources"],
      to: .array(
        (base["sources"]?.arrayValue ?? []) + [
          .object([
            "id": .string("c-source"), "publisher": .string("P"), "title": .string("T3"), "dated": .string("2026"),
            "read": .string("2026-11-25"), "supports": .string("x"), "url": .string("https://example.org/c"),
          ])
        ]))
    #expect(hasRule("unused-source", unusedSources), "\(problems(unusedSources))")

    var duplicated = base["sources"]?.arrayValue ?? []
    duplicated.append(duplicated[0])
    #expect(hasRule("duplicate-source", editing(base, ["sources"], to: .array(duplicated))))

    var models = base["models"]?.arrayValue ?? []
    models.append(models[1])
    #expect(hasRule("duplicate-identifier", editing(base, ["models"], to: .array(models))))

    let unsorted = editing(
      base, ["models", "1", "identifierSources"], to: .array([.string("b-source"), .string("a-source")]))
    #expect(hasRule("sources-unsorted", unsorted), "\(problems(unsorted))")
    let repeated = editing(
      base, ["models", "1", "identifierSources"], to: .array([.string("a-source"), .string("a-source")]))
    #expect(hasRule("sources-unsorted", repeated), "\(problems(repeated))")
  }

  /// The `sources` array itself is in byte order of id, each id once; the rule names `sources`, not a model's list.
  @Test func theSourcesArrayMustBeSorted() throws {
    let base = try catalogueDocument()
    let sources = base["sources"]?.arrayValue ?? []
    let swapped = editing(base, ["sources"], to: .array(sources.reversed()))
    let named = problems(swapped).filter { $0.hasPrefix("sources-unsorted: sources is not") }
    #expect(named.count == 1, "\(problems(swapped))")
    #expect(problems(base).isEmpty)
  }

  /// A line break in a name or in any source text field is a schema violation; the same text on one line is accepted.
  @Test func textFieldsRefuseLineBreaks() throws {
    let base = try catalogueDocument()
    let fields: [[String]] = [
      ["models", "0", "name"], ["sources", "1", "publisher"], ["sources", "1", "title"], ["sources", "1", "dated"],
      ["sources", "1", "supports"], ["sources", "1", "reference"], ["sources", "1", "quote"],
    ]
    for path in fields {
      #expect(problems(editing(base, path, to: .string("one line"))).isEmpty, "\(path) one line")
      for text in ["two\nlines", "two\rlines", "two\r\nlines", "\n"] {
        #expect(!problems(editing(base, path, to: .string(text))).isEmpty, "\(path) accepted \(text.debugDescription)")
      }
    }
  }

  /// The Markdown never splits a row or a source line, even for a catalogue that skipped the schema.
  @Test func markdownKeepsEachRowOnOneLine() throws {
    var document = try catalogueDocument()
    document = editing(document, ["models", "0", "name"], to: .string("One\nTwo\r\nThree|Four"))
    document = editing(document, ["sources", "1", "quote"], to: .string("a\nb"))
    let catalogue = try ModelCatalogue.decode(document)
    let markdown = ModelCoverage(catalogue: catalogue, catalogueDigest: "sha256:0", profiles: [], records: []).markdown
    #expect(!markdown.contains("\r"))
    #expect(markdown.contains("| One Two Three\\|Four |"), Comment(rawValue: markdown))
    #expect(markdown.contains("Quote: \u{201C}a b\u{201D}."), Comment(rawValue: markdown))
    #expect(markdown.hasPrefix("# Model coverage\n"))
    #expect(
      markdown.contains("`notched models --markdown --records records`"), "the header names the reproducing command")
  }

  @Test func bytesThatAreNotTheCanonicalFormAreNamed() throws {
    let catalogue = try #require(validateModelCatalogue(try catalogueDocument()).catalogue)
    let compact = try catalogue.json.canonicalCompact()
    let report = validateModelCatalogue(bytes: compact)
    #expect(report.problems.contains { $0.hasPrefix("not-canonical: ") }, "\(report.problems)")
    #expect(report.catalogue == catalogue)
    #expect(validateModelCatalogue(bytes: try catalogue.fileBytes()).ok)
    #expect(!validateModelCatalogue(bytes: Array("{".utf8)).ok)
  }

  @Test func loadingNamesTheFileAndTheFirstProblems() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-cat-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("bad.json")
    try Data(#"{"schema":"model-catalogue/1"}"#.utf8).write(to: file)
    do {
      _ = try loadModelCatalogue(atPath: file.path)
      Issue.record("an invalid catalogue loaded")
    } catch let e as NotchedError {
      #expect(e.code == .file && e.message.contains(file.path) && e.message.contains("sources"), "\(e)")
    }
    #expect(throws: NotchedError.self) { try loadModelCatalogue(atPath: dir.appendingPathComponent("none.json").path) }
  }

  // MARK: the schema file

  @Test func catalogueSchemaLoads() throws {
    _ = try JSONSchema(try JSONValue.parse(try schemaFileText()))
  }

  /// The schema itself, not the decoder behind it, requires a source's `url`.
  @Test func theSchemaRequiresASourceUrl() throws {
    let schema = try JSONSchema(try JSONValue.parse(try schemaFileText()))
    let base = try catalogueDocument()
    #expect(try schema.validate(base).isEmpty)
    for index in ["0", "1"] {
      let violations = try schema.validate(editing(base, ["sources", index, "url"], to: nil))
      #expect(!violations.isEmpty, "source \(index) without a url was accepted by the schema")
    }
  }

  @Test func embeddedCopyEqualsTheFile() throws {
    let fileText = try schemaFileText()
    #expect(modelCatalogueSchemaText + "\n" == fileText, "run scripts/embed-schema.sh")
  }

  // MARK: the catalogue stays out of geometry

  /// The text of a file with the declarations that may name the catalogue cut out: each runs from its first line to the
  /// first later line that is exactly its closing brace.
  private func cuttingOut(_ declarations: [(start: String, close: String)], from text: String) -> (
    rest: String, cut: Int
  ) {
    var lines = text.components(separatedBy: "\n")
    var cut = 0
    for declaration in declarations {
      guard let first = lines.firstIndex(where: { $0.contains(declaration.start) }),
        let last = lines[first...].firstIndex(of: declaration.close)
      else { continue }
      lines.removeSubrange(first...last)
      cut += 1
    }
    return (lines.joined(separator: "\n"), cut)
  }

  /// Only the catalogue code, its bundle accessor, the coverage operation, and the models and validate commands name
  /// the catalogue types: no code that composites, selects, designs, or fits an outline reads a catalogue, so an
  /// expected kind cannot reach geometry. The two files that also hold export, design, and compare are scanned with
  /// those declarations cut out, and the apps are scanned whole. One exception, by decision (#82): a catalogue's
  /// `none` statement may answer that a screen has no cut-out (`noCutoutSources(for:)`), which leaves the geometry
  /// empty, so the three files that carry that answer are listed, and they may never name `expectedCutout`.
  @Test func catalogueStaysOutOfGeometry() throws {
    let words = ["ModelCatalogue", "BundledCatalogue", "ModelCoverage", "modelCoverage(", "modelCatalogue(bytes:"]
    let wholeFiles: Set<String> = ["NotchedCore/Catalogue", "NotchedProfiles/BundledCatalogue.swift"]
    let partly: [String: [(start: String, close: String)]] = [
      "NotchedTools/Operations.swift": [("public static func modelCoverage(", "  }")],
      "NotchedCLI/NotchedCommand.swift": [
        ("struct Validate: ParsableCommand", "}"), ("struct ModelsOptions: ParsableArguments", "}"),
      ],
    ]
    let noCutoutAnswer: Set<String> = [
      "Notched/ScreenShape.swift", "NotchedTools/Doctor.swift", "NotchedTools/Operations.swift",
    ]
    var scanned = 0
    var offenders: [String] = []
    func scan(_ text: String, named name: String) {
      scanned += 1
      if words.contains(where: text.contains) { offenders.append(name) }
    }

    let sources = packageRoot.appendingPathComponent("Sources")
    let enumerator = try #require(FileManager.default.enumerator(atPath: sources.path))
    for case let relative as String in enumerator where relative.hasSuffix(".swift") {
      if wholeFiles.contains(where: { relative == $0 || relative.hasPrefix($0 + "/") }) { continue }
      var text = try String(contentsOf: sources.appendingPathComponent(relative), encoding: .utf8)
      if let declarations = partly[relative] {
        let result = cuttingOut(declarations, from: text)
        #expect(result.cut == declarations.count, "\(relative): a declaration to cut out was not found")
        text = result.rest
      }
      if noCutoutAnswer.contains(relative) {
        // allowed to read the catalogue for a no-cut-out statement only
        #expect(!text.contains("expectedCutout"), "\(relative) reads the expected kind")
        scanned += 1
        continue
      }
      scan(text, named: relative)
    }
    #expect(scanned > 50, "the scan found only \(scanned) files")

    let apps = packageRoot.appendingPathComponent("apps")
    let appFiles = try #require(
      FileManager.default.enumerator(
        at: apps, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]))
    var appScanned = 0
    for case let file as URL in appFiles where file.pathExtension == "swift" {
      appScanned += 1
      scan(try String(contentsOf: file, encoding: .utf8), named: "apps/" + file.lastPathComponent)
    }
    #expect(appScanned > 10, "the scan found only \(appScanned) app files")
    #expect(offenders.isEmpty, "\(offenders)")
  }
}
