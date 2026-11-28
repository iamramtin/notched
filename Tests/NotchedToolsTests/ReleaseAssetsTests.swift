import Foundation
import NotchedCore
import NotchedTools
import Testing

/// The release set built from profile bytes alone, and its check.
@Suite struct ReleaseAssetsTests {
  static let vectors = packageRoot.appendingPathComponent("vectors")
  static let seedBytes = bytes("profile-synthetic-seed.json")
  static let noneBytes = bytes("schema-0.4/profile-synthetic-none.json")
  static let holeBytes = bytes("schema-0.4/profile-synthetic-hole.json")

  static func bytes(_ name: String) -> [UInt8] { [UInt8](try! Data(contentsOf: vectors.appendingPathComponent(name))) }

  static func dictionary(_ files: [ReleaseFile]) -> [String: [UInt8]] {
    Dictionary(uniqueKeysWithValues: files.map { ($0.name, $0.bytes) })
  }

  static func digests(_ files: [ReleaseFile], _ id: String) throws -> JSONValue {
    try JSONValue.parse(try #require(files.first { $0.name == id + ".digests.json" }).bytes)
  }

  /// A notch profile gets all four files and the checksums; each file is what the operations give for the profile, and
  /// the digests file lists each one's size and sha256.
  @Test func seedSetIsCompleteAndValid() throws {
    let files = try ReleaseAssets.build([("seed.json", Self.seedBytes)])
    let id = "synthetic-seed"
    #expect(
      files.map(\.name) == [
        id + ".coverage.png", id + ".digests.json", id + ".json", id + ".svg", "SHA256SUMS",
      ])
    let byName = Self.dictionary(files)
    let p = try loadProfile(atPath: Self.vectors.appendingPathComponent("profile-synthetic-seed.json").path)
    #expect(byName[id + ".json"] == Self.seedBytes)
    let svgDocument = try Operations.svgDocument(p)
    let coverageBytes = try Operations.coveragePNG(p, mode: nil).bytes
    #expect(byName[id + ".svg"] == svgDocument)
    #expect(byName[id + ".coverage.png"] == coverageBytes)
    // the path in the SVG is the contour's path data
    let svg = String(decoding: try #require(byName[id + ".svg"]), as: UTF8.self)
    let pathData = try svgPath(p).pathData
    #expect(svg.contains("<path d=\"\(pathData)\""))
    // the digests file
    let digests = try Self.digests(files, id)
    #expect(digests["format"] == .string("notched-release-digests/1") && digests["omitted"] == .array([]))
    #expect(digests["profile"]?["digest"] == .string(p.digest) && digests["profile"]?["status"] == .string("seed"))
    #expect(digests["profile"]?["authoritative"] == .bool(false) && digests["profile"]?["schema"] == .string("0.3"))
    let assets = try #require(digests["assets"]?.arrayValue)
    #expect(assets.compactMap { $0["file"]?.stringValue } == [id + ".coverage.png", id + ".json", id + ".svg"])
    #expect(assets.compactMap { $0["kind"]?.stringValue } == ["coverage-png", "profile", "outline-svg"])
    for a in assets {
      let file = try #require(a["file"]?.stringValue)
      let bytes = try #require(byName[file])
      #expect(a["sha256"] == .string(SHA256.hash(bytes).prefixed) && a["bytes"] == .integer(bytes.count), "\(file)")
    }
    #expect(assets[0]["derivation"]?["operation"] == .string("coverage-png/1"))
    #expect(assets[2]["derivation"]?["operation"] == .string("svg-path/1"))
    #expect(assets[1]["derivation"] == nil)
    // SHA256SUMS: every other file, sorted, two spaces
    let sums = String(decoding: try #require(byName["SHA256SUMS"]), as: UTF8.self)
    let expected = files.dropLast().map { SHA256.hash($0.bytes).hex + "  " + $0.name + "\n" }.joined()
    #expect(sums == expected)
    #expect(ReleaseAssets.check(byName) == [])
  }

  /// Two builds of the same bytes are the same files; so is a build of the sources in another order.
  @Test func buildIsDeterministicAndOrderFree() throws {
    let a = try ReleaseAssets.build([("a.json", Self.seedBytes), ("b.json", Self.holeBytes)])
    let again = try ReleaseAssets.build([("a.json", Self.seedBytes), ("b.json", Self.holeBytes)])
    let reordered = try ReleaseAssets.build([("b.json", Self.holeBytes), ("a.json", Self.seedBytes)])
    #expect(a == again)
    #expect(a == reordered)
    #expect(
      a.map(\.name) == a.map(\.name).sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }.filter {
        $0 != "SHA256SUMS"
      } + ["SHA256SUMS"])
  }

  /// A cut-out of kind none has no outline and no picture: its JSON and its digests file, which says what is omitted and why.
  @Test func noneSetIsJSONAndDigestsOnly() throws {
    let files = try ReleaseAssets.build([("none.json", Self.noneBytes)])
    #expect(files.map(\.name) == ["synthetic-none.digests.json", "synthetic-none.json", "SHA256SUMS"])
    let digests = try Self.digests(files, "synthetic-none")
    let reason = "cutout kind none: no contour"
    #expect(
      digests["omitted"]
        == .array([
          .object(["kind": .string("coverage-png"), "reason": .string(reason)]),
          .object(["kind": .string("outline-svg"), "reason": .string(reason)]),
        ]))
    #expect(digests["assets"]?.arrayValue?.count == 1)
    #expect(ReleaseAssets.check(Self.dictionary(files)) == [])
    let report = try ReleaseAssets.report(of: files)
    #expect(report.count == 1 && report[0]["files"]?.arrayValue?.count == 2)
  }

  /// Each of these files is changed and the digests file and checksums are brought into line with the change, so
  /// every hash still matches; the check still names the file, because it rebuilds the files from the profile.
  @Test func checkCatchesChangesWithRecomputedHashes() throws {
    let files = try ReleaseAssets.build([("seed.json", Self.seedBytes)])
    let id = "synthetic-seed"
    let original = Self.dictionary(files)

    func tampered(_ name: String, _ change: ([UInt8]) -> [UInt8]) throws -> [String: [UInt8]] {
      var set = original
      set[name] = change(try #require(set[name]))
      // the digests file lists the new size and hash
      var digests = try JSONValue.parse(try #require(set[id + ".digests.json"]))
      var assets = try #require(digests["assets"]?.arrayValue)
      for i in assets.indices where assets[i]["file"] == .string(name) {
        var entry = try #require(assets[i].objectValue)
        entry["bytes"] = .integer(try #require(set[name]).count)
        entry["sha256"] = .string(SHA256.hash(try #require(set[name])).prefixed)
        assets[i] = .object(entry)
      }
      var top = try #require(digests.objectValue)
      top["assets"] = .array(assets)
      digests = .object(top)
      set[id + ".digests.json"] = try digests.canonicalPretty()
      // and the checksums list the new hashes
      set["SHA256SUMS"] = Array(
        set.keys.filter { $0 != "SHA256SUMS" }.sorted().map { SHA256.hash(set[$0]!).hex + "  " + $0 + "\n" }.joined()
          .utf8)
      return set
    }

    // one pixel of the coverage picture, re-encoded
    let png = try tampered(id + ".coverage.png") { _ in
      var levels = [UInt8](repeating: 0, count: 3024 * 1964)
      levels[100] = 9
      return GreyscalePNG.encode(width: 3024, height: 1964, levels: levels)
    }
    #expect(ReleaseAssets.check(png).first?.hasPrefix(id + ".coverage.png: ") == true, "\(ReleaseAssets.check(png))")
    // the path of the outline
    let svg = try tampered(id + ".svg") {
      Array(String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "M 1328.000", with: "M 1328.001").utf8)
    }
    #expect(ReleaseAssets.check(svg).contains { $0.hasPrefix(id + ".svg: ") }, "\(ReleaseAssets.check(svg))")
    // a digest the digests file states
    let digests = try tampered(id + ".digests.json") {
      Array(String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "\"seed\"", with: "\"measured\"").utf8)
    }
    #expect(
      ReleaseAssets.check(digests).contains { $0.hasPrefix(id + ".digests.json: ") }, "\(ReleaseAssets.check(digests))")
    // the profile file in another form: not canonical
    let reindented = try tampered(id + ".json") {
      Array(String(decoding: $0, as: UTF8.self).replacingOccurrences(of: "\n  ", with: "\n    ").utf8)
    }
    #expect(
      ReleaseAssets.check(reindented).first?.contains("synthetic-seed.json") == true,
      "\(ReleaseAssets.check(reindented))")
  }

  /// A missing file, an extra file, and a changed checksum file are each named.
  @Test func checkNamesMissingExtraAndChangedFiles() throws {
    let original = Self.dictionary(try ReleaseAssets.build([("seed.json", Self.seedBytes)]))
    var missing = original
    missing["synthetic-seed.svg"] = nil
    #expect(ReleaseAssets.check(missing) == ["synthetic-seed.svg: missing"])
    var extra = original
    extra["stale.png"] = [1]
    #expect(ReleaseAssets.check(extra) == ["stale.png: not part of the set its profile files make"])
    var sums = original
    sums["SHA256SUMS"]![0] = sums["SHA256SUMS"]![0] == 0x30 ? 0x31 : 0x30
    #expect(ReleaseAssets.check(sums).first?.hasPrefix("SHA256SUMS: ") == true)
    #expect(ReleaseAssets.check([:]).count == 1)
  }

  /// Nothing is built from a file that is not a valid profile, is not canonical, repeats an id, or from no file.
  @Test func buildRefusesWithNamedErrors() throws {
    func refusal(_ sources: [(name: String, bytes: [UInt8])]) -> NotchedError? {
      do { _ = try ReleaseAssets.build(sources) } catch let e as NotchedError { return e } catch { return nil }
      return nil
    }
    let invalid = refusal([("bad.json", Array("{}".utf8))])
    #expect(invalid?.code == .profile && invalid?.message.hasPrefix("bad.json is not a valid profile") == true)
    let reindented = Array(
      String(decoding: Self.seedBytes, as: UTF8.self).replacingOccurrences(of: "\n  ", with: "\n    ").utf8)
    let loose = refusal([("loose.json", reindented)])
    #expect(
      loose?.code == .profile && loose?.message.contains("loose.json is not in canonical form") == true,
      "\(String(describing: loose))")
    let twice = refusal([("a.json", Self.seedBytes), ("b.json", Self.seedBytes)])
    #expect(twice?.code == .profile && twice?.message == "b.json and a.json have the same profile id synthetic-seed")
    #expect(refusal([])?.code == .profile)
  }

  /// The seed profile under another id, sealed again: the id and the digest are the only differences.
  static func seed(withID id: String) -> [UInt8] {
    var p = try! Profile.decode(JSONValue.parse(seedBytes))
    p.id = id
    return try! p.sealed().fileBytes()
  }

  /// Two profiles whose files would share a name apart from case are refused before any set is built: ids `x` and
  /// `X` make names equal on a case-insensitive folder.
  @Test func buildRefusesOutputNamesThatClash() throws {
    func refusal(_ sources: [(name: String, bytes: [UInt8])]) -> NotchedError? {
      do { _ = try ReleaseAssets.build(sources) } catch let e as NotchedError { return e } catch { return nil }
      return nil
    }
    #expect(Self.seed(withID: "x") != Self.seedBytes)
    #expect((try? ReleaseAssets.build([("x.json", Self.seed(withID: "x"))])) != nil)
    let folded = refusal([("a.json", Self.seed(withID: "x")), ("b.json", Self.seed(withID: "X"))])
    #expect(folded?.code == .profile, "\(String(describing: folded))")
    #expect(
      folded?.message
        == "b.json and a.json write files whose names match without regard to case: X.json and x.json",
      "\(String(describing: folded?.message))")
    #expect(refusal([("a.json", Self.seed(withID: "y")), ("b.json", Self.seed(withID: "Y"))])?.code == .profile)
    // distinct names are not refused
    #expect(
      (try? ReleaseAssets.build([("a.json", Self.seed(withID: "x")), ("b.json", Self.seed(withID: "y"))])) != nil)
  }

  /// An id ending in `.digests` is refused, naming its file, alone or beside another profile: the profile file
  /// `x.digests.json` would be taken for a digests file, so its set could never be checked.
  @Test func buildRefusesAnIDEndingInDigests() throws {
    func refusal(_ sources: [(name: String, bytes: [UInt8])]) -> NotchedError? {
      do { _ = try ReleaseAssets.build(sources) } catch let e as NotchedError { return e } catch { return nil }
      return nil
    }
    for id in ["x.digests", "a.b.digests"] {
      let alone = refusal([("odd.json", Self.seed(withID: id))])
      #expect(alone?.code == .profile && alone?.message.hasPrefix("odd.json has the profile id \(id)") == true)
      #expect(alone?.message.contains("its profile file \(id).json would be taken for a digests file") == true)
    }
    let beside = refusal([("a.json", Self.seed(withID: "x")), ("b.json", Self.seed(withID: "x.digests"))])
    #expect(beside?.code == .profile && beside?.message.hasPrefix("b.json has the profile id x.digests") == true)
    // an id that merely contains the word is fine
    let built = try? ReleaseAssets.build([("a.json", Self.seed(withID: "digests"))])
    #expect(built != nil)
  }

  /// A profile with a cut-out whose panel is over the raster limit fails as a `profile` error naming its file, not as
  /// a usage error about a display mode nobody gave.
  @Test func buildRefusesAPanelOverTheRasterLimit() throws {
    var p = try Profile.decode(JSONValue.parse(Self.seedBytes))
    let key = p.key
    p.key = ProfileKey(
      modelIdentifier: key.modelIdentifier, panelWidth: Operations.maxRasterSide + 1, panelHeight: key.panelHeight,
      displayVendor: key.displayVendor, displayProduct: key.displayProduct)
    let bytes = try p.sealed().fileBytes()
    do {
      _ = try ReleaseAssets.build([("wide.json", bytes)])
      Issue.record("built a set for a panel over the limit")
    } catch let e as NotchedError {
      #expect(e.code == .profile && e.message.hasPrefix("wide.json "), "\(e)")
      #expect(e.message.contains("\(Operations.maxRasterSide + 1)×") && e.message.contains("over the limit"), "\(e)")
    }
  }

  /// One rule says which files are profile files: not dot-files, not digests files, only `.json`.
  @Test func profileSourceRule() {
    #expect(ReleaseAssets.isProfileSource("synthetic-seed.json"))
    #expect(!ReleaseAssets.isProfileSource(".junk.json"))
    #expect(!ReleaseAssets.isProfileSource("x.digests.json"))
    #expect(!ReleaseAssets.isProfileSource("SHA256SUMS"))
    #expect(!ReleaseAssets.isProfileSource("x.svg"))
    #expect(ReleaseAssets.isProfileSource("digests.json"))
  }

  /// `check` leaves out a dot-file named like a profile file instead of rebuilding it as one.
  @Test func checkSkipsDotFilesAsSources() throws {
    var set = Dictionary(
      uniqueKeysWithValues: try ReleaseAssets.build([("synthetic-seed.json", Self.seedBytes)]).map {
        ($0.name, $0.bytes)
      })
    #expect(ReleaseAssets.check(set).isEmpty)
    set[".junk.json"] = Array("not a profile".utf8)
    #expect(ReleaseAssets.check(set) == [".junk.json: not part of the set its profile files make"])
  }
}
