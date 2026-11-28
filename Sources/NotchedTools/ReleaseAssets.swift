// Release assets: for each published profile, the files a release carries, built from the profile's bytes alone.
// Pure functions over bytes; the command reads and writes the files. See docs/definition.md, "Release assets".
import Foundation
import NotchedCore

/// One file of a release set.
public struct ReleaseFile: Equatable, Sendable {
  public let name: String
  public let bytes: [UInt8]
}

/// The release set of a list of profile files, and its check.
public enum ReleaseAssets {
  /// The format name written in every digests file.
  public static let digestsFormat = "notched-release-digests/1"
  /// The name of the checksum file, in the `shasum -a 256 -c` format.
  public static let checksumsName = "SHA256SUMS"
  /// Why a profile with no cut-out has no outline or picture.
  static let noneReason = "cutout kind none: no contour"

  /// Whether a file of a folder is a profile file: a `.json` file other than a digests file, and not a dot-file
  /// (Finder writes `.DS_Store`). The release command reads its source folder and `check` reads a written set by this
  /// one rule.
  public static func isProfileSource(_ name: String) -> Bool {
    !name.hasPrefix(".") && name.hasSuffix(".json") && !name.hasSuffix(".digests.json")
  }

  /// What the set of `sources` (a file name and the file's bytes each) holds: per profile `<id>.json` (the source
  /// bytes), and, unless its cut-out kind is none, `<id>.svg` (the bytes of `export --format svg`) and
  /// `<id>.coverage.png` (the bytes of `export --format coverage-png`); `<id>.digests.json`; and `SHA256SUMS` over
  /// every other file. Sorted by name, `SHA256SUMS` last.
  ///
  /// - Throws: `profile` naming the file when a source is not a valid profile, is not in canonical form, has an id
  ///   ending in `.digests` (its profile file `<id>.json`, with the id's own `.digests`, would be taken for a digests
  ///   file), has a cut-out and a panel with a side over `Operations.maxRasterSide`, repeats another's id, or writes
  ///   a file whose name matches another's without regard to case (ids `x` and `X`), or when `sources` is empty.
  ///   Nothing is built then.
  public static func build(_ sources: [(name: String, bytes: [UInt8])]) throws -> [ReleaseFile] {
    guard !sources.isEmpty else { throw NotchedError(.profile, "no profile files to release") }
    var files: [ReleaseFile] = []
    var firstWithID: [String: String] = [:]
    var writer: [String: (source: String, file: String)] = [:]  // case-folded output name -> who writes it
    for source in sources {
      let report = try validateProfile(bytes: source.bytes)
      guard report.ok, let p = report.profile else {
        throw NotchedError(
          .profile, "\(source.name) is not a valid profile: " + report.problems.prefix(5).joined(separator: "; "))
      }
      guard try p.fileBytes() == source.bytes else {
        throw NotchedError(
          .profile,
          "\(source.name) is not in canonical form: its bytes differ from the profile's canonical serialisation")
      }
      guard !p.id.hasSuffix(".digests") else {
        throw NotchedError(
          .profile,
          "\(source.name) has the profile id \(p.id), which ends in .digests: its profile file \(p.id).json would be taken for a digests file"
        )
      }
      if p.resolvedCutout.kind != .noCutout,
        max(p.key.panelWidth, p.key.panelHeight) > Operations.maxRasterSide
      {
        throw NotchedError(
          .profile,
          "\(source.name) has a panel of \(p.key.panelWidth)×\(p.key.panelHeight) px, over the limit of "
            + "\(Operations.maxRasterSide) px for its coverage picture")
      }
      if let first = firstWithID[p.id] {
        throw NotchedError(.profile, "\(source.name) and \(first) have the same profile id \(p.id)")
      }
      firstWithID[p.id] = source.name
      let made = try set(for: p, bytes: source.bytes)
      for file in made {
        let folded = file.name.lowercased()
        if let other = writer[folded] {
          throw NotchedError(
            .profile,
            "\(source.name) and \(other.source) write files whose names match without regard to case: "
              + "\(file.name) and \(other.file)")
        }
        writer[folded] = (source.name, file.name)
      }
      files += made
    }
    files.sort { Array($0.name.utf8).lexicographicallyPrecedes(Array($1.name.utf8)) }
    let sums = files.map { SHA256.hash($0.bytes).hex + "  " + $0.name + "\n" }.joined()
    files.append(ReleaseFile(name: checksumsName, bytes: Array(sums.utf8)))
    return files
  }

  /// The problems of a written set, `files` mapping each file name to its bytes: each is `<file>: <sentence>`; none
  /// when the set is what `build` makes from its profile files. The profile files (see `isProfileSource`)
  /// are rebuilt and every file is compared byte for byte, so a changed, missing, or extra file is named. A set made
  /// by another library version differs in the files that record it (`.svg`, `.digests.json`, `SHA256SUMS`).
  ///
  /// A profile file replaced by another valid canonical profile is a different release, not a damaged one, and is not
  /// reported.
  public static func check(_ files: [String: [UInt8]]) -> [String] {
    let sources = files.keys.filter(isProfileSource).sorted().map {
      (name: $0, bytes: files[$0]!)
    }
    guard !sources.isEmpty else { return ["\(checksumsName): the set holds no profile file"] }
    let expected: [ReleaseFile]
    do {
      expected = try build(sources)
    } catch let e as NotchedError {
      return [e.message]
    } catch {
      return ["\(error)"]
    }
    var problems: [String] = []
    for file in expected {
      if let actual = files[file.name] {
        if actual != file.bytes {
          problems.append(
            "\(file.name): differs from the file built from the profile (\(actual.count) bytes, expected \(file.bytes.count))"
          )
        }
      } else {
        problems.append("\(file.name): missing")
      }
    }
    let names = Set(expected.map(\.name))
    for name in files.keys.sorted() where !names.contains(name) {
      problems.append("\(name): not part of the set its profile files make")
    }
    return problems
  }

  /// The files of one profile except the checksum file.
  private static func set(for p: Profile, bytes: [UInt8]) throws -> [ReleaseFile] {
    var files = [ReleaseFile(name: p.id + ".json", bytes: bytes)]
    var assets: [JSONValue] = [
      .object([
        "bytes": .integer(bytes.count), "file": .string(p.id + ".json"), "kind": .string("profile"),
        "sha256": .string(SHA256.hash(bytes).prefixed),
      ])
    ]
    var omitted: [JSONValue] = []
    if p.resolvedCutout.kind == .noCutout {
      for kind in ["coverage-png", "outline-svg"] {
        omitted.append(.object(["kind": .string(kind), "reason": .string(noneReason)]))
      }
    } else {
      let svg = ReleaseFile(name: p.id + ".svg", bytes: try Operations.svgDocument(p))
      let png = try Operations.coveragePNG(p, mode: nil)
      let pictures = ReleaseFile(name: p.id + ".coverage.png", bytes: png.bytes)
      files += [svg, pictures]
      assets.append(entry(svg, kind: "outline-svg", derivation: try svgPath(p).derivation))
      assets.append(entry(pictures, kind: "coverage-png", derivation: png.derivation))
    }
    assets.sort { ($0["file"]?.stringValue ?? "") < ($1["file"]?.stringValue ?? "") }
    let digests = JSONValue.object([
      "assets": .array(assets), "format": .string(digestsFormat), "omitted": .array(omitted),
      "profile": .object([
        "authoritative": .bool(p.status.isAuthoritative), "digest": .string(p.digest), "id": .string(p.id),
        "schema": .string(p.schema), "status": .string(p.status.rawValue),
      ]),
    ])
    files.append(ReleaseFile(name: p.id + ".digests.json", bytes: try digests.canonicalPretty()))
    return files
  }

  private static func entry(_ file: ReleaseFile, kind: String, derivation: Derivation) -> JSONValue {
    .object([
      "bytes": .integer(file.bytes.count), "derivation": derivation.json, "file": .string(file.name),
      "kind": .string(kind), "sha256": .string(SHA256.hash(file.bytes).prefixed),
    ])
  }

  /// One object per profile of `files`, for the command's report: `id`, `digest`, `status`, `authoritative`, the
  /// names of its `files` (the digests file included), and what is `omitted`, read from its digests file.
  public static func report(of files: [ReleaseFile]) throws -> [JSONValue] {
    try files.filter { $0.name.hasSuffix(".digests.json") }.map { f in
      let doc = try JSONValue.parse(f.bytes)
      let listed = (doc["assets"]?.arrayValue ?? []).compactMap { $0["file"]?.stringValue }
      let profile = doc["profile"]
      return .object([
        "id": profile?["id"] ?? .null, "digest": profile?["digest"] ?? .null, "status": profile?["status"] ?? .null,
        "authoritative": profile?["authoritative"] ?? .null,
        "files": .array((listed + [f.name]).sorted().map(JSONValue.string)), "omitted": doc["omitted"] ?? .array([]),
      ])
    }
  }
}
