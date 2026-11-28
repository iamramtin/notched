import Foundation
import NotchedCore
import Testing

@Suite struct KeepingPreviousTests {
  private func folder() -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("previous-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  @Test func previousFileNameKeepsTheExtension() {
    let url = URL(fileURLWithPath: "/tmp/seeds/Mac17,2-3024x1964.json")
    #expect(previousURL(of: url).path == "/tmp/seeds/Mac17,2-3024x1964.previous.json")
  }

  @Test func oneGenerationIsKept() throws {
    let dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("seed.json")
    let previous = previousURL(of: url)
    try writeKeepingPrevious(Array("one".utf8), to: url)
    #expect(!FileManager.default.fileExists(atPath: previous.path))
    try writeKeepingPrevious(Array("two".utf8), to: url)
    #expect(try String(contentsOf: url, encoding: .utf8) == "two")
    #expect(try String(contentsOf: previous, encoding: .utf8) == "one")
    try writeKeepingPrevious(Array("three".utf8), to: url)
    #expect(try String(contentsOf: url, encoding: .utf8) == "three")
    #expect(try String(contentsOf: previous, encoding: .utf8) == "two")
  }
}

/// A hand-fit seed has no sigmas, and starts an observer session like any other seed.
@Suite struct HandFitSeedSessionTests {
  @Test func aSessionStartsFromAHandFitSeed() throws {
    var p = try syntheticProfile()
    p.contour = p.contour.map { ContourVertex(x: $0.x, y: $0.y, sigma: nil) }
    p.measurements = [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "test")]
    p.scope = .device
    let seed = try validatedSeed(p.sealed())
    let plan = try samplePlan(
      contour: seed.polygon, panelWidth: seed.key.panelWidth, panelHeight: seed.key.panelHeight)
    #expect(!plan.isEmpty)
    let header = SessionHeader(
      date: "2026-11-07", observer: "test", simulated: false, glass: .glossy, alignment: .reflection,
      colourProfile: "test", key: seed.key, fingerprint: seed.fingerprint, start: seed.polygon, plan: plan, seed: 1)
    var run = try ObserverRun(header: header)
    #expect(run.next() != nil)
  }

  private func validatedSeed(_ p: Profile) throws -> Profile {
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.ok, "\(report.problems)")
    return try #require(report.profile)
  }
}

@Suite struct SeedFileNameTests {
  private let key = ProfileKey(
    modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)

  /// A hole's seed has a file of its own, so it never takes the place of a display's notch seed.
  @Test func eachKindHasItsOwnFile() {
    #expect(seedFileName(key, kind: .notch) == "Mac17,2-3024x1964.json")
    #expect(seedFileName(key, kind: .hole) == "Mac17,2-3024x1964.hole.json")
    #expect(seedFileName(key, kind: .noCutout) == nil, "a display with no cut-out has no seed")
  }
}
