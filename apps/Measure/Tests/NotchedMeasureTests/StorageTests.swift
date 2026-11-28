import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

/// Storage keeps one process-wide root, so the tests that point it at a folder run one at a time.
@Suite(.serialized) struct StorageTests {
  private func withRoot<T>(_ body: () throws -> T) throws -> T {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("measure-\(UUID().uuidString)")
    Storage.rootOverride = dir
    defer {
      Storage.rootOverride = nil
      try? FileManager.default.removeItem(at: dir)
    }
    return try body()
  }

  private let key = ProfileKey(
    modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)

  private func seed(id: String, method: MeasurementMethod = .probe, sigma: Double? = 0.5) throws -> Profile {
    // a 368 × 64 px box on the top border, clockwise, vertices 0.2 px apart
    let corners = [(1328.0, 0.0), (1696.0, 0.0), (1696.0, 64.0), (1328.0, 64.0)]
    var contour: [ContourVertex] = []
    for (i, a) in corners.enumerated() {
      let b = corners[(i + 1) % corners.count]
      let steps = Int(((b.0 - a.0).magnitude + (b.1 - a.1).magnitude) / 0.2)
      for k in 0..<steps {
        let t = Double(k) / Double(steps)
        contour.append(ContourVertex(x: a.0 + (b.0 - a.0) * t, y: a.1 + (b.1 - a.1) * t, sigma: sigma))
      }
    }
    return try Profile(
      id: id, key: key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2), contour: contour, status: .seed,
      scope: .device,
      measurements: [Measurement(method: method, version: "0.1.0", date: "2026-11-07", contributor: "t")]
    ).sealed()
  }

  @Test func firstSaveHasNothingToKeep() throws {
    try withRoot {
      try Storage.saveSeed(try seed(id: "first"))
      #expect(FileManager.default.fileExists(atPath: Storage.seedURL(key).path))
      #expect(!FileManager.default.fileExists(atPath: previousURL(of: Storage.seedURL(key)).path))
    }
  }

  /// A new probe replaces the seed and keeps the one before it, one generation deep.
  @Test func replacingASeedKeepsOneGeneration() throws {
    try withRoot {
      let a = try seed(id: "a")
      let b = try seed(id: "b")
      let c = try seed(id: "c")
      try Storage.saveSeed(a)
      try Storage.saveSeed(b)
      let previous = previousURL(of: Storage.seedURL(key))
      #expect(previous.lastPathComponent == "Test1,1-3024x1964.previous.json")
      #expect(try loadProfile(atPath: previous.path).id == "a")
      #expect(Storage.loadSeed(key)?.id == "b")
      try Storage.saveSeed(c)
      #expect(try loadProfile(atPath: previous.path).id == "b")
      #expect(Storage.loadSeed(key)?.id == "c")
    }
  }

  /// A hand-fit seed, with null sigmas, loads as the seed and is replaced like any other.
  @Test func aHandFitSeedLoadsAsTheSeed() throws {
    try withRoot {
      let handFit = try seed(id: "hand", method: .handFit, sigma: nil)
      try Storage.saveSeed(handFit)
      let loaded = try #require(Storage.loadSeed(key))
      #expect(loaded == handFit)
      #expect(loaded.measurements.first?.method == .handFit)
      #expect(loaded.contour.allSatisfy { $0.sigma == nil })
      try Storage.saveSeed(try seed(id: "probe"))
      #expect(try loadProfile(atPath: previousURL(of: Storage.seedURL(key)).path) == handFit)
    }
  }

  /// A none or hole seed is valid but cannot start a session: it is not loaded, and the reason names its kind.
  @Test func onlyANotchSeedIsLoaded() throws {
    try withRoot {
      let notch = try seed(id: "notch")
      var none = notch
      none.contour = []
      none.status = .reported
      none.measurements = [Measurement(method: .reported, version: "0.1.0", date: "2026-11-07", contributor: "t")]
      none.cutout = .noOpening
      none.schema = Profile.cutoutSchemaVersion
      var hole = notch
      hole.cutout = .hole(.topEdge)
      hole.schema = Profile.cutoutSchemaVersion
      #expect(Storage.seedRefusal(key) == nil)
      for (p, kind) in [(none, "none"), (hole, "hole")] {
        try Storage.saveSeed(try p.sealed())
        #expect(Storage.loadSeed(key) == nil, "\(kind)")
        #expect(Storage.seedRefusal(key)?.contains("cutout kind \(kind)") == true, "\(kind)")
      }
      try Storage.saveSeed(notch)
      #expect(Storage.loadSeed(key)?.id == "notch" && Storage.seedRefusal(key) == nil)
    }
  }
}

@Suite(.serialized) struct PanelStorageTests {
  private let key = ProfileKey(
    modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)
  private let other = ProfileKey(
    modelIdentifier: "Test2,1", panelWidth: 3456, panelHeight: 2234, displayVendor: 1552, displayProduct: 41227)

  private func withRoot<T>(_ body: () throws -> T) throws -> T {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("measure-\(UUID().uuidString)")
    Storage.rootOverride = dir
    defer {
      Storage.rootOverride = nil
      try? FileManager.default.removeItem(at: dir)
    }
    return try body()
  }

  /// A description saved for one display comes back for it and for no other; a file that does not decode is refused
  /// and nothing is written.
  @Test func aPanelDescriptionRoundTripsPerDisplay() throws {
    try withRoot {
      let digest = "sha256:" + String(repeating: "ab", count: 32)
      let text =
        #"{"technology":"lcd","subpixelLayout":{"name":"rgb-stripe","verification":"photo","photoDigest":"\#(digest)"}}"#
      let saved = try Storage.savePanel(Array(text.utf8), key: key)
      #expect(Storage.loadPanel(key) == saved)
      #expect(saved.subpixelLayout == PanelSubpixelLayout(name: "rgb-stripe", verification: .photo(digest: digest)))
      #expect(Storage.loadPanel(other) == nil)
      #expect(throws: NotchedError.self) { try Storage.savePanel(Array(#"{"technology":"crt"}"#.utf8), key: other) }
      #expect(!FileManager.default.fileExists(atPath: Storage.panelURL(other).path))
      #expect(throws: NotchedError.self) { try Storage.savePanel(Array("{}".utf8), key: key) }
      #expect(Storage.loadPanel(key) == saved, "a refused file leaves the saved one")
    }
  }

  @Test func theReportLineStatesTheVerification() {
    #expect(panelLine(nil).contains("choose a panel description"))
    let none = PanelConstruction(
      technology: .oled, subpixelLayout: PanelSubpixelLayout(name: "pentile", verification: .none))
    #expect(panelLine(none) == "Panel: pentile, not verified by a photo")
    let photo = PanelConstruction(
      technology: .lcd,
      subpixelLayout: PanelSubpixelLayout(
        name: "rgb-stripe", verification: .photo(digest: "sha256:" + String(repeating: "cd", count: 32))))
    #expect(panelLine(photo) == "Panel: rgb-stripe, verified by photo cdcdcdcdcdcd")
  }
}
