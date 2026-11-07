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
}

@Suite struct ProfileTests {
  @Test(arguments: ProfileStatus.allCases)
  func sealedProfileValidates(_ status: ProfileStatus) throws {
    var p = try syntheticProfile(status: status)
    if status >= .corroborated {
      p.measurements.append(
        Measurement(method: .photometry, version: "0.0.0", date: "2026-11-04", contributor: "test"))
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
    // Shot's area resampling spreads a partial row's coverage over the whole row's height, so compare scaled modes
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
