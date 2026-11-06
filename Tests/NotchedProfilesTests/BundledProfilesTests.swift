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
  /// Every file in the folder is a valid profile at measured or better, so none is skipped at run time and no seed is
  /// ever published. Passes with an empty folder.
  @Test func everyFileIsAPublishableProfile() throws {
    let names = try jsonFiles(in: sourceFolder)
    for name in names {
      do {
        let profile = try loadProfile(atPath: sourceFolder.appendingPathComponent(name).path)
        #expect(profile.status.isAuthoritative, "\(name) has status \(profile.status.rawValue)")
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
