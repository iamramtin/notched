import Foundation
import Notched
import NotchedCore
import NotchedProfiles
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The synthetic seed vector: a 368×64 px notch at x 1328 on a 3024×1964 panel, key Test1,1. Not a measurement.
private func syntheticSeed() throws -> Profile {
  try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
}

/// `profile` promoted to `status` in memory and sealed again. For tests only: the geometry is the seed's.
private func promoted(_ profile: Profile, to status: ProfileStatus, error: Double) throws -> Profile {
  var p = profile
  p.id = "test-\(status.rawValue)-\(error)"
  p.status = status
  p.error = ProfileError(contourMax95Straight: error / 2, contourMax95Corner: error)
  p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: "2026-11-04", contributor: "test")]
  p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  return try p.sealed()
}

private let key = ProfileKey(
  modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)

/// 3024×1964 panel at 1512×982 pt, reporting a 184×32 pt notch at x 664 pt.
private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)
private let reported = Rect<DisplayPoints>(x: 664, y: 0, width: 184, height: 32)

private func bounds(_ loops: [[CGPoint]]) -> CGRect? {
  let all = loops.flatMap { $0 }
  guard let first = all.first else { return nil }
  return all.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
}

private func close(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 1e-6) -> Bool { abs(a - b) <= tolerance }

private func close(_ a: CGRect, _ b: CGRect, _ tolerance: CGFloat = 1e-6) -> Bool {
  close(a.minX, b.minX, tolerance) && close(a.minY, b.minY, tolerance) && close(a.width, b.width, tolerance)
    && close(a.height, b.height, tolerance)
}

@Suite struct ScreenShapeTests {
  @Test func withoutAProfileTheShapeIsTheReportedRectangleInPoints() throws {
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true)
    #expect(shape.cutout == .notch)
    #expect(shape.trust == .systemReported)
    #expect(shape.profileID == nil && shape.profileDigest == nil)
    #expect(shape.size == CGSize(width: 1512, height: 982))
    let box = try #require(bounds(shape.cutoutOutline()))
    #expect(close(box, CGRect(x: 664, y: 0, width: 184, height: 32)))
    // AppKit global coordinates: y up from the bottom of a 982 pt screen
    #expect(close(shape.cutoutRect, CGRect(x: 664, y: 950, width: 184, height: 32)))
  }

  @Test func noReportedNotchIsNoCutoutAndEmptyGeometry() {
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: nil, profiles: [], allowSeed: true)
    #expect(shape.cutout == .none && shape.trust == .systemReported)
    #expect(shape.cutoutOutline().isEmpty && shape.cutoutRect == .zero)
    #expect(shape.coverageAlpha(width: 30, height: 20).allSatisfy { $0 == 0 })
  }

  @Test func aSeedGivesTheOutlineOnlyWhenAllowedAndIsLabelledSeed() throws {
    let seed = try syntheticSeed()
    let allowed = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [seed], allowSeed: true)
    #expect(allowed.trust == .seed && allowed.profileID == seed.id && allowed.profileDigest == seed.digest)
    let refused = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [seed], allowSeed: false)
    #expect(refused.trust == .systemReported && refused.profileID == nil)
  }

  @Test func aMeasuredProfileBeatsASeedAndCarriesItsError() throws {
    let seed = try syntheticSeed()
    let measured = try promoted(seed, to: .measured, error: 0.4)
    let shape = ScreenShape(
      key: key, geometry: geometry, reportedNotch: reported, profiles: [seed, measured], allowSeed: true)
    #expect(shape.trust == .measured(errorPixels: 0.4))
    #expect(shape.profileID == measured.id)
  }

  @Test func trustIsOrdered() {
    #expect(ScreenShape.Trust.systemReported < .seed)
    #expect(ScreenShape.Trust.seed < .measured(errorPixels: 5))
    #expect(ScreenShape.Trust.measured(errorPixels: 2) < .measured(errorPixels: 0.5))
  }

  @Test func anOutsetGrowsTheOutlineByThatManyPoints() throws {
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true)
    let base = try #require(bounds(shape.cutoutOutline()))
    let grown = try #require(bounds(shape.cutoutOutline(outset: 3)))
    #expect(close(grown, CGRect(x: base.minX - 3, y: grown.minY, width: base.width + 6, height: grown.height), 0.01))
    #expect(close(grown.maxY, base.maxY + 3, 0.01))
    #expect(!shape.cutoutRingOutline(inner: 3, outer: 7).isEmpty)
  }

  @Test func coverageOfTheReportedRectangleIsItsArea() {
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true)
    let alpha = shape.coverageAlpha(width: 3024, height: 1964)
    #expect(alpha.count == 3024 * 1964)
    let total = alpha.reduce(0) { $0 + Int($1) }
    let expected: Int = 368 * 64 * 255
    #expect(total == expected)
    let inside = alpha[10 * 3024 + 1400]
    let outside = alpha[10 * 3024 + 100]
    #expect(inside == 255 && outside == 0)
  }

  @Test func coverageOfAProfileFollowsItsRaster() throws {
    let seed = try syntheticSeed()
    let shape = ScreenShape(key: key, geometry: geometry, reportedNotch: reported, profiles: [seed], allowSeed: true)
    let alpha = shape.coverageAlpha(width: 1512, height: 982)
    let covered = Double(alpha.reduce(0) { $0 + Int($1) }) / 255
    let rectangle: Double = 368 * 64 / 4
    #expect(covered > rectangle * 0.8, "\(covered)")
    #expect(covered < rectangle * 1.05, "\(covered)")
  }

  @Test func aPublishedModelIsFoundWithoutAScreen() throws {
    let profile = try #require(BundledProfiles.all.first { $0.key.modelIdentifier == "Mac17,2" })
    let shape = try #require(ScreenShape.model("Mac17,2"))
    #expect(shape.cutout == .notch && shape.profileID == profile.id)
    #expect(shape.trust == (profile.status == .seed ? .seed : shape.trust))
    #expect(shape.size == CGSize(width: 1512, height: 982))
    let scaled = try #require(ScreenShape.model("Mac17,2", mode: CGSize(width: 3456, height: 2234)))
    #expect(scaled.size == CGSize(width: 1728, height: 1117))
    #expect(!scaled.cutoutOutline().isEmpty)
  }

  private func catalogue(_ expected: CutoutKind?) -> ModelCatalogue {
    let source = ModelCatalogue.Source(
      id: "s1", publisher: "P", title: "T", dated: nil, read: "2026-12-01", supports: "x", url: "https://example.com")
    return ModelCatalogue(
      sources: [source],
      models: [
        ModelCatalogue.Model(
          modelIdentifier: "Test1,1", name: "One", identifierSources: ["s1"],
          expectedCutout: expected.map { .init(kind: $0, sources: ["s1"]) })
      ])
  }

  @Test func aModelTheCatalogueStatesHasNoCutoutIsNoneAndMeasured() {
    let shape = ScreenShape(
      key: key, geometry: geometry, reportedNotch: nil, profiles: [], allowSeed: true, catalogue: catalogue(.noCutout))
    #expect(shape.cutout == .none && shape.trust == .measured(errorPixels: 0))
    #expect(!shape.hasCutout && shape.safeAreaTop == 0)
    #expect(shape.profileID == nil && shape.cutoutOutline().isEmpty)
  }

  @Test func noStatementKeepsNoCutoutSystemReported() {
    for expected in [nil, CutoutKind.notch] {
      let shape = ScreenShape(
        key: key, geometry: geometry, reportedNotch: nil, profiles: [], allowSeed: true, catalogue: catalogue(expected))
      #expect(shape.cutout == .none && shape.trust == .systemReported && shape.safeAreaTop == 0)
    }
  }

  @Test func aReportedNotchBeatsTheCatalogueAndHasASafeArea() {
    let shape = ScreenShape(
      key: key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true,
      catalogue: catalogue(.noCutout))
    #expect(shape.hasCutout && shape.trust == .systemReported)
    #expect(close(shape.safeAreaTop, 32))
  }

  @Test func anUnknownModelIsNil() {
    #expect(ScreenShape.model("Nope1,1") == nil)
  }
}
