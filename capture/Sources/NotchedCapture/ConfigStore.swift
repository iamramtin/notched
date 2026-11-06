// The config file: read with its warnings, created on first use (importing Shot's settings when they exist), and
// changed in place, keeping comments.
import Foundation
import NotchAtlasCore
import NotchedCore

public struct ConfigStore: Sendable {
  public let home: URL

  public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

  /// `~/.config/notched/config.toml`.
  public var file: URL { home.appendingPathComponent(".config/notched/config.toml") }

  /// Creates the config file when there is none: Shot's settings imported when `~/.config/shot/config.json` or its
  /// remembered region or notch state exist, otherwise the defaults. Returns the import's notes, or nil when the file
  /// already existed.
  @discardableResult
  public func createIfMissing() throws -> [String]? {
    guard !FileManager.default.fileExists(atPath: file.path) else { return nil }
    func read(_ path: String) -> String? {
      FileManager.default.contents(atPath: home.appendingPathComponent(path).path).map {
        String(decoding: $0, as: UTF8.self)
      }
    }
    let shotConfig = read(".config/shot/config.json")
    let region = read(".local/state/shot/region")
    let notch = read(".local/state/shot/notch")
    var text = defaultConfigText()
    var notes: [String] = []
    if shotConfig != nil || region != nil || notch != nil {
      let json = shotConfig.flatMap { try? JSONValue.parse(Array($0.utf8)) }
      if shotConfig != nil && json == nil {
        notes.append("Shot's config.json is not valid JSON; started from the defaults")
      }
      let imported: [String]
      (text, imported) = try importShot(config: json, region: region, notch: notch)
      notes = ["imported Shot's settings"] + notes + imported
    }
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file, options: .atomic)
    return notes
  }

  /// The settings for a capture on a display with `sections`, and every warning. A file that cannot be read or
  /// parsed gives the defaults and a warning.
  public func settings(
    sections: [String] = [], environment: [String: String] = ProcessInfo.processInfo.environment,
    flags: [String: String] = [:]
  ) -> (settings: Settings, warnings: [String]) {
    var warnings: [String] = []
    var root: TOMLValue?
    if let data = FileManager.default.contents(atPath: file.path) {
      do {
        root = try TOMLDocument(String(decoding: data, as: UTF8.self)).root
      } catch {
        warnings.append("\(file.path): \(error); using the defaults")
      }
    }
    let r = resolveSettings(file: root, displaySections: sections, environment: environment, flags: flags)
    return (r.settings, warnings + r.warnings)
  }

  /// Sets one key in the file, keeping its comments and layout.
  public func set(_ path: [String], _ value: TOMLValue) throws {
    try createIfMissing()
    guard let data = FileManager.default.contents(atPath: file.path) else {
      throw AtlasError(.file, "cannot read \(file.path)")
    }
    var doc = try TOMLDocument(String(decoding: data, as: UTF8.self))
    try doc.set(path, value)
    try Data(doc.text.utf8).write(to: file, options: .atomic)
  }
}

extension ConfigStore {
  /// The parsed file, if it exists and parses.
  func root() -> TOMLValue? {
    guard let data = FileManager.default.contents(atPath: file.path) else { return nil }
    return try? TOMLDocument(String(decoding: data, as: UTF8.self)).root
  }

  /// The clients' grants, by key.
  public func grants() -> [String: GrantDecision] { NotchedCore.grants(from: root()).grants }

  /// Records a client's grant, or removes it when `decision` is nil.
  public func setGrant(_ key: String, _ decision: GrantDecision?) throws {
    try createIfMissing()
    guard let data = FileManager.default.contents(atPath: file.path) else {
      throw AtlasError(.file, "cannot read \(file.path)")
    }
    var doc = try TOMLDocument(String(decoding: data, as: UTF8.self))
    if let decision {
      try doc.set(["grants", key], .string(decision.rawValue))
    } else {
      try doc.remove(["grants", key])
    }
    try Data(doc.text.utf8).write(to: file, options: .atomic)
  }
}
