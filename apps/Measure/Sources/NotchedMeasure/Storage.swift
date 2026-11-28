// Where the app keeps its work: Application Support/Notched Measure, with seed profiles, session trial logs, and the
// panel descriptions that say whether a photo verified a display's subpixel layout.
// Logs are appended after every trial, so an interrupted session keeps every answer given.
import Foundation
import NotchedCore

enum Storage {
  /// A directory standing in for Application Support/Notched Measure; tests set it.
  nonisolated(unsafe) static var rootOverride: URL?

  static var root: URL {
    if let rootOverride { return rootOverride }
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("Notched Measure", isDirectory: true)
  }
  static var seeds: URL { root.appendingPathComponent("seeds", isDirectory: true) }
  static var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }
  static var panels: URL { root.appendingPathComponent("panels", isDirectory: true) }

  static func ensure() throws {
    for d in [seeds, sessions, panels] {
      try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    }
  }

  /// The seed file for a display.
  static func seedURL(_ key: ProfileKey) -> URL {
    seeds.appendingPathComponent("\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight).json")
  }

  /// The panel description file for a display.
  static func panelURL(_ key: ProfileKey) -> URL {
    panels.appendingPathComponent("\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight).json")
  }

  /// Saves a panel description for a display after decoding it; a file that does not decode is refused and nothing is
  /// written. Returns what it decoded.
  @discardableResult
  static func savePanel(_ bytes: [UInt8], key: ProfileKey) throws -> PanelConstruction {
    let panel = try PanelConstruction.decodeFile(bytes)
    try ensure()
    try Data(bytes).write(to: panelURL(key), options: .atomic)
    return panel
  }

  /// The saved panel description for a display; nil when there is none or it no longer decodes.
  static func loadPanel(_ key: ProfileKey) -> PanelConstruction? {
    guard let data = FileManager.default.contents(atPath: panelURL(key).path) else { return nil }
    return try? PanelConstruction.decodeFile([UInt8](data))
  }

  /// Saves the seed, keeping the one it replaces as `<display>.previous.json`, one generation deep.
  static func saveSeed(_ p: Profile) throws {
    try ensure()
    try writeKeepingPrevious(try p.fileBytes(), to: seedURL(p.key))
  }

  /// Keeps a probe's answers beside the seeds, as `<display>.probe.json`, replacing the last probe's.
  @discardableResult
  static func saveProbeRecord(_ record: JSONValue, key: ProfileKey) throws -> URL {
    try ensure()
    let url = seeds.appendingPathComponent("\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight).probe.json")
    try Data(try record.canonicalCompact()).write(to: url, options: .atomic)
    return url
  }

  /// The saved seed, when it is valid and a notch; `seedRefusal` says why a valid one is not returned.
  static func loadSeed(_ key: ProfileKey) -> Profile? {
    guard let p = try? loadProfile(atPath: seedURL(key).path), (try? requireNotchSeed(p)) != nil else { return nil }
    return p
  }

  /// Why a valid saved seed is refused (a hole or a none profile), or nil when there is none, it is invalid, or it is
  /// accepted.
  static func seedRefusal(_ key: ProfileKey) -> String? {
    guard let p = try? loadProfile(atPath: seedURL(key).path) else { return nil }
    do { try requireNotchSeed(p) } catch { return (error as? NotchedError)?.message ?? "\(error)" }
    return nil
  }

  /// Session logs, newest first.
  static func sessionLogs() -> [URL] {
    let urls =
      (try? FileManager.default.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil)) ?? []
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
