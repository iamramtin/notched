// Where the app keeps its work: Application Support/NotchAtlas Measure, with seed profiles and session trial logs.
// Logs are appended after every trial, so an interrupted session keeps every answer given.
import Foundation
import NotchAtlasCore

enum Storage {
  static var root: URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("NotchAtlas Measure", isDirectory: true)
  }
  static var seeds: URL { root.appendingPathComponent("seeds", isDirectory: true) }
  static var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }

  static func ensure() throws {
    for d in [seeds, sessions] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
  }

  /// The seed file for a display.
  static func seedURL(_ key: ProfileKey) -> URL {
    seeds.appendingPathComponent("\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight).json")
  }

  static func saveSeed(_ p: Profile) throws {
    try ensure()
    try Data(try p.fileBytes()).write(to: seedURL(p.key), options: .atomic)
  }

  /// Keeps a probe's answers beside the seeds, as `<display>.probe.json`, replacing the last probe's.
  @discardableResult
  static func saveProbeRecord(_ record: JSONValue, key: ProfileKey) throws -> URL {
    try ensure()
    let url = seeds.appendingPathComponent("\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight).probe.json")
    try Data(try record.canonicalCompact()).write(to: url, options: .atomic)
    return url
  }

  static func loadSeed(_ key: ProfileKey) -> Profile? {
    guard let data = FileManager.default.contents(atPath: seedURL(key).path),
      let report = try? validateProfile(bytes: [UInt8](data)), report.ok
    else { return nil }
    return report.profile
  }

  /// Session logs, newest first.
  static func sessionLogs() -> [URL] {
    let urls =
      (try? FileManager.default.contentsOfDirectory(
        at: sessions, includingPropertiesForKeys: [.contentModificationDateKey]))
      ?? []
    return urls.filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
  }

  static func newSessionURL(date: String) -> URL {
    var n = 1
    var url = sessions.appendingPathComponent("\(date)-\(n).jsonl")
    while FileManager.default.fileExists(atPath: url.path) {
      n += 1
      url = sessions.appendingPathComponent("\(date)-\(n).jsonl")
    }
    return url
  }
}

/// Appends lines to a file, creating it first.
final class LogWriter {
  private let handle: FileHandle
  init(url: URL, first: [UInt8]) throws {
    try Storage.ensure()
    FileManager.default.createFile(atPath: url.path, contents: Data(first))
    handle = try FileHandle(forWritingTo: url)
    try handle.seekToEnd()
  }
  func append(_ bytes: [UInt8]) throws { try handle.write(contentsOf: Data(bytes)) }
  deinit { try? handle.close() }
}

/// Today as YYYY-MM-DD in the local calendar.
func today() -> String {
  let f = DateFormatter()
  f.locale = Locale(identifier: "en_US_POSIX")
  f.calendar = Calendar(identifier: .gregorian)
  f.dateFormat = "yyyy-MM-dd"
  return f.string(from: Date())
}
