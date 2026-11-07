import Foundation
import NotchFitCore
import NotchedCore
import Testing

@Suite struct HandFitProfileTests {
  private func make(_ f: HandFit = fit(corner: 20, shoulder: 8)) throws -> Profile {
    try f.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "iamramtin")
  }

  @Test func validatesAsASeedUnderSchema03() throws {
    let p = try make()
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.ok, "\(report.problems)")
    #expect(p.schema == "0.3" && p.status == .seed && p.scope == .device)
    #expect(p.id == "Mac17,2-3024x1964-hand-fit-2026-11-07")
    #expect(try p.computedDigest() == p.digest)
  }

  @Test func recordsOnlyAHandFit() throws {
    let p = try make()
    #expect(
      p.measurements == [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "iamramtin")])
    #expect(p.alignment == .none && p.instrumentVerification == .none)
    #expect(p.evidenceDigest == nil && p.observer == nil && p.parallax == nil && p.coverage == nil)
    #expect(p.measurements.allSatisfy { $0.method != .probe && $0.method != .rowMask })
  }

  @Test func sigmaAndErrorAreNull() throws {
    let p = try make()
    #expect(p.contour.allSatisfy { $0.sigma == nil })
    #expect(p.error == ProfileError())
    let text = String(decoding: try p.fileBytes(), as: UTF8.self)
    #expect(text.contains(#""sigma": null"#) && !text.contains(#""sigma": 0"#))
    #expect(text.contains(#""error": {"contourMax95Corner": null, "contourMax95Straight": null, "coverageRMS": null}"#))
  }

  @Test func isRefusedAtMeasuredOrAbove() throws {
    for status in [ProfileStatus.measured, .corroborated, .validated] {
      var p = try make()
      p.status = status
      let report = try validateProfile(bytes: try p.sealed().fileBytes())
      #expect(!report.ok, "\(status)")
    }
  }

  @Test func theContourIsTheFitsOutline() throws {
    let f = fit(corner: 20, shoulder: 8)
    let p = try make(f)
    #expect(p.contour.count == f.shape.contour().count)
    #expect(p.contour.first.map { $0.x == 1320 && $0.y == 0 } == true)
    #expect(abs(signedArea(p.polygon) - abs(signedArea(f.shape.contour()))) < 0.01)
  }

  @Test func theFileIsMirroredAbout1512() throws {
    let p = try make()
    let points = Set(p.contour.map { "\($0.x),\($0.y)" })
    for v in p.contour { #expect(points.contains("\(3024 - v.x),\(v.y)"), "\(v)") }
  }

  @Test func aFitForAnotherPanelIsRefused() {
    let other = ProfileKey(
      modelIdentifier: "Mac15,6", panelWidth: 3456, panelHeight: 2234, displayVendor: 1552, displayProduct: 1)
    #expect(throws: NotchedError.self) {
      try fit().profile(key: other, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x")
    }
  }

  @Test func handlesFollowTheSchema() {
    for ok in ["iamramtin", "a", "A_b-9", String(repeating: "x", count: 39)] { #expect(isValidHandle(ok), "\(ok)") }
    for bad in ["", "_a", "-a", "a b", "a@b.com", String(repeating: "x", count: 40)] {
      #expect(!isValidHandle(bad), "\(bad)")
    }
  }
}
