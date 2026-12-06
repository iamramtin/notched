import Foundation
import NotchedCore
import Testing

@Suite struct SeedsFolderTests {
  private func support() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("seeds-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  @Test func theFolderIsNotchedSlashSeeds() {
    let s = URL(fileURLWithPath: "/Users/x/Library/Application Support")
    #expect(SeedsFolder.url(applicationSupport: s).path == "/Users/x/Library/Application Support/Notched/seeds")
    #expect(
      SeedsFolder.legacyURL(applicationSupport: s).path == "/Users/x/Library/Application Support/Notched Measure/seeds")
  }

  @Test func theLegacyFolderMovesOnceWithItsFiles() throws {
    let s = try support()
    defer { try? FileManager.default.removeItem(at: s) }
    let old = SeedsFolder.legacyURL(applicationSupport: s)
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data("seed".utf8).write(to: old.appendingPathComponent("Mac1,1-100x100.json"))
    // a sibling of Notched Measure/seeds stays where it is
    try Data("log".utf8).write(to: old.deletingLastPathComponent().appendingPathComponent("keep.txt"))
    #expect(try SeedsFolder.migrate(applicationSupport: s))
    let new = SeedsFolder.url(applicationSupport: s)
    #expect(try String(contentsOf: new.appendingPathComponent("Mac1,1-100x100.json"), encoding: .utf8) == "seed")
    #expect(!FileManager.default.fileExists(atPath: old.path))
    #expect(
      FileManager.default.fileExists(atPath: old.deletingLastPathComponent().appendingPathComponent("keep.txt").path))
    #expect(try !SeedsFolder.migrate(applicationSupport: s), "a second call moves nothing")
  }

  @Test func anExistingNewFolderIsNeverOverwritten() throws {
    let s = try support()
    defer { try? FileManager.default.removeItem(at: s) }
    for (folder, text) in [
      (SeedsFolder.legacyURL(applicationSupport: s), "old"), (SeedsFolder.url(applicationSupport: s), "new"),
    ] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try Data(text.utf8).write(to: folder.appendingPathComponent("a.json"))
    }
    #expect(try !SeedsFolder.migrate(applicationSupport: s))
    #expect(
      try String(contentsOf: SeedsFolder.url(applicationSupport: s).appendingPathComponent("a.json"), encoding: .utf8)
        == "new")
    #expect(FileManager.default.fileExists(atPath: SeedsFolder.legacyURL(applicationSupport: s).path))
  }

  @Test func nothingToMoveIsNotAnError() throws {
    let s = try support()
    defer { try? FileManager.default.removeItem(at: s) }
    #expect(try !SeedsFolder.migrate(applicationSupport: s))
    #expect(!FileManager.default.fileExists(atPath: SeedsFolder.url(applicationSupport: s).path))
  }
}
