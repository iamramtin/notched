// Where the app keeps its work: Application Support/Notched Measure, with seed profiles, session trial logs, and the
// panel descriptions that say whether a photo verified a display's subpixel layout.
// Logs are appended after every trial, so an interrupted session keeps every answer given.
import Foundation
import NotchedCore

enum Storage {
  /// A directory standing in for Application Support/Notched Measure; tests bind it for the work they run, so tests
  /// that run at the same time each keep to their own folder.
  @TaskLocal static var rootOverride: URL?

  static var root: URL {
    if let rootOverride { return rootOverride }
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("Notched Measure", isDirectory: true)
  }
  /// The shared seeds folder, `Application Support/Notched/seeds`; under a test's `rootOverride`, `seeds` in that root.
  static var seeds: URL {
    if let rootOverride { return rootOverride.appendingPathComponent("seeds", isDirectory: true) }
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return SeedsFolder.url(applicationSupport: support)
  }
  static var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }
  static var panels: URL { root.appendingPathComponent("panels", isDirectory: true) }

  static func ensure() throws {
    if rootOverride == nil {
      let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      _ = try? SeedsFolder.migrate(applicationSupport: support)
    }
    for d in [seeds, sessions, panels] {
      try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    }
  }

  /// The seed file of `kind` for a display: a notch's, or the separate file a hole fit is saved to. A display with
  /// no cut-out has none, and the notch's is named.
  static func seedURL(_ key: ProfileKey, kind: CutoutKind = .notch) -> URL {
    seeds.appendingPathComponent(seedFileName(key, kind: kind) ?? seedFileName(key, kind: .notch)!)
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

  /// The saved panel description for a display; nil when there is none. A saved file that no longer decodes throws its
  /// `.file` error, so a caller can say so instead of reporting that no layout is stated.
  static func loadPanel(_ key: ProfileKey) throws -> PanelConstruction? {
    guard let data = FileManager.default.contents(atPath: panelURL(key).path) else { return nil }
    return try PanelConstruction.decodeFile([UInt8](data))
  }

  /// Saves the seed to the file of `kind`, the notch's by default, keeping the one it replaces as
  /// `<display>.previous.json`, one generation deep. A probe's hole seed passes `.hole`, so it never replaces the
  /// display's notch seed.
  static func saveSeed(_ p: Profile, kind: CutoutKind = .notch) throws {
    try ensure()
    try writeKeepingPrevious(try p.fileBytes(), to: seedURL(p.key, kind: kind))
  }

  /// Keeps a probe's answers beside the seeds, as `<display>.probe.json`, replacing the last probe's.
  @discardableResult
  static func saveProbeRecord(_ record: JSONValue, key: ProfileKey) throws -> URL {
    try ensure()
    let url = seeds.appendingPathComponent("\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight).probe.json")
    try Data(try record.canonicalCompact()).write(to: url, options: .atomic)
    return url
  }

  /// Whether `p` can start a session from a seed of `kind`: a notch by `requireNotchSeed`, a hole when it is one.
  private static func require(_ p: Profile, kind: CutoutKind) throws {
    if kind == .notch { return try requireNotchSeed(p) }
    let found = p.resolvedCutout.kind
    guard found == kind else {
      throw NotchedError(
        .profile, "profile \(p.id) has cutout kind \(found.rawValue): this seed file holds a \(kind.rawValue)")
    }
  }

  /// Reads the saved seed of `kind` once: the seed when it is valid and of that kind, or the reason a valid one is
  /// refused (a hole in the notch's file). Both are nil when there is no file or it is invalid.
  static func readSeed(_ key: ProfileKey, kind: CutoutKind = .notch) -> (seed: Profile?, refusal: String?) {
    guard let p = try? loadProfile(atPath: seedURL(key, kind: kind).path) else { return (nil, nil) }
    do { try require(p, kind: kind) } catch { return (nil, (error as? NotchedError)?.message ?? "\(error)") }
    return (p, nil)
  }

  /// The saved seed of `kind`, when it is valid and of that kind; `seedRefusal` says why a valid one is not returned.
  static func loadSeed(_ key: ProfileKey, kind: CutoutKind = .notch) -> Profile? {
    readSeed(key, kind: kind).seed
  }

  /// Why a valid saved seed of `kind` is refused (a hole in the notch's file), or nil when there is
  /// none, it is invalid, or it is accepted.
  static func seedRefusal(_ key: ProfileKey, kind: CutoutKind = .notch) -> String? {
    readSeed(key, kind: kind).refusal
  }

  /// The kinds of seed a session can start from: the notch's when its file holds one, then the hole's.
  static func availableSeedKinds(_ key: ProfileKey) -> [CutoutKind] {
    availableSeedKinds(notch: loadSeed(key, kind: .notch) != nil, hole: loadSeed(key, kind: .hole) != nil)
  }

  /// The kinds offered, notch first, for which a seed exists.
  static func availableSeedKinds(notch: Bool, hole: Bool) -> [CutoutKind] {
    (notch ? [CutoutKind.notch] : []) + (hole ? [CutoutKind.hole] : [])
  }

  /// The kind a refresh settles on: the chosen one, or the notch when the chosen hole seed is gone.
  static func settledSeedKind(chosen: CutoutKind, available: [CutoutKind]) -> CutoutKind {
    chosen == .hole && !available.contains(.hole) ? .notch : chosen
  }

  /// What a display that reports no notch lacks for the chosen kind, or nil when it has nothing to lack: only a notch
  /// seed needs a reported notch. With a hole seed saved the Seed picker is shown and names the way out; without
  /// one, the hole seed's file `holeFile` is named.
  static func noNotchProblem(chosen: CutoutKind, available: [CutoutKind], holeFile: String) -> String? {
    guard chosen == .notch else { return nil }
    let head = "macOS reports no notch on the built-in display."
    if available.contains(.hole) {
      return "\(head) A display with a hole is measured from a hole seed: choose it under Seed."
    }
    return
      "\(head) A display with a hole is measured from a hole seed, which is read from `\(holeFile)`; none is saved."
  }

  /// The failure shown when a session cannot start from a seed of `kind`, with what can be done about it: a notch seed
  /// is made again by the probe or from a row-mask file, a hole seed by saving another hole fit to `holeFile`.
  static func sessionStartMessage(reason: String, kind: CutoutKind, holeFile: String) -> String {
    let advice =
      kind == .hole
      ? "Save a new hole fit to `\(holeFile)`."
      : "Probe again, or use Probe from a row-mask file to make a new one."
    return "The session could not start: \(reason).\n\nThe seed decides where the session measures. \(advice)"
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
