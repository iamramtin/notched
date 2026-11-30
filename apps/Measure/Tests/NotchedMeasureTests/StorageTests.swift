import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

/// A notch seed: a 368 × 64 px box on the top border.
func notchSeedProfile(key: ProfileKey, id: String, method: MeasurementMethod = .probe, sigma: Double? = 0.5) throws
  -> Profile
{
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

/// Runs `body` with Storage pointed at a new temporary folder, removed afterwards. The folder is bound to this task
/// alone, so tests that run at the same time never share one and none reaches the real Application Support folder.
func withTemporaryStorageRoot<T>(_ body: () throws -> T) throws -> T {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("measure-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: dir) }
  return try Storage.$rootOverride.withValue(dir, operation: body)
}

struct StorageTests {
  private func withRoot<T>(_ body: () throws -> T) throws -> T { try withTemporaryStorageRoot(body) }

  private let key = ProfileKey(
    modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)

  private func seed(id: String, method: MeasurementMethod = .probe, sigma: Double? = 0.5) throws -> Profile {
    try notchSeedProfile(key: key, id: id, method: method, sigma: sigma)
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

  /// A hole seed is valid but cannot start a session from the notch's file: it is not loaded, and the reason names its
  /// kind. A none seed is invalid (validation refuses kind none), so it is not loaded and has no refusal to name.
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
        if kind == "none" {
          #expect(Storage.seedRefusal(key) == nil, "\(kind): invalid, so not refused by kind")
        } else {
          #expect(Storage.seedRefusal(key)?.contains("cutout kind \(kind)") == true, "\(kind)")
        }
      }
      try Storage.saveSeed(notch)
      #expect(Storage.loadSeed(key)?.id == "notch" && Storage.seedRefusal(key) == nil)
    }
  }
}

/// The hole seed: its own file beside the notch seed's, never read in its place. Part of StorageTests, whose tests run
/// one at a time because they share the storage root.
extension StorageTests {
  /// A circle of radius 20 at (1512, 60), clockwise, as a hole seed.
  private func holeSeed(id: String) throws -> Profile {
    let n = 800
    let contour = (0..<n).map { k -> ContourVertex in
      let a = -Double.pi / 2 + 2 * Double.pi * Double(k) / Double(n)
      return ContourVertex(x: 1512 + 20 * cos(a), y: 60 + 20 * sin(a), sigma: nil)
    }
    return try Profile(
      id: id, key: key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2), contour: contour, status: .seed,
      scope: .device,
      measurements: [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "t")],
      cutout: .hole(.interior)
    ).sealed()
  }

  /// Writes a profile where NotchFit saves a hole fit: `<model>-<w>x<h>.hole.json`.
  private func saveHole(_ p: Profile) throws {
    try Storage.ensure()
    try Data(try p.fileBytes()).write(to: Storage.seedURL(key, kind: .hole))
  }

  @Test func theHoleSeedIsReadFromItsOwnFile() throws {
    try withRoot {
      let hole = try holeSeed(id: "hole")
      try saveHole(hole)
      #expect(Storage.seedURL(key, kind: .hole).lastPathComponent == "Test1,1-3024x1964.hole.json")
      let problems = try validateProfile(bytes: try hole.fileBytes()).problems
      #expect(problems.isEmpty, "\(problems)")
      #expect(Storage.loadSeed(key, kind: .hole) == hole)
      #expect(Storage.loadSeed(key) == nil, "the notch's file is empty")
      #expect(Storage.seedRefusal(key, kind: .hole) == nil)
    }
  }

  @Test func theNotchSeedFileIsUntouchedByAHoleSeed() throws {
    try withRoot {
      let notch = try notchSeedProfile(key: key, id: "notch")
      try Storage.saveSeed(notch)
      let before = try Data(contentsOf: Storage.seedURL(key))
      try saveHole(try holeSeed(id: "hole"))
      #expect(try Data(contentsOf: Storage.seedURL(key)) == before)
      #expect(Storage.loadSeed(key)?.id == "notch" && Storage.loadSeed(key, kind: .hole)?.id == "hole")
    }
  }

  @Test func aNotchInTheHoleFileIsRefused() throws {
    try withRoot {
      try Storage.ensure()
      let notch = try notchSeedProfile(key: key, id: "notch")
      try Data(try notch.fileBytes()).write(to: Storage.seedURL(key, kind: .hole))
      #expect(Storage.loadSeed(key, kind: .hole) == nil)
      #expect(Storage.seedRefusal(key, kind: .hole)?.contains("cutout kind notch") == true)
    }
  }

  @Test func availableSeedKindsFollowTheFiles() throws {
    #expect(Storage.availableSeedKinds(notch: true, hole: false) == [.notch])
    #expect(Storage.availableSeedKinds(notch: true, hole: true) == [.notch, .hole])
    #expect(Storage.availableSeedKinds(notch: false, hole: true) == [.hole])
    try withRoot {
      #expect(Storage.availableSeedKinds(key).isEmpty)
      try saveHole(try holeSeed(id: "hole"))
      #expect(Storage.availableSeedKinds(key) == [.hole])
      try Storage.saveSeed(try notchSeedProfile(key: key, id: "notch"))
      #expect(Storage.availableSeedKinds(key) == [.notch, .hole])
    }
  }

  /// A chosen hole seed that is not saved falls back to the notch; every other choice stands.
  @Test func theSeedKindFallsBackToTheNotch() {
    #expect(Storage.settledSeedKind(chosen: .hole, available: [.notch]) == .notch)
    #expect(Storage.settledSeedKind(chosen: .hole, available: []) == .notch)
    #expect(Storage.settledSeedKind(chosen: .hole, available: [.notch, .hole]) == .hole)
    #expect(Storage.settledSeedKind(chosen: .hole, available: [.hole]) == .hole)
    #expect(Storage.settledSeedKind(chosen: .notch, available: [.hole]) == .notch)
  }

  /// A display with no reported notch blocks only a notch seed; its message points to the Seed picker only when the
  /// picker is shown, that is when a hole seed is saved.
  @Test func noReportedNotchGatesOnlyTheNotchSeed() {
    let file = "Test1,1-3024x1964.hole.json"
    #expect(Storage.noNotchProblem(chosen: .hole, available: [.hole], holeFile: file) == nil)
    let withHole = Storage.noNotchProblem(chosen: .notch, available: [.hole], holeFile: file)
    #expect(withHole?.contains("under Seed") == true)
    let without = Storage.noNotchProblem(chosen: .notch, available: [], holeFile: file)
    #expect(without?.contains("under Seed") == false)
    #expect(without?.contains(file) == true)
    #expect(Storage.noNotchProblem(chosen: .notch, available: [.notch], holeFile: file)?.contains(file) == true)
  }

  /// A session that cannot start from a hole seed is not told to probe, which a hole disables.
  @Test func aFailedStartAdvisesByKind() {
    let file = "Test1,1-3024x1964.hole.json"
    let notch = Storage.sessionStartMessage(reason: "r", kind: .notch, holeFile: file)
    #expect(
      notch.contains("Probe again") && notch.contains("row-mask file")
        && notch.hasPrefix("The session could not start: r.")
    )
    let hole = Storage.sessionStartMessage(reason: "r", kind: .hole, holeFile: file)
    #expect(hole.contains(file) && !hole.contains("Probe") && !hole.contains("row-mask"))
    #expect(hole.hasPrefix("The session could not start: r."))
  }

  @MainActor @Test func aHoleSessionNamesTheHole() throws {
    let plan = try samplePlan(
      contour: try holeSeed(id: "h").polygon, panelWidth: 3024, panelHeight: 1964)
    let v = try #require(plan.first { $0.task == .matching })
    #expect(TaskRunner.cardText(for: v, hole: true).contains("the hole"))
    #expect(!TaskRunner.cardText(for: v, hole: true).contains("notch"))
    #expect(TaskRunner.hint(for: v, hole: true).contains("at the hole"))
    #expect(TaskRunner.cardText(for: v).contains("notch"), "a notch session's text is unchanged")
    let calibration = try #require(plan.first { $0.task == .matchingCalibration })
    #expect(TaskRunner.hint(for: calibration, hole: true).contains("at the hole"))
  }
}

extension StorageTests {
  @Suite struct PanelStorageTests {
    private let key = ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)
    private let other = ProfileKey(
      modelIdentifier: "Test2,1", panelWidth: 3456, panelHeight: 2234, displayVendor: 1552, displayProduct: 41227)

    private func withRoot<T>(_ body: () throws -> T) throws -> T { try withTemporaryStorageRoot(body) }

    /// A description saved for one display comes back for it and for no other; a file that does not decode is refused
    /// and nothing is written.
    @Test func aPanelDescriptionRoundTripsPerDisplay() throws {
      try withRoot {
        let digest = "sha256:" + String(repeating: "ab", count: 32)
        let text =
          #"{"technology":"lcd","subpixelLayout":{"name":"rgb-stripe","verification":"photo","photoDigest":"\#(digest)"}}"#
        let saved = try Storage.savePanel(Array(text.utf8), key: key)
        #expect(try Storage.loadPanel(key) == saved)
        #expect(saved.subpixelLayout == PanelSubpixelLayout(name: "rgb-stripe", verification: .photo(digest: digest)))
        #expect(try Storage.loadPanel(other) == nil)
        #expect(throws: NotchedError.self) { try Storage.savePanel(Array(#"{"technology":"crt"}"#.utf8), key: other) }
        #expect(!FileManager.default.fileExists(atPath: Storage.panelURL(other).path))
        #expect(throws: NotchedError.self) { try Storage.savePanel(Array("{}".utf8), key: key) }
        #expect(try Storage.loadPanel(key) == saved, "a refused file leaves the saved one")
      }
    }

    /// A saved file that no longer decodes is reported, not read as "no layout stated"; no file is nil.
    @Test func aSavedDescriptionThatDoesNotDecodeIsReported() throws {
      try withRoot {
        try Storage.ensure()
        try Data(#"{"technology":"crt"}"#.utf8).write(to: Storage.panelURL(key))
        do {
          _ = try Storage.loadPanel(key)
          Issue.record("loaded an undecodable file")
        } catch let e as NotchedError {
          #expect(e.code == .file && e.message.hasPrefix("panel description: "))
        }
        #expect(try Storage.loadPanel(other) == nil)
      }
    }

    @Test func theReportLineNamesAProblemWithTheSavedDescription() {
      let line = panelLine(nil, problem: "panel description: has an unknown technology")
      #expect(line.contains("not used") && line.contains("unknown technology"))
      #expect(!line.contains("no layout stated"))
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

  /// A blocked report has no profile; its kind then comes from its estimates' segments.
  @Test func aBlockedReportKeepsItsKind() {
    #expect(cutoutKind(profileKind: nil, segments: [.holeTop, .holeArcLeft]) == .hole)
    #expect(cutoutKind(profileKind: nil, segments: [.sideLeft, .bottom]) == .notch)
    #expect(cutoutKind(profileKind: nil, segments: []) == .notch)
    #expect(cutoutKind(profileKind: .hole, segments: [.sideLeft]) == .hole)
  }

  /// A hole's report draws no reported notch rectangle and states no panel-centre line.
  @Test func aHoleReportStatesNoNotchFacts() {
    let c = Interval(value: 1512, lower: 1511.5, upper: 1512.5)
    #expect(drawsNotchFacts(kind: .notch) && drawsNotchFacts(kind: nil))
    #expect(!drawsNotchFacts(kind: .hole))
    #expect(centreLine(c, centredP: 0.25, kind: .notch).contains("centred on the panel: p 0.250"))
    #expect(!centreLine(c, centredP: 0.25, kind: .hole).contains("centred"))
    #expect(centreLine(c, centredP: 0.25, kind: .hole) == "Centre 1512.000 px, 95% 1511.500 to 1512.500")
  }
}

/// The storage root is bound per test, so the suites that use it can run together without sharing a folder.
extension StorageTests {
  /// Many tasks each save a seed under their own temporary root at the same time: each reads back only its own, and
  /// none of their `Parallel` seeds reaches the real Application Support folder. This looks for this test's own names
  /// only; a check of the whole folder runs outside the test process, before it starts and after it exits.
  @Test func storageTestsRunTogetherAgainstTheirOwnRoots() async throws {
    let count = 8
    #expect(Storage.rootOverride == nil)
    let found = await withTaskGroup(of: [String].self) { group in
      for i in 0..<count {
        group.addTask {
          let key = ProfileKey(
            modelIdentifier: "Parallel\(i),1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552,
            displayProduct: 41227)
          do {
            return try withTemporaryStorageRoot {
              try Storage.saveSeed(try notchSeedProfile(key: key, id: "p\(i)"))
              let inside = Storage.root.path.hasPrefix(FileManager.default.temporaryDirectory.path)
              let names = (try? FileManager.default.contentsOfDirectory(atPath: Storage.seeds.path)) ?? []
              return [inside ? "temp" : "real", Storage.loadSeed(key)?.id ?? "none"] + names
            }
          } catch {
            return ["error \(error)"]
          }
        }
      }
      var all: [[String]] = []
      for await one in group { all.append(one) }
      return all
    }
    #expect(found.count == count)
    for one in found {
      #expect(one.count == 3 && one[0] == "temp" && one[1].hasPrefix("p"), "\(one)")
      #expect(one[2].hasPrefix("Parallel"), "only its own seed is in its folder: \(one)")
    }
    #expect(Set(found.map { $0[1] }).count == count, "every task read back its own seed")
    let realSeeds = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Notched Measure/seeds", isDirectory: true)
    let leaked = ((try? FileManager.default.contentsOfDirectory(atPath: realSeeds.path)) ?? [])
      .filter { $0.hasPrefix("Parallel") }
    #expect(leaked.isEmpty, "seeds reached the real folder: \(leaked)")
  }
}
