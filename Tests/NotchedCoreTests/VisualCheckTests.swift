// Visual-check records: the schema, the named rules, the vectors, the folder, and that a record never touches a
// profile.
import Foundation
import NotchedCore
import Testing

private let checkVectorDir = packageRoot.appendingPathComponent("vectors/visual-check-1")
private let writingChecks = ProcessInfo.processInfo.environment["NOTCHED_WRITE_VECTORS"] == "1"

/// A notch's segments, which the vectors list: the ring round a hole is the hole's alone.
private let allSegments: [VisualCheckSegment] = VisualCheckSegment.allCases.filter { $0 != .cutoutRing }

/// A crisp check of the synthetic seed: mixed results, one misfit stated and one not.
private func crispEntries() -> [VisualCheckEntry] {
  [
    VisualCheckEntry(segment: .topEdge, result: .fits),
    VisualCheckEntry(segment: .shoulderLeft, result: .fits),
    VisualCheckEntry(segment: .shoulderRight, result: .fits),
    VisualCheckEntry(segment: .cutoutSideLeft, result: .doesNotFit, misfit: .gap),
    VisualCheckEntry(segment: .cutoutSideRight, result: .fits),
    VisualCheckEntry(segment: .cutoutBottom, result: .doesNotFit),
    VisualCheckEntry(segment: .cornerTopLeft, result: .notChecked),
    VisualCheckEntry(segment: .cornerTopRight, result: .notChecked),
    VisualCheckEntry(segment: .cornerBottomRight, result: .notChecked),
    VisualCheckEntry(segment: .cornerBottomLeft, result: .notChecked),
  ]
}

private let nativeMode = VisualCheck.Mode(framebufferWidth: 3024, framebufferHeight: 1964, native: true, scale: 2)

private func makeCheck(
  of profile: Profile, style: VisualCheckStyle = .crisp, segments: [VisualCheckEntry] = crispEntries()
) throws -> VisualCheck {
  try VisualCheck(
    of: profile, mode: nativeMode, osBuild: "0A0", handle: "test", date: "2026-11-03", style: style,
    segments: segments)
}

private func vectorBytes(_ name: String) throws -> [UInt8] {
  [UInt8](try #require(FileManager.default.contents(atPath: checkVectorDir.appendingPathComponent(name).path)))
}

private func writeVector(_ record: VisualCheck, _ name: String) throws {
  guard writingChecks else { return }
  try FileManager.default.createDirectory(at: checkVectorDir, withIntermediateDirectories: true)
  try Data(try record.fileBytes()).write(to: checkVectorDir.appendingPathComponent(name))
}

private func named(_ problems: [String], _ name: String) -> Bool { problems.contains { $0.hasPrefix(name + ":") } }

@Suite struct VisualCheckTests {
  @Test func embeddedSchemaMatchesTheFile() throws {
    let file = try String(contentsOf: packageRoot.appendingPathComponent("schema/visual-check.schema.json"))
    #expect(visualCheckSchemaText + "\n" == file, "run scripts/embed-schema.sh")
    _ = try JSONSchema(try JSONValue.parse(visualCheckSchemaText))
  }

  @Test func segmentNamesAreTheElevenTheSpecNames() {
    #expect(
      VisualCheckSegment.allCases.map(\.rawValue) == [
        "top-edge", "shoulder-left", "shoulder-right", "cutout-side-left", "cutout-side-right", "cutout-bottom",
        "cutout-ring", "corner-top-left", "corner-top-right", "corner-bottom-right", "corner-bottom-left",
      ])
  }

  @Test func recordTakesTheProfilesIdDigestAndKey() throws {
    let profile = try syntheticProfile(id: "synthetic-seed")
    let record = try makeCheck(of: profile)
    #expect(record.profileID == "synthetic-seed" && record.profileDigest == profile.digest)
    #expect(record.display == profile.key)
    #expect(record.problems(against: profile) == [])
    #expect(try record.computedDigest() == record.digest)
    let report = validateVisualCheck(record.json)
    #expect(report.problems == [] && report.record == record)
  }

  @Test func vectorsAreTheirOwnCanonicalFormAndValidate() throws {
    let seed = try syntheticProfile(id: "synthetic-seed")
    let crisp = try makeCheck(of: seed)
    let glow = try makeCheck(
      of: seed, style: .glow, segments: allSegments.map { VisualCheckEntry(segment: $0, result: .notChecked) })
    let glowMarked = try makeCheck(
      of: seed, style: .glow,
      segments: [
        VisualCheckEntry(segment: .topEdge, result: .fits),
        VisualCheckEntry(segment: .cutoutBottom, result: .notChecked),
      ])
    let duplicate = try makeCheck(
      of: seed,
      segments: [
        VisualCheckEntry(segment: .topEdge, result: .fits),
        VisualCheckEntry(segment: .topEdge, result: .doesNotFit),
      ])
    let ringOnNotch = try makeCheck(
      of: seed,
      segments: [
        VisualCheckEntry(segment: .topEdge, result: .fits),
        VisualCheckEntry(segment: .cutoutRing, result: .fits),
      ])
    let vectors: [(String, VisualCheck, String?)] = [
      ("record-synthetic-duplicate.json", duplicate, "segment-duplicate"),
      ("record-synthetic-ring-on-notch.json", ringOnNotch, nil),
      ("record-synthetic-crisp.json", crisp, nil),
      ("record-synthetic-glow.json", glow, nil),
      ("record-synthetic-glow-marked.json", glowMarked, "glow-not-for-judging"),
    ]
    for (name, record, refusal) in vectors {
      try writeVector(record, name)
      let stored = try vectorBytes(name)
      #expect(stored == (try record.fileBytes()), "\(name) differs from this implementation")
      let report = validateVisualCheck(bytes: stored)
      if let refusal {
        #expect(
          report.problems.count == 1 && report.problems[0].hasPrefix(refusal + ": "), "\(name): \(report.problems)")
      } else {
        #expect(report.problems == [], "\(name)")
      }
      #expect(report.record == record)
      #expect(try report.record?.fileBytes() == stored)
      // the ring is refused only against a profile, by the record of it alone
      let against = record.problems(against: seed)
      #expect(name == "record-synthetic-ring-on-notch.json" ? against.count == 1 : against == [], "\(name)")
    }
    // the profile the vectors name is the vector profile
    let profileFile = try Data(contentsOf: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json"))
    #expect(try Profile.decode(JSONValue.parse([UInt8](profileFile))).digest == crisp.profileDigest)
  }

  @Test func aHolesRingCanBeMarkedAndANotchRecordHasNone() throws {
    let seed = try syntheticProfile()
    #expect(!allSegments.contains(.cutoutRing) && VisualCheckSegment.allCases.contains(.cutoutRing))
    for entry in [
      VisualCheckEntry(segment: .cutoutRing, result: .fits),
      VisualCheckEntry(segment: .cutoutRing, result: .doesNotFit, misfit: .gap),
    ] {
      let record = try makeCheck(of: seed, segments: [VisualCheckEntry(segment: .topEdge, result: .fits), entry])
      #expect(validateVisualCheck(record.json).problems == [])
    }
  }

  @Test func everyVectorInTheFolderIsAccountedFor() throws {
    let names = try FileManager.default.contentsOfDirectory(atPath: checkVectorDir.path).sorted()
    #expect(
      names == [
        "record-synthetic-crisp.json", "record-synthetic-duplicate.json", "record-synthetic-glow-marked.json",
        "record-synthetic-glow.json", "record-synthetic-ring-on-notch.json",
      ])
  }

  @Test func glowRecordThatMarksASegmentIsRefusedByName() throws {
    let seed = try syntheticProfile()
    for result in [VisualCheckResult.fits, .doesNotFit] {
      let record = try makeCheck(
        of: seed, style: .glow, segments: [VisualCheckEntry(segment: .topEdge, result: result)])
      let report = validateVisualCheck(record.json)
      #expect(report.problems.count == 1 && named(report.problems, "glow-not-for-judging"), "\(report.problems)")
    }
    // a glow record that marks nothing, or marks no segment at all, is valid
    #expect(validateVisualCheck(try makeCheck(of: seed, style: .glow, segments: []).json).ok)
    // the same marks in a crisp record are valid
    #expect(
      validateVisualCheck(try makeCheck(of: seed, segments: [VisualCheckEntry(segment: .topEdge, result: .fits)]).json)
        .ok)
  }

  @Test func tamperedRecordIsRefusedByDigest() throws {
    var doc = try #require(try makeCheck(of: try syntheticProfile()).json.objectValue)
    doc["handle"] = .string("someone-else")
    let report = validateVisualCheck(.object(doc))
    #expect(report.problems.count == 1 && named(report.problems, "digest-mismatch"), "\(report.problems)")
  }

  /// The schema refuses what it can state; each edit leaves the rest of the record alone.
  @Test func schemaRefusesMalformedRecords() throws {
    let base = try #require(try makeCheck(of: try syntheticProfile()).json.objectValue)
    func refused(_ label: String, _ edit: (inout [String: JSONValue]) -> Void) {
      var doc = base
      edit(&doc)
      let report = validateVisualCheck(.object(doc))
      #expect(report.record == nil && report.problems.contains { $0.hasPrefix("/") }, "\(label): \(report.problems)")
    }
    func segments(_ items: [JSONValue]) -> (inout [String: JSONValue]) -> Void { { $0["segments"] = .array(items) } }
    func entry(_ segment: String, _ result: String, misfit: String? = nil) -> JSONValue {
      var o: [String: JSONValue] = ["segment": .string(segment), "result": .string(result)]
      if let misfit { o["misfit"] = .string(misfit) }
      return .object(o)
    }
    refused("another schema") { $0["schema"] = .string("visual-check-2") }
    refused("unknown style") { $0["style"] = .string("soft") }
    refused("unknown segment", segments([entry("left-ear", "fits")]))
    refused("unknown result", segments([entry("top-edge", "maybe")]))
    refused("misfit on a fit", segments([entry("top-edge", "fits", misfit: "gap")]))
    refused("misfit on not-checked", segments([entry("top-edge", "not-checked", misfit: "step")]))
    refused("unknown misfit", segments([entry("top-edge", "does-not-fit", misfit: "wobble")]))
    refused("bad date") { $0["date"] = .string("3 Nov 2026") }
    refused("bad handle") { $0["handle"] = .string("Real Name") }
    refused("bad build") { $0["osBuild"] = .string("26.1") }
    refused("bad digest") { $0["profileDigest"] = .string("abc") }
    refused("extra key") { $0["serial"] = .string("C02") }
    refused("missing mode") { $0["mode"] = nil }
    for misfit in ["gap", "hidden", "doubled", "step"] {
      var doc = base
      doc["segments"] = .array([entry("cutout-bottom", "does-not-fit", misfit: misfit)])
      let sealed = try VisualCheck.decode(.object(doc))
      #expect(validateVisualCheck(sealed.json).problems.allSatisfy { $0.hasPrefix("digest-mismatch") })
    }
  }

  @Test func aSegmentListedTwiceIsRefusedByName() throws {
    let seed = try syntheticProfile()
    let twice = try makeCheck(
      of: seed,
      segments: [
        VisualCheckEntry(segment: .cutoutBottom, result: .fits),
        VisualCheckEntry(segment: .cutoutBottom, result: .notChecked),
      ])
    let found = validateVisualCheck(twice.json).problems
    #expect(found.count == 1 && named(found, "segment-duplicate"), "\(found)")
  }

  @Test func aSegmentTheProfileCannotHaveIsRefusedAgainstTheProfile() throws {
    let notch = try syntheticProfile(id: "synthetic-seed")
    let hole = try syntheticHoleProfile()
    let none = try syntheticNoneProfile()
    func found(_ segment: VisualCheckSegment, in profile: Profile) throws -> [String] {
      try makeCheck(of: profile, segments: [VisualCheckEntry(segment: segment, result: .fits)])
        .problems(against: profile)
    }
    // by itself the record is valid: the rule needs the profile
    let ring = try makeCheck(of: notch, segments: [VisualCheckEntry(segment: .cutoutRing, result: .fits)])
    #expect(validateVisualCheck(ring.json).problems == [])
    let stored = try #require(validateVisualCheck(bytes: try vectorBytes("record-synthetic-ring-on-notch.json")).record)
    let refused = stored.problems(against: notch)
    #expect(refused.count == 1 && named(refused, "segment-not-in-profile"), "\(refused)")
    #expect(try found(.cutoutRing, in: notch).count == 1)
    #expect(named(try found(.cutoutRing, in: notch), "segment-not-in-profile"))
    for segment in [VisualCheckSegment.shoulderLeft, .shoulderRight, .cutoutSideLeft, .cutoutSideRight, .cutoutBottom] {
      #expect(try found(segment, in: hole).count == 1, "\(segment) in a hole")
      #expect(try found(segment, in: none).count == 1, "\(segment) with no cut-out")
      #expect(try found(segment, in: notch) == [])
    }
    #expect(try found(.cutoutRing, in: hole) == [])
    #expect(try found(.cutoutRing, in: none).count == 1)
    for segment in [VisualCheckSegment.topEdge, .cornerTopLeft, .cornerTopRight, .cornerBottomRight, .cornerBottomLeft]
    {
      for profile in [notch, hole, none] { #expect(try found(segment, in: profile) == []) }
    }
  }

  @Test func recordOfAnotherProfileIsNamed() throws {
    let seed = try syntheticProfile(id: "synthetic-seed")
    let record = try makeCheck(of: seed)
    let other = try syntheticHoleProfile()
    let found = record.problems(against: other)
    let mismatches = found.filter { $0.hasPrefix("profile-mismatch: ") }
    #expect(mismatches.count == 3, "\(found)")
    // the seed's notch segments are not a hole's
    #expect(found.contains { $0.hasPrefix("segment-not-in-profile: ") })
    var edited = seed
    edited.contour[0].x += 0.5
    edited = try edited.sealed()
    #expect(record.problems(against: edited).count == 1)
  }

  @Test func recordIsHeldToTheProfileWithItsDigestThenItsId() throws {
    let seed = try syntheticProfile(id: "synthetic-seed")
    var edited = seed
    edited.contour[0].x += 0.5
    edited = try edited.sealed()
    let record = try makeCheck(of: seed)
    #expect(record.problems(among: [edited, seed]) == [])
    #expect(record.problems(among: [seed, edited]) == [])
    let earlier = record.problems(among: [edited])
    #expect(earlier.count == 1 && named(earlier, "profile-mismatch"), "\(earlier)")
    let none = record.problems(among: [try syntheticHoleProfile()])
    #expect(none.count == 1 && named(none, "profile-not-found"), "\(none)")
    #expect(named(record.problems(among: []), "profile-not-found"))
  }

  @Test func foldersAndFileNames() throws {
    let support = URL(fileURLWithPath: "/tmp/support")
    #expect(VisualCheckFolder.url(applicationSupport: support).path == "/tmp/support/Notched/checks")
    #expect(
      VisualCheckFolder.url(applicationSupport: support).deletingLastPathComponent()
        == SeedsFolder.url(applicationSupport: support).deletingLastPathComponent())
    let record = try makeCheck(of: try syntheticProfile(id: "Mac17,2-3024x1964-hand-fit-2026-11-07"))
    #expect(
      VisualCheckFolder.fileName(for: record) == "Mac17,2-3024x1964-hand-fit-2026-11-07.2026-11-03.test.check.json")
    #expect(
      VisualCheckFolder.fileName(for: record, copy: 3)
        == "Mac17,2-3024x1964-hand-fit-2026-11-07.2026-11-03.test.3.check.json")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("names-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    #expect(
      VisualCheckFolder.freeURL(for: record, in: folder).lastPathComponent == VisualCheckFolder.fileName(for: record))
    try Data().write(to: folder.appendingPathComponent(VisualCheckFolder.fileName(for: record)))
    #expect(
      VisualCheckFolder.freeURL(for: record, in: folder).lastPathComponent
        == VisualCheckFolder.fileName(for: record, copy: 2))
  }
}

/// A record never changes a profile: its status, digest, and bytes are as they were after every use of the record.
@Suite struct VisualCheckLeavesProfilesAloneTests {
  @Test(arguments: ["seed", "corners", "hole"])
  func profileIsIdenticalAfterEveryUseOfARecord(kind: String) throws {
    let profile: Profile
    switch kind {
    case "seed": profile = try syntheticProfile(status: .measured, id: "synthetic-measured")
    case "corners": profile = try syntheticCornersProfile()
    default: profile = try syntheticHoleProfile()
    }
    let status = profile.status
    let digest = profile.digest
    let bytes = try profile.fileBytes()

    let record = try makeCheck(of: profile, segments: [VisualCheckEntry(segment: .topEdge, result: .fits)])  // creating
    let encoded = try record.fileBytes()  // encoding
    let report = validateVisualCheck(bytes: encoded)  // validating
    #expect(report.ok)
    #expect(record.problems(against: profile) == [])  // attaching: the record names the profile and reads it
    let folder = VisualCheckFolder.fileName(for: record)
    #expect(folder.hasPrefix(profile.id))

    #expect(profile.status == status && profile.digest == digest)
    #expect(try profile.fileBytes() == bytes)
    #expect(try profile.computedDigest() == digest)
    #expect(try profile.sealed() == profile)
    // a record of every style and result leaves it alone too
    for result in VisualCheckResult.allCases {
      _ = try makeCheck(of: profile, segments: [VisualCheckEntry(segment: .topEdge, result: result)])
    }
    #expect(profile.status == status && profile.digest == digest)
    #expect(try profile.fileBytes() == bytes)
  }

  @Test func recordHoldsNoProfile() throws {
    let record = try makeCheck(of: try syntheticProfile())
    func holdsProfile(_ value: Any) -> Bool {
      if value is Profile { return true }
      return Mirror(reflecting: value).children.contains { holdsProfile($0.value) }
    }
    #expect(!holdsProfile(record))
  }

  /// No signature in the record's source returns a `Profile` or takes one `inout`; the one `Profile` parameter is the
  /// initialiser's and `problems(against:)`'s, by value.
  @Test func noApiOfTheRecordReturnsOrMutatesAProfile() throws {
    let folder = packageRoot.appendingPathComponent("Sources/NotchedCore/VisualCheck")
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
    #expect(files.contains("VisualCheck.swift"))
    for name in files {
      let text = try String(contentsOf: folder.appendingPathComponent(name))
      for forbidden in ["-> Profile", "-> [Profile]", "inout Profile", "var profile", "let profile:", "Profile?"] {
        #expect(!text.contains(forbidden), "\(name) contains \(forbidden)")
      }
      let lines = text.split(separator: "\n").map(String.init)
      let parameters = lines.filter { $0.contains(" of profile: Profile") || $0.contains("against profile: Profile") }
      #expect(parameters.count == (name == "VisualCheck.swift" ? 2 : 0), "\(name): \(parameters)")
    }
  }
}
