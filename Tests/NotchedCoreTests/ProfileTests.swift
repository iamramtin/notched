import Foundation
import NotchedCore
import Testing

@Suite struct ProfileSchemaTests {
  @Test func embeddedSchemaMatchesTheFile() throws {
    let file = try String(contentsOf: packageRoot.appendingPathComponent("schema/profile.schema.json"), encoding: .utf8)
    #expect(profileSchemaText + "\n" == file, "run scripts/embed-schema.sh")
  }

  @Test func schemaLoadsWithSupportedKeywordsOnly() throws {
    _ = try JSONSchema(try JSONValue.parse(profileSchemaText))
  }

  /// A panel side is at most 16384 px, the largest raster `notched export` writes; one more is a schema violation.
  @Test(arguments: [("panelWidth", 16384, true), ("panelWidth", 16385, false), ("panelHeight", 16385, false)])
  func panelSideHasAMaximum(side: String, value: Int, valid: Bool) throws {
    let schema = try JSONSchema(try JSONValue.parse(profileSchemaText))
    guard case .object(var doc) = try JSONValue.parse(try syntheticProfile().fileBytes()),
      case .object(var key)? = doc["key"]
    else {
      Issue.record("a profile has a key object")
      return
    }
    key[side] = .integer(value)
    doc["key"] = .object(key)
    let violations = try schema.validate(.object(doc))
    #expect(violations.isEmpty == valid, "\(side) \(value): \(violations)")
    if !valid { #expect(violations.contains { $0.path.contains(side) }, "\(violations)") }
  }
}

@Suite struct ProfileTests {
  @Test(arguments: ProfileStatus.allCases)
  func sealedProfileValidates(_ status: ProfileStatus) throws {
    var p = try syntheticProfile(status: status)
    if status >= .corroborated {
      p.measurements.append(
        Measurement(method: .photometry, version: "0.0.0", date: "2026-11-04", contributor: "test"))
      if status == .validated { p.instrumentVerification = .artefact }
      p = try p.sealed()
    }
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.ok, "\(report.problems)")
    #expect(report.profile == p)
  }

  @Test func fileFormRoundTripsByteForByte() throws {
    let p = try syntheticProfile()
    let bytes = try p.fileBytes()
    let back = try Profile.decode(try JSONValue.parse(bytes))
    #expect(try back.fileBytes() == bytes)
    #expect(back == p)
  }

  @Test func digestCoversContentButNotItself() throws {
    let p = try syntheticProfile()
    #expect(p.digest.hasPrefix("sha256:") && p.digest.count == 71)
    var changed = p
    changed.contour[10].sigma = (changed.contour[10].sigma ?? 0) + 0.001
    #expect(try changed.computedDigest() != p.digest)
    var redigested = p
    redigested.digest = "sha256:" + String(repeating: "0", count: 64)
    #expect(try redigested.computedDigest() == p.digest)
  }

  @Test func digestMismatchIsReported() throws {
    var p = try syntheticProfile()
    p.id = "renamed"
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.problems.contains { $0.contains("digest") })
  }

  /// A number the canonical form cannot write must not let a wrong digest through.
  @Test func unwritableNumbersAreReportedNotSkipped() throws {
    let bytes = try Data(contentsOf: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json"))
    var doc = try #require(JSONValue.parse([UInt8](bytes)).objectValue)
    var fingerprint = try #require(doc["fingerprint"]?.objectValue)
    fingerprint["scale"] = .number(1e13)
    doc["fingerprint"] = .object(fingerprint)
    doc["digest"] = .string("sha256:" + String(repeating: "0", count: 64))
    let problems = try validateProfile(.object(doc)).problems
    #expect(!problems.isEmpty, "a profile whose digest cannot be checked validated")
    #expect(problems.contains { $0.contains("canonical") })
  }

  /// A vertex far beyond the panel is a problem to report, not a grid to allocate or an integer to overflow.
  @Test func unboundedVerticesAreReportedNotTrapped() throws {
    let bytes = try Data(contentsOf: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json"))
    var doc = try #require(JSONValue.parse([UInt8](bytes)).objectValue)
    var contour = try #require(doc["contour"]?.arrayValue)
    var vertex = try #require(contour[7].objectValue)
    vertex["x"] = .number(1e300)
    contour[7] = .object(vertex)
    doc["contour"] = .array(contour)
    let problems = try validateProfile(.object(doc)).problems
    #expect(problems.contains { $0.contains("outside") }, "\(problems)")
  }

  @Test func sealingRoundsToTheSerialisedPrecision() throws {
    var p = try syntheticProfile()
    p.contour[0].x += 0.00049
    let sealed = try p.sealed()
    #expect(sealed.contour[0].x == JSONValue.fixed(p.contour[0].x))
    #expect(try sealed.sealed() == sealed)
  }

  @Test func schemaViolationsAreReported() throws {
    var doc = try syntheticProfile().json.objectValue!
    doc["status"] = .string("approximate")
    doc["extra"] = .integer(1)
    let report = try validateProfile(.object(doc))
    #expect(!report.ok && report.profile == nil)
    #expect(report.problems.contains { $0.hasPrefix("/status") } && report.problems.contains { $0.hasPrefix("/extra") })
  }

  @Test func contourRulesAreChecked() throws {
    let base = try syntheticProfile()
    func problems(_ edit: (inout Profile) -> Void) throws -> [String] {
      var p = base
      edit(&p)
      return semanticProblems(try p.sealed())
    }
    #expect(try problems { $0.contour.remove(at: 5) }.contains { $0.contains("apart") })
    #expect(try problems { $0.contour.reverse() }.contains { $0.contains("clockwise") })
    #expect(try problems { $0.contour[3].y = -1 }.contains { $0.contains("outside") })
    #expect(
      try problems {
        let n = $0.contour.count
        $0.contour.swapAt(n / 4, n / 4 + 1)
      }.contains { $0.contains("cross") || $0.contains("apart") })
  }

  @Test func authoritativeStatusNeedsErrorsMeasurementsAndEvidence() throws {
    var p = try syntheticProfile(status: .measured)
    p.error = ProfileError()
    p.evidenceDigest = nil
    p.measurements = [Measurement(method: .probe, version: "0.0.0", date: "2026-11-03", contributor: "test")]
    let problems = semanticProblems(try p.sealed())
    #expect(problems.contains { $0.contains("needs a measurement by a camera or observer method") })
    #expect(problems.contains { $0.contains("contourMax95") })
    #expect(problems.contains { $0.contains("evidenceDigest") })
  }
}

/// The markers `validate` checks for `corroborated` and `validated`.
@Suite struct StatusEvidenceTests {
  private func corroborated(_ entries: [(MeasurementMethod, String)], status: ProfileStatus = .corroborated) throws
    -> [String]
  {
    var p = try syntheticProfile(status: status)
    p.measurements = entries.map { Measurement(method: $0.0, version: "0.0.0", date: $0.1, contributor: "test") }
    if status == .validated { p.instrumentVerification = .artefact }
    return try validateProfile(bytes: try p.sealed().fileBytes()).problems
  }

  @Test func validatedNeedsAnArtefactCheck() throws {
    var p = try syntheticProfile(status: .validated)
    p.measurements.append(
      Measurement(method: .photometry, version: "0.0.0", date: "2026-11-04", contributor: "test"))
    p.instrumentVerification = .none
    let refused = try validateProfile(bytes: try p.sealed().fileBytes()).problems
    #expect(refused.contains { $0.hasPrefix("validated-needs-artefact:") }, "\(refused)")
    p.instrumentVerification = .artefact
    let accepted = try validateProfile(bytes: try p.sealed().fileBytes())
    #expect(accepted.ok, "\(accepted.problems)")
  }

  @Test(arguments: [
    ([(MeasurementMethod.edgeIntegration, "2026-11-03"), (.edgeIntegration, "2026-11-03")], false),
    ([(.edgeIntegration, "2026-11-03"), (.edgeIntegration, "2026-11-04")], true),
    ([(.edgeIntegration, "2026-11-03"), (.photometry, "2026-11-03")], true),
    ([(.edgeIntegration, "2026-11-03"), (.rowMask, "2026-11-04")], false),
  ])
  func cameraCorroborationNeedsIndependentSessions(entries: [(MeasurementMethod, String)], accepted: Bool) throws {
    let problems = try corroborated(entries)
    #expect(
      problems.contains { $0.hasPrefix("corroborated-camera-independence:") } == !accepted, "\(problems)")
    #expect(problems.isEmpty == accepted, "\(problems)")
  }
}

/// A profile's listed measured coverage in its derived rasters.
@Suite struct MeasuredCoverageTests {
  private func withCoverage() throws -> (plain: Profile, measured: Profile) {
    let plain = try syntheticProfile()
    var measured = plain
    measured.coverage = [
      CoveragePixel(x: 1500, y: 63, value: 0.25, sigma: 0.05), CoveragePixel(x: 1500, y: 64, value: 0.5, sigma: 0.05),
    ]
    return (plain, try measured.sealed())
  }

  @Test func listedValuesReplaceTheContoursAtTheNativeMode() throws {
    let (plain, measured) = try withCoverage()
    let mode = DisplayMode(width: 3024, height: 1964)
    let base = try coverageRaster(plain, mode: mode)
    #expect(base.value(x: 1500, y: 63) == 1 && base.value(x: 1500, y: 64) == 0)
    let r = try coverageRaster(measured, mode: mode)
    #expect(r.value(x: 1500, y: 63) == 0.25)
    #expect(r.value(x: 1500, y: 64) == 0.5)
    #expect(r.bounds.maxY == base.bounds.maxY + 1)
    for y in r.bounds.y..<r.bounds.maxY {
      for x in r.bounds.x..<r.bounds.maxX where !(x == 1500 && (y == 63 || y == 64)) {
        #expect(r.value(x: x, y: y) == base.value(x: x, y: y), "(\(x), \(y))")
      }
    }
    #expect(r.derivation.parameters["measuredPixels"] == .integer(2))
  }

  @Test func theCorrectionIsSpreadOverTheListedPixelInAResampledMode() throws {
    let (plain, measured) = try withCoverage()
    let mode = DisplayMode(width: 1512, height: 982)
    let base = try coverageRaster(plain, mode: mode)
    #expect(base.value(x: 750, y: 31) == 1 && base.value(x: 750, y: 32) == 0)
    let r = try coverageRaster(measured, mode: mode)
    #expect(abs(r.value(x: 750, y: 31) - 0.8125) < 1e-9)
    #expect(abs(r.value(x: 750, y: 32) - 0.125) < 1e-9)
    #expect(r.value(x: 749, y: 31) == base.value(x: 749, y: 31))
  }

  @Test func aProfileWithoutCoverageKeepsItsDerivationRecord() throws {
    let (plain, _) = try withCoverage()
    let r = try coverageRaster(plain, mode: DisplayMode(width: 3024, height: 1964))
    #expect(r.derivation.parameters["measuredPixels"] == nil)
  }

  @Test func rowSpansDescribeTheContourAlone() throws {
    let (plain, measured) = try withCoverage()
    #expect(try rowSpans(measured).rows == rowSpans(plain).rows)
  }
}

@Suite struct AuthorityTests {
  @Test(arguments: [ProfileStatus.reported, .seed])
  func reportedAndSeedAreNeverAuthoritative(_ status: ProfileStatus) throws {
    let p = try syntheticProfile(status: status)
    #expect(!status.isAuthoritative)
    switch authoritative(p) {
    case .success: Issue.record("\(status) was accepted as authoritative")
    case .failure(let e):
      #expect(e.code == .profile)
      #expect(e.message.contains(status.rawValue))
    }
  }

  /// A seed passes only when the caller allows it, keeps its status, and a reported profile never passes.
  @Test func aSeedPassesOnlyByName() throws {
    let seed = try syntheticProfile(status: .seed)
    #expect(try authoritative(seed, allowSeed: true).get().status == .seed)
    if case .success = authoritative(seed, allowSeed: false) { Issue.record("a seed passed without allowSeed") }
    let reported = try syntheticProfile(status: .reported)
    if case .success = authoritative(reported, allowSeed: true) { Issue.record("a reported profile passed") }
  }

  @Test(arguments: [ProfileStatus.measured, .corroborated, .validated])
  func measuredAndAboveAreAuthoritative(_ status: ProfileStatus) throws {
    let p = try syntheticProfile(status: status)
    #expect(try authoritative(p).get().status == status)
  }

  @Test func statusOrder() {
    #expect(ProfileStatus.allCases == [.reported, .seed, .measured, .corroborated, .validated])
    #expect(ProfileStatus.seed < .measured && ProfileStatus.validated > .corroborated)
  }
}

@Suite struct DerivedTests {
  @Test func everyArtefactCarriesAMatchingDerivation() throws {
    let p = try syntheticProfile()
    let raster = try coverageRaster(p, mode: DisplayMode(width: 3024, height: 1964))
    let spans = try rowSpans(p)
    let svg = try svgPath(p)
    for d in [raster.derivation, spans.derivation, svg.derivation] {
      #expect(d.matches(p))
      #expect(d.profileDigest == p.digest && d.libraryVersion == Notched.version)
    }
    #expect(raster.derivation.operation == "coverage-raster/1")
    #expect(raster.derivation.parameters["framebufferWidth"] == .integer(3024))
  }

  @Test func derivingFromAnUnsealedProfileIsRefused() throws {
    var p = try syntheticProfile()
    p.contour[0].x += 1
    #expect(throws: NotchedError.self) { try coverageRaster(p, mode: DisplayMode(width: 3024, height: 1964)) }
  }

  @Test func derivingNeverChangesTheProfile() throws {
    let p = try syntheticProfile()
    let before = try p.fileBytes()
    _ = try coverageRaster(p, mode: DisplayMode(width: 1800, height: 1169))
    _ = try rowSpans(p)
    _ = try svgPath(p)
    #expect(try p.fileBytes() == before)
  }

  /// The staircase contour of a row mask rasterises to exactly the mask's own coverage, at the panel's size and, by
  /// area, at every other size.
  @Test func staircaseRasterMatchesRowMaskCoverage() throws {
    let mask = cornerTruth(exponent: 4, radius: 18, height: 64, shiftRight: 0.3, left: 1300, right: 1700)
      .withPartialLastRow(0.4)
    let polygon = try mask.staircase()
    let box = maskBounds(mask)!
    let raster = rasterize(polygon, bounds: box)
    let expected = maskAlpha(mask, bounds: box)
    let worst = zip(raster, expected).map { abs($0 * 255 - Double($1)) }.max()!
    #expect(worst <= 0.5 + 1e-6, "worst \(worst) of 255")
    // Row-mask area resampling spreads a partial row's coverage over the whole row's height, so compare scaled modes
    // on whole rows only; partialRowIsTheTopOfTheRow pins the geometric reading
    let whole = RowMask(
      model: mask.model, panelWidth: mask.panelWidth, panelHeight: mask.panelHeight,
      rows: mask.rows.map { Array($0.prefix(2)) },
      source: "", updated: "")
    let wholePolygon = try whole.staircase()
    for (w, h) in [(3456, 2234), (1800, 1169), (1512, 982)] {
      let fm = try #require(framebufferMask(whole, width: w, height: h))
      let polygon = wholePolygon
      let scaled = polygon.map { Point<FramebufferPixels>(x: $0.x * Double(w) / 3024, y: $0.y * Double(h) / 1964) }
      let r = rasterize(scaled, bounds: fm.bounds)
      let diff = zip(r, fm.alpha).map { abs($0 * 255 - Double($1)) }.max()!
      #expect(diff <= 0.5 + 1e-6, "\(w)×\(h): worst \(diff) of 255")
    }
  }

  /// A row covered 0.4 is covered over its top 0.4 of the height: a framebuffer pixel spanning only the row's lower
  /// part sees none of it.
  @Test func partialRowIsTheTopOfTheRow() throws {
    let mask = RowMask(
      model: "Test1,1", panelWidth: 40, panelHeight: 30, rows: [[10, 30], [10, 30, 0.4]], source: "", updated: "")
    let polygon = try mask.staircase().map { Point<FramebufferPixels>(x: $0.x * 2, y: $0.y * 2) }
    let r = rasterize(polygon, bounds: PixelRect(x: 20, y: 0, width: 1, height: 4))
    #expect(r.map { ($0 * 1000).rounded() / 1000 } == [1, 1, 0.8, 0])
  }

  @Test func rowSpansRecoverTheRowMask() throws {
    let mask = cornerTruth(exponent: 4, radius: 18, height: 64, left: 1300, right: 1700).withPartialLastRow(0.4)
    var p = try syntheticProfile()
    p.contour = try mask.staircase().map { ContourVertex(x: $0.x, y: $0.y, sigma: 0) }
    let spans = try rowSpans(try p.sealed())
    #expect(spans.rows.count == mask.rows.count)
    for (s, m) in zip(spans.rows, mask.rows) {
      #expect(abs(s.left - JSONValue.fixed(m[0])) < 1e-6 && abs(s.right - JSONValue.fixed(m[1])) < 1e-6, "row \(s.row)")
      #expect(abs(s.rowCoverage - (m.count > 2 ? m[2] : 1)) < 1e-6)
    }
  }

  @Test func svgPathUsesFixedPrecision() throws {
    let svg = try svgPath(try syntheticProfile())
    #expect(svg.pathData.hasPrefix("M 1328.000 0.000 L"))
    #expect(svg.pathData.hasSuffix(" Z"))
    #expect(svg.document.contains(#"viewBox="0 0 3024 1964""#))
  }
}

extension RowMask {
  func withPartialLastRow(_ part: Double) -> RowMask {
    var m = self
    m.rows[m.rows.count - 1] = Array(m.rows[m.rows.count - 1].prefix(2)) + [part]
    return m
  }
}

@Suite struct HandFitSchemaTests {
  /// A hand-fit seed: every sigma null, no error figures, one hand-fit measurement.
  private func handFit(status: ProfileStatus = .seed, schema: String = Profile.schemaVersion) throws -> Profile {
    var p = try syntheticProfile()
    p.schema = schema
    p.status = status
    p.contour = p.contour.map { ContourVertex(x: $0.x, y: $0.y, sigma: nil) }
    p.measurements = [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "test")]
    return try p.sealed()
  }

  @Test func handFitSeedValidatesUnderThisSchema() throws {
    let p = try handFit()
    #expect(p.schema == "0.3")
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.ok, "\(report.problems)")
    #expect(report.profile == p)
    #expect(report.profile?.contour.allSatisfy { $0.sigma == nil } == true)
    #expect(report.profile?.error == ProfileError())
  }

  @Test func nullSigmaIsWrittenAsNull() throws {
    let text = String(decoding: try handFit().fileBytes(), as: UTF8.self)
    #expect(text.contains(#"{"sigma": null, "x": 1328.000, "y": 0.250}"#))
  }

  @Test(arguments: [ProfileStatus.measured, .corroborated, .validated])
  func handFitIsRefusedAboveSeed(_ status: ProfileStatus) throws {
    let report = try validateProfile(bytes: try handFit(status: status).fileBytes())
    #expect(!report.ok)
    #expect(report.problems.contains { $0.contains("camera or observer method") }, "\(report.problems)")
  }

  /// A camera method does not excuse a vertex without a sigma at measured or above.
  @Test func measuredNeedsEverySigma() throws {
    var p = try handFit(status: .measured)
    p.measurements.append(Measurement(method: .photometry, version: "0.1.0", date: "2026-11-07", contributor: "test"))
    p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
    p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
    let report = try validateProfile(bytes: try p.sealed().fileBytes())
    #expect(report.problems.contains { $0.contains("sigma at every contour vertex") }, "\(report.problems)")
  }

  @Test func schemaTwoHasNoHandFitAndNoNullSigma() throws {
    let report = try validateProfile(bytes: try handFit(schema: "0.2").fileBytes())
    #expect(report.problems.contains { $0.contains("no hand-fit method") }, "\(report.problems)")
    #expect(report.problems.contains { $0.contains("sigma at every contour vertex") }, "\(report.problems)")
  }

  /// The frozen 0.2 vector keeps validating, and keeps its own bytes and digest.
  @Test func schemaTwoProfileStillValidates() throws {
    let bytes = [UInt8](
      try Data(contentsOf: packageRoot.appendingPathComponent("vectors/schema-0.2/profile-synthetic-seed.json")))
    let report = try validateProfile(bytes: bytes)
    #expect(report.ok, "\(report.problems)")
    let p = try #require(report.profile)
    #expect(p.schema == "0.2")
    #expect(p.digest == "sha256:887d6da1d358827f514823ee900e946fdddfd168569eeb1468e2d7fd98dba966")
    #expect(try p.fileBytes() == bytes)
  }
}

@Suite struct CutoutPanelSchemaTests {
  private func problems(_ p: Profile) throws -> [String] { semanticProblems(try p.sealed()) }

  /// The document of `p` with `edit` applied, for schema checks (the digest is not recomputed).
  private func report(_ p: Profile, _ edit: (inout [String: JSONValue]) -> Void) throws -> ProfileReport {
    var doc = try #require(p.json.objectValue)
    edit(&doc)
    return try validateProfile(.object(doc))
  }

  private func named(_ problems: [String], _ name: String) -> Bool { problems.contains { $0.hasPrefix(name + ":") } }

  /// Profiles written before schema 0.4 keep their bytes and digests, and read as a notch on the top edge.
  @Test(arguments: [
    ("vectors/profile-synthetic-seed.json", "sha256:a63d90a90cc9ebc738fda7e2eaa775cc054dc1e6bdce3d063dfebfb37947fae7"),
    (
      "vectors/schema-0.2/profile-synthetic-seed.json",
      "sha256:887d6da1d358827f514823ee900e946fdddfd168569eeb1468e2d7fd98dba966"
    ),
    (
      "Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json",
      "sha256:918ee227f52b712b134eaf2068759fe2e27347c20a4c086152ee7c104ec67813"
    ),
  ])
  func oldProfilesKeepBytesAndDigests(path: String, digest: String) throws {
    let stored = [UInt8](try Data(contentsOf: packageRoot.appendingPathComponent(path)))
    let report = try validateProfile(bytes: stored)
    #expect(report.ok, "\(report.problems)")
    let p = try #require(report.profile)
    #expect(try p.fileBytes() == stored)
    #expect(p.digest == digest)
    #expect(try p.computedDigest() == digest)
    #expect(p.cutout == nil && p.panel == nil && p.corners == nil)
    #expect(p.resolvedCutout == .notch(.topEdge))
  }

  /// Schema 0.4 profiles, which state a cut-out and a panel, validate under schema 0.5 with the digest they were
  /// sealed with, and write back to the same bytes.
  @Test(arguments: [
    (
      "vectors/schema-0.4/profile-synthetic-hole.json",
      "sha256:b0b8ff752174cbfb49e710a7e9ab45c7128e1220454734b1db2ae70d15e57d62"
    )
  ])
  func schema04ProfilesKeepBytesAndDigests(path: String, digest: String) throws {
    let stored = [UInt8](try Data(contentsOf: packageRoot.appendingPathComponent(path)))
    let report = try validateProfile(bytes: stored)
    #expect(report.ok, "\(report.problems)")
    let p = try #require(report.profile)
    #expect(p.schema == "0.4" && p.cutout != nil && p.panel != nil && p.corners == nil)
    #expect(try p.fileBytes() == stored)
    #expect(p.digest == digest)
    #expect(try p.computedDigest() == digest)
  }

  @Test func absentCutoutResolvesToATopEdgeNotchAndIsNeverFilledIn() throws {
    let p = try syntheticProfile()
    #expect(p.cutout == nil && p.resolvedCutout.kind == .notch && p.resolvedCutout.attachment == .topEdge)
    let back = try Profile.decode(try JSONValue.parse(try p.fileBytes()))
    #expect(back.cutout == nil && back.panel == nil)
  }

  @Test func noneWithContourIsRefusedByName() throws {
    var p = try syntheticNoneProfile()
    p.contour = try syntheticHoleProfile().contour
    let found = try problems(p)
    #expect(named(found, "cutout-none-has-contour"), "\(found)")
    // refused by the report too, once written and read back
    let r = try validateProfile(bytes: try p.sealed().fileBytes())
    #expect(r.profile != nil && named(r.problems, "cutout-none-has-contour"), "\(r.problems)")
  }

  @Test func noneWithCoverageIsRefusedByName() throws {
    var p = try syntheticNoneProfile()
    p.coverage = [CoveragePixel(x: 1, y: 1, value: 0.5, sigma: 0.1)]
    #expect(named(try problems(p), "cutout-none-has-contour"))
  }

  /// A profile is physical geometry: kind none is refused whatever else it states, and the well-formed vector fails
  /// on that problem alone.
  @Test func noneIsRefusedByName() throws {
    var p = try syntheticNoneProfile()
    let found = try problems(p)
    #expect(found.count == 1 && found[0].hasPrefix("cutout-none-refused: "), "\(found)")
    p.status = .seed
    #expect(named(try problems(p), "cutout-none-refused"))
    #expect(!(try validateProfile(bytes: try syntheticNoneProfile().fileBytes()).ok))
  }

  @Test func noneMustBeReported() throws {
    var p = try syntheticNoneProfile()
    p.status = .seed
    #expect(named(try problems(p), "cutout-none-not-reported"))
  }

  @Test func noneEvidenceIsReportedOnly() throws {
    let base = try syntheticNoneProfile()
    var probe = base
    probe.measurements = [Measurement(method: .probe, version: "0.0.0", date: "2026-11-03", contributor: "test")]
    #expect(named(try problems(probe), "cutout-none-evidence"))
    var mixed = base
    mixed.measurements.append(Measurement(method: .probe, version: "0.0.0", date: "2026-11-03", contributor: "test"))
    #expect(named(try problems(mixed), "cutout-none-evidence"))
    var empty = base
    empty.measurements = []
    #expect(named(try problems(empty), "cutout-none-evidence"))
    var parallax = base
    parallax.parallax = Parallax(d: 1, sigma: 0.1)
    #expect(named(try problems(parallax), "cutout-none-evidence"))
    var observer = base
    observer.observer = ObserverSummary(
      handle: "test", vernier: [], matching: MatchingCalibration(offset: 0, gain: 1, maxBias: 0), width: nil,
      centre: nil, canCorroborate: false)
    #expect(named(try problems(observer), "cutout-none-evidence"))
  }

  /// A document of a notch or hole with no `contour` key is refused by the schema and the missing contour is named
  /// first: nothing traps.
  @Test func missingContourIsNamed() throws {
    let bytes = try Data(contentsOf: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json"))
    var doc = try #require(JSONValue.parse([UInt8](bytes)).objectValue)
    doc["contour"] = nil
    doc["digest"] = nil
    // the digest a writer that left the key out would compute
    doc["digest"] = .string(SHA256.hash(try JSONValue.object(doc).canonicalCompact()).prefixed)
    let r = try validateProfile(.object(doc))
    // the schema states it too, and the named problem comes before the schema's
    #expect(r.profile == nil && !r.ok)
    let namedAt = r.problems.firstIndex { $0.hasPrefix("contour-missing:") }
    let schemaAt = r.problems.firstIndex { $0.hasPrefix("/") }
    #expect(namedAt != nil && schemaAt != nil && namedAt! < schemaAt!, "\(r.problems)")
    var hole = try syntheticHoleProfile()
    hole.contour = []
    let found = try problems(hole)
    #expect(named(found, "contour-missing") && !named(found, "cutout-attachment-mismatch"), "\(found)")
  }

  @Test(arguments: ["0.2", "0.3"])
  func newBlocksNeedSchema04(_ schema: String) throws {
    var p = try syntheticHoleProfile()
    p.schema = schema
    let found = try problems(p)
    #expect(named(found, "cutout-needs-schema-0.4") && named(found, "panel-needs-schema-0.4"), "\(found)")
    p.panel = nil
    #expect(!named(try problems(p), "panel-needs-schema-0.4"))
    var plain = try syntheticProfile()
    plain.schema = schema
    #expect(try problems(plain).isEmpty)
    #expect(try problems(try syntheticHoleProfile()) == [])
  }

  /// The schema itself refuses `cutout` or `panel` in a 0.2 or 0.3 document, and a missing contour unless the kind is
  /// none; the named problems still come first.
  @Test(arguments: ["0.2", "0.3"])
  func schemaStatesTheSchema04Rules(_ schema: String) throws {
    let hole = try syntheticHoleProfile()
    let r = try report(hole) { $0["schema"] = .string(schema) }
    #expect(r.profile == nil && r.problems.contains { $0.hasPrefix("/:") }, "\(r.problems)")
    #expect(
      named(r.problems, "cutout-needs-schema-0.4") && named(r.problems, "panel-needs-schema-0.4"), "\(r.problems)")
    let onlyPanel = try report(hole) {
      $0["schema"] = .string(schema)
      $0["cutout"] = nil
    }
    #expect(onlyPanel.problems.contains { $0.hasPrefix("/:") } && named(onlyPanel.problems, "panel-needs-schema-0.4"))
    let noContour = try report(hole) { $0["contour"] = nil }
    #expect(noContour.profile == nil && !noContour.ok, "\(noContour.problems)")
    // a none profile needs no contour for the schema, and is refused by name; a document without cutout needs one
    let refusedNone = try report(try syntheticNoneProfile()) { _ in }
    #expect(refusedNone.profile != nil && refusedNone.problems.count == 1)
    #expect(named(refusedNone.problems, "cutout-none-refused"))
    #expect(try report(try syntheticProfile()) { $0["contour"] = nil }.profile == nil)
  }

  @Test func initDefaultsTheSchemaToTheNewestItNeeds() throws {
    let hole = try syntheticHoleProfile()
    func make(cutout: Cutout?, panel: PanelConstruction?, schema: String? = nil) -> Profile {
      if let schema {
        return Profile(
          schema: schema, id: "x", key: hole.key, fingerprint: hole.fingerprint, contour: hole.contour, status: .seed,
          scope: .model, cutout: cutout, panel: panel)
      }
      return Profile(
        id: "x", key: hole.key, fingerprint: hole.fingerprint, contour: hole.contour, status: .seed, scope: .model,
        cutout: cutout, panel: panel)
    }
    #expect(make(cutout: nil, panel: nil).schema == Profile.schemaVersion)
    #expect(make(cutout: .hole(.interior), panel: nil).schema == Profile.cutoutSchemaVersion)
    #expect(make(cutout: nil, panel: hole.panel).schema == Profile.cutoutSchemaVersion)
    #expect(make(cutout: .hole(.interior), panel: nil, schema: "0.3").schema == "0.3")
  }

  @Test func handFitValidatesAtSchema04() throws {
    var p = try syntheticProfile()
    p.schema = "0.4"
    p.contour = p.contour.map { ContourVertex(x: $0.x, y: $0.y, sigma: nil) }
    p.measurements = [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "test")]
    let r = try validateProfile(bytes: try p.sealed().fileBytes())
    #expect(r.ok, "\(r.problems)")
  }

  @Test func attachmentAgreesWithContour() throws {
    var hole = try syntheticHoleProfile()
    #expect(try problems(hole) == [])
    hole.cutout = .hole(.topEdge)
    #expect(named(try problems(hole), "cutout-attachment-mismatch"))
    // without a cutout block, nothing is checked against the default
    hole.cutout = nil
    hole.panel = nil
    hole.schema = "0.3"
    #expect(!named(try problems(hole), "cutout-attachment-mismatch"))
    var notch = try syntheticProfile()
    notch.schema = "0.4"
    notch.cutout = .notch(.topEdge)
    #expect(try problems(notch) == [])
    notch.cutout = .notch(.interior)
    #expect(named(try problems(notch), "cutout-attachment-mismatch"))
    var onBorder = try syntheticHoleProfile()
    onBorder.contour = try syntheticProfile().contour
    #expect(named(try problems(onBorder), "cutout-attachment-mismatch"))
  }

  @Test func schemaRefusesMalformedBlocks() throws {
    let hole = try syntheticHoleProfile()
    let none = try syntheticNoneProfile()
    let digest = SHA256.hash(Array("photo".utf8)).prefixed
    func layout(_ fields: [String: JSONValue]) -> JSONValue {
      .object(["technology": .string("lcd"), "subpixelLayout": .object(fields)])
    }
    let cases: [(String, Profile, String, JSONValue)] = [
      ("none with attachment", none, "cutout", .object(["kind": .string("none"), "attachment": .string("top-edge")])),
      ("notch without attachment", hole, "cutout", .object(["kind": .string("notch")])),
      ("hole with unknown attachment", hole, "cutout", .object(["kind": .string("hole"), "attachment": .string("x")])),
      (
        "photo without digest", hole, "panel",
        layout(["name": .string("rgb-stripe"), "verification": .string("photo")])
      ),
      (
        "none with digest", hole, "panel",
        layout(["name": .string("rgb-stripe"), "verification": .string("none"), "photoDigest": .string(digest)])
      ),
      ("technology qled", hole, "panel", .object(["technology": .string("qled")])),
      ("bad name", hole, "panel", layout(["name": .string("RGB Stripe"), "verification": .string("none")])),
      ("panel without technology", hole, "panel", .object([:])),
    ]
    for (label, p, key, value) in cases {
      let r = try report(p) { $0[key] = value }
      #expect(r.profile == nil && r.problems.contains { $0.hasPrefix("/" + key) }, "\(label): \(r.problems)")
    }
    // without a schema pass, decoding names the same faults as a profile error
    // (the name's pattern is the schema's rule alone)
    for (label, p, key, value) in cases where label != "bad name" {
      var doc = try #require(p.json.objectValue)
      doc[key] = value
      #expect(throws: NotchedError.self, "\(label)") { try Profile.decode(.object(doc)) }
    }
    // a well-formed block passes
    let ok = try report(hole) {
      $0["panel"] = layout(["name": .string("rgb-stripe"), "verification": .string("none")])
    }
    #expect(ok.profile != nil && !ok.problems.contains { $0.hasPrefix("/panel") })
    #expect(try validateProfile(none.json).problems.filter { $0.hasPrefix("/") } == [])
  }

  @Test func schemaAcceptsEverySupportedVersionAndRefusesOthers() throws {
    let plain = try syntheticProfile()
    for v in ["0.2", "0.3", "0.4", "0.5"] {
      let r = try report(plain) { $0["schema"] = .string(v) }
      #expect(!r.problems.contains { $0.hasPrefix("/schema") }, "\(v): \(r.problems)")
    }
    let bad = try report(plain) { $0["schema"] = .string("0.6") }
    #expect(bad.problems.contains { $0.hasPrefix("/schema") })
  }

  @Test func encoderOmitsAbsentBlocks() throws {
    let plain = try #require(try syntheticProfile().json.objectValue)
    #expect(plain["cutout"] == nil && plain["panel"] == nil && plain["contour"] != nil)
    let none = try #require(try syntheticNoneProfile().json.objectValue)
    #expect(none["contour"] == nil, "a none cut-out writes no contour")
    #expect(none["cutout"] == .object(["kind": .string("none")]))
    let photo = try #require(none["panel"]?["subpixelLayout"]?.objectValue)
    #expect(photo["photoDigest"] != nil && photo["verification"] == .string("photo"))
    let hole = try #require(try syntheticHoleProfile().json.objectValue)
    #expect(hole["contour"] != nil)
    let bare = try #require(hole["panel"]?["subpixelLayout"]?.objectValue)
    #expect(bare["photoDigest"] == nil && bare["verification"] == .string("none"))
    var noLayout = try syntheticHoleProfile()
    noLayout.panel = PanelConstruction(technology: .miniLEDLCD)
    #expect(noLayout.json["panel"] == .object(["technology": .string("mini-led-lcd")]))
    // an empty contour on a notch is still written, so the reader reports it by name
    var empty = try syntheticProfile()
    empty.contour = []
    #expect(empty.json["contour"] == .array([]))
  }

  @Test func blocksRoundTripThroughTheCodec() throws {
    for p in [try syntheticHoleProfile(), try syntheticNoneProfile()] {
      let back = try Profile.decode(try JSONValue.parse(try p.fileBytes()))
      #expect(back == p)
      #expect(try back.fileBytes() == p.fileBytes())
    }
  }

  /// No derivation or description of a profile with no contour traps; each says why.
  @Test func noneProfileNeverTraps() throws {
    let p = try syntheticNoneProfile()
    func refused(_ what: String, _ body: () throws -> Void) {
      do {
        try body()
        Issue.record("\(what) did not throw")
      } catch let e as NotchedError {
        #expect(e.code == .profile && e.message.contains("cutout kind none"), "\(what): \(e)")
      } catch {
        Issue.record("\(what): \(error)")
      }
    }
    refused("coverageRaster") { _ = try coverageRaster(p, mode: DisplayMode(width: 3024, height: 1964)) }
    refused("svgPath") { _ = try svgPath(p) }
    refused("rowSpans") { _ = try rowSpans(p) }
    refused("requireContour") { try requireContour(p) }
    var empty = try syntheticProfile()
    empty.contour = []
    #expect(throws: NotchedError.self) { try requireContour(try empty.sealed()) }
  }

  /// A sample plan of an empty or too short contour throws a named error instead of trapping.
  @Test func samplePlanRefusesAnEmptyContour() {
    for contour in [[], [Point<PanelPixels>(x: 1, y: 1)]] {
      do {
        _ = try samplePlan(contour: contour, panelWidth: 3024, panelHeight: 1964)
        Issue.record("\(contour.count) vertices did not throw")
      } catch let e as NotchedError {
        #expect(e.code == .profile && e.message.contains("closed outline"), "\(e)")
      } catch {
        Issue.record("\(error)")
      }
    }
    #expect(resampleClosed([Point<PanelPixels>](), spacing: 0.2).isEmpty)
  }

  /// Only a notch seeds a session; a hole and a none profile are refused with the kind named.
  @Test func onlyANotchSeedsASession() throws {
    try requireNotchSeed(try syntheticProfile())
    for (p, kind) in [(try syntheticNoneProfile(), "none"), (try syntheticHoleProfile(), "hole")] {
      do {
        try requireNotchSeed(p)
        Issue.record("\(kind) seed was accepted")
      } catch let e as NotchedError {
        #expect(e.code == .profile && e.message.contains("cutout kind \(kind)"), "\(e)")
      } catch {
        Issue.record("\(error)")
      }
    }
  }

  /// `.none` on an optional cut-out means nil only: the members are `noCutout` and `noOpening`, and the raw value stays
  /// `none`.
  @Test func noCutoutIsNotSpelledNone() throws {
    let p = try syntheticNoneProfile()
    #expect(p.cutout == Cutout.noOpening && p.cutout != nil)
    #expect(p.cutout?.kind == CutoutKind.noCutout)
    #expect(CutoutKind.noCutout.rawValue == "none")
    #expect(CutoutKind(rawValue: "none") == .noCutout)
    let text = String(decoding: try p.fileBytes(), as: UTF8.self).filter { !$0.isWhitespace }
    #expect(text.contains("\"kind\":\"none\""), "bytes keep the raw value none")
  }

  /// A schema-invalid document with a negative coverage index gets a report, not a trap.
  @Test func negativeCoverageInASchemaInvalidDocumentIsReported() throws {
    var p = try syntheticProfile()
    p.coverage = [CoveragePixel(x: 0, y: -4_611_686_018_427_387_904, value: 0.5, sigma: 0.1)]
    let r = try validateProfile(bytes: try p.sealed().fileBytes())
    #expect(r.profile == nil && !r.problems.isEmpty, "\(r.problems)")
    #expect(!r.problems.contains { $0.contains("lies outside the panel") }, "only the schema's problems: \(r.problems)")
    // the semantic rules refuse the index by themselves
    let found = semanticProblems(try p.sealed())
    #expect(found.contains { $0.contains("lies outside the panel") }, "\(found)")
  }
}

@Suite struct ObserverLayoutRuleTests {
  private func resealed(_ profile: Profile, status: ProfileStatus) throws -> Profile {
    var p = profile
    p.status = status
    p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
    return try p.sealed()
  }

  @Test func observerProfileAboveSeedNeedsVerifiedLayout() throws {
    let log = try ObserverRig.log(seed: 41, simulated: false)
    let seed = try #require(try reduceObserverLogs([log]).profile)
    let overclaimed = try resealed(seed, status: .measured)
    let problems = try validateProfile(bytes: try overclaimed.fileBytes()).problems
    #expect(problems.contains { $0.hasPrefix("observer-layout-unverified") }, "\(problems)")
    let measured = try #require(try reduceObserverLogs([log], panel: SubpixelLayoutCapTests.verified).profile)
    #expect(measured.status == .measured)
    #expect(try validateProfile(bytes: try measured.fileBytes()).problems == [])
    let unverifiedPanel = SubpixelLayoutCapTests.panel("rgb-stripe", verification: .none)
    var weak = measured
    weak.panel = unverifiedPanel
    #expect(
      try validateProfile(bytes: try weak.sealed().fileBytes()).problems.contains {
        $0.hasPrefix("observer-layout-unverified")
      })
    // a photo-verified layout that is neither rgb-stripe nor bgr-stripe does not lift the rule either
    for name in ["pentile", "uniform"] {
      var other = measured
      other.panel = SubpixelLayoutCapTests.panel(name, verification: .photo(digest: SubpixelLayoutCapTests.photo))
      #expect(
        try validateProfile(bytes: try other.sealed().fileBytes()).problems.contains {
          $0.hasPrefix("observer-layout-unverified")
        }, "\(name)")
    }
    var bgr = measured
    bgr.panel = SubpixelLayoutCapTests.panel("bgr-stripe", verification: .photo(digest: SubpixelLayoutCapTests.photo))
    #expect(try validateProfile(bytes: try bgr.sealed().fileBytes()).problems == [])
    let camera = try syntheticProfile(status: .measured)
    #expect(try validateProfile(bytes: try camera.fileBytes()).problems == [])
  }
}

/// Schema 0.5's `corners`.
@Suite struct CornersSchemaTests {
  private func problems(_ p: Profile) throws -> [String] { semanticProblems(try p.sealed()) }

  private func report(_ p: Profile, _ edit: (inout [String: JSONValue]) -> Void) throws -> ProfileReport {
    var doc = try #require(p.json.objectValue)
    edit(&doc)
    return try validateProfile(.object(doc))
  }

  private func named(_ problems: [String], _ name: String) -> Bool { problems.contains { $0.hasPrefix(name + ":") } }

  @Test func syntheticCornersValidate() throws {
    let p = try syntheticCornersProfile()
    #expect(p.schema == "0.5")
    #expect(try validateProfile(bytes: try p.fileBytes()).problems == [])
  }

  @Test func roundTripKeepsCornersAndDigest() throws {
    let p = try syntheticCornersProfile()
    let back = try Profile.decode(try JSONValue.parse(try p.fileBytes()))
    #expect(back == p)
    #expect(back.corners == p.corners)
    #expect(back.digest == p.digest)
    #expect(try back.computedDigest() == p.digest)
    #expect(try back.fileBytes() == (try p.fileBytes()))
  }

  @Test func cornersChangeTheDigestAndOnlyThen() throws {
    let with = try syntheticCornersProfile()
    var without = with
    without.corners = nil
    without.schema = "0.3"
    #expect(try without.sealed().digest != with.digest)
    #expect(try without.sealed().digest == (try syntheticProfile(id: with.id)).digest)
  }

  @Test func encoderWritesOneKeyPerCornerAndOmitsAbsentCorners() throws {
    let p = try syntheticCornersProfile()
    let corners = try #require(p.json["corners"]?.objectValue)
    #expect(corners.keys.sorted() == ["bottomLeft", "bottomRight", "topLeft", "topRight"])
    #expect(corners["topRight"] == .object(["measured": .bool(false)]))
    let plain = try #require(try syntheticProfile().json.objectValue)
    #expect(plain["corners"] == nil)
  }

  @Test func initDefaultsTheSchemaToZeroPointFiveForCorners() throws {
    let base = try syntheticProfile()
    let p = Profile(
      id: "x", key: base.key, fingerprint: base.fingerprint, contour: base.contour, status: .seed, scope: .model,
      corners: PanelCorners())
    #expect(p.schema == Profile.cornersSchemaVersion && p.schema == "0.5")
    #expect(Profile.supportedSchemaVersions.contains("0.5") && Profile.schemaVersion == "0.3")
  }

  @Test func measuredCornerWithoutMethodIsRefusedByName() throws {
    let p = try syntheticCornersProfile(id: "x", methodMissing: true)
    let found = try problems(p)
    #expect(found.count == 1 && named(found, "corner-method-missing"), "\(found)")
    let r = try validateProfile(bytes: try p.fileBytes())
    #expect(r.profile != nil && r.problems.count == 1 && named(r.problems, "corner-method-missing"), "\(r.problems)")
    // an unmeasured corner needs no method
    #expect(try problems(try syntheticCornersProfile()) == [])
  }

  @Test(arguments: [ProfileStatus.measured, .corroborated, .validated])
  func handFitCornerStaysASeed(_ status: ProfileStatus) throws {
    var p = try syntheticCornersProfile()
    var corner = try #require(p.corners?.topLeft.measuredCorner)
    corner.status = status
    p.corners?.topLeft = .measured(corner)
    let found = try problems(p)
    #expect(found.count == 1 && named(found, "corner-status-exceeds-method"), "\(found)")
    corner.status = .seed
    p.corners?.topLeft = .measured(corner)
    #expect(try problems(p) == [])
  }

  @Test func cornerOutlineSpacingIsCapped() throws {
    var p = try syntheticCornersProfile()
    var corner = try #require(p.corners?.bottomLeft.measuredCorner)
    corner.outline.remove(at: 10)
    corner.outline.remove(at: 10)
    corner.outline.remove(at: 10)
    p.corners?.bottomLeft = .measured(corner)
    let found = try problems(p)
    #expect(found.count == 1 && named(found, "corner-outline-spacing"), "\(found)")
  }

  @Test(arguments: ["0.2", "0.3", "0.4"])
  func cornersNeedSchema05(_ schema: String) throws {
    var p = try syntheticCornersProfile()
    p.schema = schema
    #expect(named(try problems(p), "corners-need-schema-0.5"))
    // the schema states the same rule, and the named problem still comes first
    let r = try report(try syntheticCornersProfile()) { $0["schema"] = .string(schema) }
    #expect(r.profile == nil && r.problems.contains { $0.hasPrefix("/:") }, "\(r.problems)")
    #expect(named(r.problems, "corners-need-schema-0.5") && r.problems[0].hasPrefix("corners-need-schema-0.5:"))
    // cutout and panel are allowed in 0.5
    let hole = try syntheticHoleProfile()
    let atFive = try report(hole) { $0["schema"] = .string("0.5") }
    #expect(!atFive.problems.contains { $0.hasPrefix("/") }, "\(atFive.problems)")
  }

  @Test func schemaRefusesMalformedCorners() throws {
    let p = try syntheticCornersProfile()
    func refused(_ label: String, _ edit: (inout [String: JSONValue]) -> Void) throws {
      let r = try report(p) { doc in
        var corners = doc["corners"]!.objectValue!
        edit(&corners)
        doc["corners"] = .object(corners)
      }
      #expect(r.profile == nil && r.problems.contains { $0.hasPrefix("/") }, "\(label): \(r.problems)")
    }
    try refused("missing corner") { $0["topLeft"] = nil }
    try refused("unknown corner") { $0["middle"] = .object(["measured": .bool(false)]) }
    try refused("unmeasured with outline") {
      $0["topRight"] = .object(["measured": .bool(false), "outline": .array([])])
    }
    try refused("measured without outline") {
      $0["topRight"] = .object([
        "measured": .bool(true), "method": .string("probe"), "status": .string("seed"),
        "error": .object(["max95": .null]),
      ])
    }
    try refused("measured with one vertex") {
      $0["topRight"] = .object([
        "measured": .bool(true), "method": .string("probe"), "status": .string("seed"),
        "error": .object(["max95": .null]),
        "outline": .array([.object(["x": .number(0), "y": .number(0), "sigma": .null])]),
      ])
    }
    try refused("unknown method") {
      var c = $0["bottomLeft"]!.objectValue!
      c["method"] = .string("by-feel")
      $0["bottomLeft"] = .object(c)
    }
    try refused("negative error") {
      var c = $0["bottomLeft"]!.objectValue!
      c["error"] = .object(["max95": .number(-1)])
      $0["bottomLeft"] = .object(c)
    }
    // a measured corner with no method is well formed for the schema: the named rule refuses it
    let noMethod = try report(p) { doc in
      var corners = doc["corners"]!.objectValue!
      var c = corners["bottomLeft"]!.objectValue!
      c["method"] = nil
      corners["bottomLeft"] = .object(c)
      doc["corners"] = .object(corners)
    }
    #expect(noMethod.profile != nil && !noMethod.problems.contains { $0.hasPrefix("/") }, "\(noMethod.problems)")
  }
}
