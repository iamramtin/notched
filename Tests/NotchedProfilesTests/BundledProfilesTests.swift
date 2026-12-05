import Foundation
import NotchedCore
import NotchedProfiles
import Testing

/// The tracked folder the module's resources are copied from.
private let sourceFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appendingPathComponent("Sources/NotchedProfiles/Profiles")

private func jsonFiles(in folder: URL) throws -> [String] {
  try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }.sorted()
}

@Suite struct BundledProfilesTests {
  /// Every file in the folder is a valid profile at seed or better, so none is skipped at run time. A seed is
  /// published only as a hand fit or a probe for one unit, and only gives an outline when a caller allows it. Passes
  /// with an empty folder.
  @Test func everyFileIsAPublishableProfile() throws {
    let names = try jsonFiles(in: sourceFolder)
    for name in names {
      do {
        let profile = try loadProfile(atPath: sourceFolder.appendingPathComponent(name).path)
        #expect(profile.status >= .seed, "\(name) has status \(profile.status.rawValue)")
      } catch {
        Issue.record("\(name): \(error)")
      }
    }
    #expect(BundledProfiles.all.count == names.count, "a file failed validation and was skipped")
    #expect(Set(BundledProfiles.all.map(\.id)).count == BundledProfiles.all.count, "two profiles share an id")
  }

  /// The resource bundle holds exactly the tracked folder's profiles.
  @Test func theBundleHoldsTheTrackedProfiles() throws {
    let directory = try #require(BundledProfiles.directory)
    #expect(try jsonFiles(in: directory) == jsonFiles(in: sourceFolder))
  }

  @Test func eachProfileIsFoundByItsKey() {
    for p in BundledProfiles.all {
      let found = BundledProfiles.profile(for: p.key)
      #expect(found?.key == p.key)
      #expect(found.map { $0.status >= p.status } == true, "\(p.id)")
    }
    let unknown = ProfileKey(
      modelIdentifier: "Test0,0", panelWidth: 1, panelHeight: 1, displayVendor: 0, displayProduct: 0)
    #expect(BundledProfiles.profile(for: unknown) == nil)
  }
}

@Suite struct BundleLookupTests {
  func folder() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-bundle-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  /// Folders without the resource bundle give no profiles, and nothing traps, as in an app packaged without it.
  @Test func noBundleGivesNoProfiles() throws {
    let empty = try folder()
    let missing = empty.appendingPathComponent("missing")
    #expect(BundledProfiles.directory(searching: [empty, missing]) == nil)
    #expect(BundledProfiles.profiles(searching: [empty, missing]).isEmpty)
    #expect(BundledProfiles.directory(searching: []) == nil)
  }

  /// A resource bundle in any of the folders is found, and its profiles read.
  @Test func aBundleInAFolderIsFound() throws {
    let empty = try folder()
    let resources = try folder()
    let profiles = resources.appendingPathComponent(BundledProfiles.bundleName).appendingPathComponent("Profiles")
    try FileManager.default.createDirectory(at: profiles, withIntermediateDirectories: true)
    let seed = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("vectors/profile-synthetic-seed.json")
    try FileManager.default.copyItem(at: seed, to: profiles.appendingPathComponent("synthetic-seed.json"))
    let found = try #require(BundledProfiles.directory(searching: [empty, resources]))
    #expect(found.resolvingSymlinksInPath().path == profiles.resolvingSymlinksInPath().path)
    #expect(BundledProfiles.profiles(searching: [empty, resources]).map(\.id) == ["synthetic-seed"])
  }

  /// The module's own search finds the bundle the build made, beside the build products.
  @Test func theBuildsBundleIsAmongTheCandidates() throws {
    #expect(BundledProfiles.directory(searching: BundledProfiles.candidates) != nil)
    var bundle = try #require(BundledProfiles.directory)
    while bundle.pathComponents.count > 1
      && bundle.lastPathComponent.lowercased() != BundledProfiles.bundleName.lowercased()
    {
      bundle.deleteLastPathComponent()
    }
    // by its exact name, which a file system that ignores case would not check
    let siblings = try FileManager.default.contentsOfDirectory(atPath: bundle.deletingLastPathComponent().path)
    #expect(siblings.contains(BundledProfiles.bundleName), "\(siblings)")
  }
}

/// The compiled-in copy (`scripts/embed-profiles.sh`) is what `BundledProfiles.all` and `BundledCatalogue` serve.
@Suite struct EmbeddedDataTests {
  private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Sources/NotchedProfiles")

  @Test func theEmbeddedProfilesAreTheFilesProfiles() throws {
    let folder = sources.appendingPathComponent("Profiles")
    let names = try jsonFiles(in: folder)
    #expect(!names.isEmpty)
    let fromFiles = try names.map { try loadProfile(atPath: folder.appendingPathComponent($0).path) }
    #expect(BundledProfiles.all.count == fromFiles.count, "run scripts/embed-profiles.sh")
    for (embedded, file) in zip(BundledProfiles.all, fromFiles) {
      #expect(try embedded.fileBytes() == file.fileBytes(), "\(file.id): run scripts/embed-profiles.sh")
    }
  }

  @Test func theEmbeddedCatalogueIsTheFileByteForByte() throws {
    let file = try Data(contentsOf: sources.appendingPathComponent("Catalogue/models.json"))
    #expect(BundledCatalogue.bytes == [UInt8](file), "run scripts/embed-profiles.sh")
    #expect(BundledCatalogue.catalogue != nil)
  }
}
