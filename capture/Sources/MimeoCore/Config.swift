// Settings: every key, its type, range, and default, and how layers combine. From lowest to highest: the built-in
// defaults, the config file, the file's section for the display being captured, MIMEO_* environment variables,
// and command-line flags. A value that is the wrong type or out of range is skipped with a warning, and the layer
// below it stands.
import Foundation
import NotchedCore

/// What a shortcut or a menu item does.
public enum Action: String, CaseIterable, Sendable {
  /// The whole display.
  case full
  /// A region drawn on an overlay.
  case region
  /// A window chosen on an overlay.
  case window
  /// The preset region, after the delay for delayed captures.
  case screenshot
  /// Start a recording of the preset region, or stop the one running.
  case record
  /// The last capture again, with its settings.
  case `repeat`
  /// Turn writing the notch copy on or off.
  case notch
}

public struct HotkeyBinding: Equatable, Sendable {
  public var keys: String
  public var tap: Action?
  public var hold: Action?
  public init(keys: String, tap: Action?, hold: Action?) {
    self.keys = keys
    self.tap = tap
    self.hold = hold
  }
}

/// A key's kind and allowed values.
enum KeyKind: Sendable {
  case bool
  case number(ClosedRange<Double>)
  case integer(ClosedRange<Int>)
  case string
  case choice([String])
  /// main, pointer, or a display id.
  case display
  case template
}

struct KeyDefinition: Sendable {
  let path: [String]
  let kind: KeyKind
  let standard: TOMLValue
  /// May be set in a [display."…"] section.
  let perDisplay: Bool
  var name: String { path.joined(separator: ".") }
}

/// Every key, with its default.
let keyDefinitions: [KeyDefinition] = [
  KeyDefinition(path: ["capture", "delay"], kind: .number(0...60), standard: .float(0), perDisplay: true),
  KeyDefinition(path: ["capture", "delayed"], kind: .number(0...60), standard: .float(3), perDisplay: true),
  KeyDefinition(path: ["capture", "cursor"], kind: .bool, standard: .bool(false), perDisplay: true),
  KeyDefinition(path: ["capture", "display"], kind: .display, standard: .string("main"), perDisplay: false),
  KeyDefinition(
    path: ["capture", "preset"], kind: .choice(Region.allCases.map(\.rawValue)), standard: .string("full"),
    perDisplay: true),
  KeyDefinition(path: ["output", "clipboard"], kind: .bool, standard: .bool(true), perDisplay: false),
  KeyDefinition(path: ["output", "save"], kind: .bool, standard: .bool(true), perDisplay: false),
  KeyDefinition(path: ["output", "folder"], kind: .string, standard: .string(""), perDisplay: false),
  KeyDefinition(
    path: ["output", "template"], kind: .template, standard: .string(NameTemplate.screenshots.text), perDisplay: false),
  KeyDefinition(path: ["output", "open"], kind: .bool, standard: .bool(false), perDisplay: false),
  KeyDefinition(path: ["recording", "fps"], kind: .integer(1...120), standard: .integer(60), perDisplay: true),
  KeyDefinition(
    path: ["recording", "codec"], kind: .choice(Codec.allCases.map(\.rawValue)), standard: .string("h264"),
    perDisplay: true),
  KeyDefinition(
    path: ["recording", "template"], kind: .template, standard: .string(NameTemplate.recordings.text),
    perDisplay: false),
  KeyDefinition(path: ["recording", "cursor"], kind: .bool, standard: .bool(true), perDisplay: true),
  KeyDefinition(path: ["recording", "delay"], kind: .number(0...60), standard: .float(0), perDisplay: true),
  KeyDefinition(path: ["recording", "limit"], kind: .number(0...3600), standard: .float(0), perDisplay: true),
  KeyDefinition(path: ["recording", "audio", "enabled"], kind: .bool, standard: .bool(false), perDisplay: false),
  KeyDefinition(path: ["recording", "audio", "device"], kind: .string, standard: .string(""), perDisplay: false),
  KeyDefinition(path: ["notch", "copy"], kind: .bool, standard: .bool(true), perDisplay: true),
  KeyDefinition(path: ["feedback", "sound"], kind: .bool, standard: .bool(true), perDisplay: false),
  KeyDefinition(path: ["feedback", "hud"], kind: .bool, standard: .bool(true), perDisplay: false),
  KeyDefinition(path: ["feedback", "outline"], kind: .bool, standard: .bool(true), perDisplay: false),
  KeyDefinition(path: ["feedback", "banner"], kind: .bool, standard: .bool(false), perDisplay: false),
  KeyDefinition(path: ["hotkeys", "hold"], kind: .integer(150...2000), standard: .integer(400), perDisplay: false),
]

/// The default shortcuts: ⌃⇧⌘3, 4, W, 5, R, and N, and Hyper+R, tapped for a screenshot of the preset region and
/// held for a recording.
public let defaultBindings: [HotkeyBinding] = [
  HotkeyBinding(keys: "ctrl+shift+cmd+3", tap: .full, hold: nil),
  HotkeyBinding(keys: "ctrl+shift+cmd+4", tap: .region, hold: nil),
  HotkeyBinding(keys: "ctrl+shift+cmd+w", tap: .window, hold: nil),
  HotkeyBinding(keys: "ctrl+shift+cmd+5", tap: .record, hold: nil),
  HotkeyBinding(keys: "ctrl+shift+cmd+r", tap: .repeat, hold: nil),
  HotkeyBinding(keys: "ctrl+shift+cmd+n", tap: .notch, hold: nil),
  HotkeyBinding(keys: "hyper+r", tap: .screenshot, hold: .record),
]

/// The settings for one capture on one display.
public struct Settings: Equatable, Sendable {
  var values: [[String]: TOMLValue]
  public var bindings: [HotkeyBinding]

  public static var standard: Settings {
    Settings(
      values: Dictionary(uniqueKeysWithValues: keyDefinitions.map { ($0.path, $0.standard) }), bindings: defaultBindings
    )
  }

  public subscript(path: String) -> TOMLValue? { values[path.split(separator: ".").map(String.init)] }

  func number(_ p: String) -> Double { self[p]?.numberValue ?? 0 }
  func flag(_ p: String) -> Bool { self[p]?.boolValue ?? false }
  func text(_ p: String) -> String { self[p]?.stringValue ?? "" }

  public var captureDelay: Double { number("capture.delay") }
  public var delayedCaptureDelay: Double { number("capture.delayed") }
  public var captureCursor: Bool { flag("capture.cursor") }
  public var display: String { text("capture.display") }
  public var preset: Region { Region(name: text("capture.preset")) ?? .full }
  public var clipboard: Bool { flag("output.clipboard") }
  public var save: Bool { flag("output.save") }
  public var folder: String { text("output.folder") }
  public var screenshotTemplate: NameTemplate { (try? NameTemplate(text("output.template"))) ?? .screenshots }
  public var recordingTemplate: NameTemplate { (try? NameTemplate(text("recording.template"))) ?? .recordings }
  public var openAfter: Bool { flag("output.open") }
  public var fps: Int { self["recording.fps"]?.intValue ?? 60 }
  public var codec: Codec { Codec(rawValue: text("recording.codec")) ?? .h264 }
  public var recordingCursor: Bool { flag("recording.cursor") }
  public var recordingDelay: Double { number("recording.delay") }
  /// Seconds after which a recording stops by itself; 0 for no limit.
  public var recordingLimit: Double { number("recording.limit") }
  public var notchCopy: Bool { flag("notch.copy") }
  public var sound: Bool { flag("feedback.sound") }
  public var hud: Bool { flag("feedback.hud") }
  public var outline: Bool { flag("feedback.outline") }
  public var banner: Bool { flag("feedback.banner") }
  public var holdSeconds: Double { Double(self["hotkeys.hold"]?.intValue ?? 400) / 1000 }
}

/// Where a value came from, for warnings.
public enum Layer: String, Sendable {
  case file = "the config file"
  case display = "the display's section"
  case environment = "the environment"
  case flags = "the command line"
}

/// The settings for a capture: the layers applied in order, each valid value replacing the one below, each invalid
/// one skipped with a warning.
/// - Parameters:
///   - file: the parsed config file, if any.
///   - displaySections: the names of the display's [display."…"] sections, most general first, such as
///     `["builtin", "Mac17,2-3024x1964", "1"]`.
///   - environment: the process environment; MIMEO_SECTION_KEY variables are read, such as MIMEO_RECORDING_FPS.
///   - flags: values from the command line by dotted key, as text.
public func resolveSettings(
  file: TOMLValue?, displaySections: [String] = [], environment: [String: String] = [:], flags: [String: String] = [:]
) -> (settings: Settings, warnings: [String]) {
  var s = Settings.standard
  var warnings: [String] = []
  func apply(_ value: TOMLValue, _ def: KeyDefinition, _ layer: Layer, _ label: String) {
    switch check(value, def) {
    case .success(let v): s.values[def.path] = v
    case .failure(let reason):
      warnings.append("\(label) in \(layer.rawValue): \(reason); keeping \(s.values[def.path]!.text)")
    }
  }
  if let file {
    // unknown keys and sections
    for unknown in unknownKeys(file) { warnings.append("\(unknown) in the config file is not a setting; ignored") }
    for def in keyDefinitions { if let v = file.value(at: def.path) { apply(v, def, .file, def.name) } }
    if let raw = file["hotkeys"]?["binding"] {
      let (b, w) = bindings(from: raw)
      if let b { s.bindings = b }
      warnings += w
    }
    if file.value(at: ["recording", "audio", "enabled"])?.boolValue == true {
      warnings.append("recording.audio.enabled: audio is not recorded yet; the setting is kept for later")
    }
    for name in displaySections {
      guard let section = file["display"]?[name] else { continue }
      for def in keyDefinitions {
        guard let v = section.value(at: def.path) else { continue }
        if def.perDisplay {
          apply(v, def, .display, "display.\(name).\(def.name)")
        } else {
          warnings.append("display.\(name).\(def.name) cannot be set per display; ignored")
        }
      }
    }
  }
  for def in keyDefinitions {
    let variable = "MIMEO_" + def.path.map { $0.uppercased() }.joined(separator: "_")
    if let raw = environment[variable] { apply(parseLoose(raw, def), def, .environment, variable) }
  }
  for def in keyDefinitions {
    if let raw = flags[def.name] { apply(parseLoose(raw, def), def, .flags, def.name) }
  }
  for name in flags.keys.sorted() where !keyDefinitions.contains(where: { $0.name == name }) {
    warnings.append("\(name) on the command line is not a setting; ignored")
  }
  return (s, warnings)
}

/// A value given as text, from the environment or the command line: TOML if it parses as a value of the key's kind,
/// otherwise the text itself as a string.
func parseLoose(_ raw: String, _ def: KeyDefinition) -> TOMLValue {
  if case .string = def.standard, case .choice = def.kind { return .string(raw) }
  if case .string = def.standard {
    if let doc = try? TOMLDocument("v = \(raw)"), let v = doc.root["v"], case .string = v { return v }
    return .string(raw)
  }
  if let doc = try? TOMLDocument("v = \(raw)"), let v = doc.root["v"] { return v }
  return .string(raw)
}

func check(_ v: TOMLValue, _ def: KeyDefinition) -> Result<TOMLValue, CheckFailure> {
  func wrong() -> Result<TOMLValue, CheckFailure> {
    .failure(CheckFailure("expected \(def.kind.expected), not \(v.text)"))
  }
  switch def.kind {
  case .bool:
    guard case .bool = v else { return wrong() }
    return .success(v)
  case .number(let range):
    guard let d = v.numberValue, d.isFinite else { return wrong() }
    guard range.contains(d) else { return .failure(CheckFailure("\(v.text) is outside \(def.kind.expected)")) }
    return .success(.float(d))
  case .integer(let range):
    guard let n = v.intValue else { return wrong() }
    guard range.contains(n) else { return .failure(CheckFailure("\(v.text) is outside \(def.kind.expected)")) }
    return .success(v)
  case .string:
    guard case .string = v else { return wrong() }
    return .success(v)
  case .choice(let options):
    guard let s = v.stringValue else { return wrong() }
    if def.path == ["capture", "preset"], let r = Region(name: s) { return .success(.string(r.rawValue)) }
    guard options.contains(s.lowercased()) else { return wrong() }
    return .success(.string(s.lowercased()))
  case .display:
    guard let s = v.stringValue, s == "main" || s == "pointer" || UInt32(s) != nil else { return wrong() }
    return .success(v)
  case .template:
    guard let s = v.stringValue else { return wrong() }
    do {
      _ = try NameTemplate(s)
      return .success(v)
    } catch let e as NotchedError {
      return .failure(CheckFailure(e.message))
    } catch {
      return wrong()
    }
  }
}

struct CheckFailure: Error, CustomStringConvertible {
  let description: String
  init(_ d: String) { description = d }
}

extension KeyKind {
  var expected: String {
    switch self {
    case .bool: return "true or false"
    case .number(let r): return "a number from \(fmt(r.lowerBound)) to \(fmt(r.upperBound))"
    case .integer(let r): return "a whole number from \(r.lowerBound) to \(r.upperBound)"
    case .string: return "a string"
    case .choice(let o): return "one of " + o.joined(separator: ", ")
    case .display: return "\"main\", \"pointer\", or a display id in quotes"
    case .template: return "a name template"
    }
  }
}

private func fmt(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(d) }

/// Dotted names of keys in `file` that are not settings, leaving out the binding list, display sections, and
/// grants.
func unknownKeys(_ file: TOMLValue) -> [String] {
  let known = Set(keyDefinitions.map(\.path))
  var out: [String] = []
  func walk(_ v: TOMLValue, _ path: [String]) {
    guard let t = v.tableValue else {
      if !known.contains(path) { out.append(path.joined(separator: ".")) }
      return
    }
    for (k, child) in t {
      let p = path + [k]
      if p == ["hotkeys", "binding"] || p == ["display"] || p == ["grants"] { continue }
      if child.tableValue == nil && !known.contains(p) {
        out.append(p.joined(separator: "."))
      } else if child.tableValue != nil {
        walk(child, p)
      }
    }
  }
  walk(file, [])
  return out.sorted()
}

/// Shortcut bindings from [[hotkeys.binding]] tables: `keys`, and a `tap` or `hold` action or both. A bad binding is
/// skipped with a warning; a value that is not a list of tables keeps the defaults.
public func bindings(from raw: TOMLValue) -> (bindings: [HotkeyBinding]?, warnings: [String]) {
  guard let list = raw.arrayValue else {
    return (nil, ["hotkeys.binding: expected [[hotkeys.binding]] tables; keeping the default shortcuts"])
  }
  var out: [HotkeyBinding] = []
  var warnings: [String] = []
  for (n, item) in list.enumerated() {
    let label = "hotkeys.binding \(n + 1)"
    guard let keys = item["keys"]?.stringValue else {
      warnings.append("\(label): no keys; skipped")
      continue
    }
    guard parseKeyCombo(keys) != nil else {
      warnings.append("\(label): \(keys) is not a shortcut; skipped")
      continue
    }
    var actions: [Action?] = []
    var bad = false
    for field in ["tap", "hold"] {
      guard let v = item[field] else {
        actions.append(nil)
        continue
      }
      guard let a = v.stringValue.flatMap(Action.init(rawValue:)) else {
        warnings.append(
          "\(label): \(field) \(v.text) is not one of " + Action.allCases.map(\.rawValue).joined(separator: ", ")
            + "; skipped")
        bad = true
        break
      }
      actions.append(a)
    }
    if bad { continue }
    guard actions.contains(where: { $0 != nil }) else {
      warnings.append("\(label): neither tap nor hold; skipped")
      continue
    }
    out.append(HotkeyBinding(keys: keys, tap: actions[0], hold: actions[1]))
  }
  return (out, warnings)
}

/// The default config file: every key at its default, with what it does.
public func defaultConfigText() -> String {
  """
  # Mimeo settings. Each key below is at its default; delete a line to keep the default.
  # Precedence, lowest first: these defaults, this file, the display's [display."…"] section, MIMEO_* environment
  # variables (such as MIMEO_RECORDING_FPS=30), and command-line flags.

  [capture]
  delay = 0              # seconds before an immediate capture
  delayed = 3            # seconds before a delayed capture (or hold ⌥ while choosing)
  cursor = false         # include the pointer in screenshots
  display = "main"       # "main", "pointer", or a display id in quotes
  preset = "full"        # full, top-half, bottom-half, left-half, right-half, or top-quarter

  [output]
  clipboard = true       # put each capture on the clipboard
  save = true            # write each capture to a file
  folder = ""            # empty: the folder macOS saves screenshots to
  template = "Screenshot {date} at {time}"   # fields: {date} {time} {kind} {display} {region}
  open = false           # open each file after saving it

  [recording]
  fps = 60
  codec = "h264"         # h264 or hevc
  template = "Screen Recording {date} at {time}"
  cursor = true
  delay = 0              # seconds before a recording starts
  limit = 0              # seconds after which a recording stops; 0 for none

  [recording.audio]
  enabled = false        # not recorded yet; kept for later
  device = ""

  [notch]
  copy = true            # also write name.notch.png with the notch filled in, when the display's profile is measured

  [feedback]
  sound = true
  hud = true             # countdown and result pills
  outline = true         # outline the region being captured
  banner = false         # a notification after each capture

  [hotkeys]
  hold = 400             # milliseconds before a held shortcut counts as held

  # Shortcuts: a binding's tap and hold are one of full, region, window, screenshot, record, repeat, notch.
  [[hotkeys.binding]]
  keys = "ctrl+shift+cmd+3"
  tap = "full"

  [[hotkeys.binding]]
  keys = "ctrl+shift+cmd+4"
  tap = "region"

  [[hotkeys.binding]]
  keys = "ctrl+shift+cmd+w"
  tap = "window"

  [[hotkeys.binding]]
  keys = "ctrl+shift+cmd+5"
  tap = "record"

  [[hotkeys.binding]]
  keys = "ctrl+shift+cmd+r"
  tap = "repeat"

  [[hotkeys.binding]]
  keys = "ctrl+shift+cmd+n"
  tap = "notch"

  [[hotkeys.binding]]
  keys = "hyper+r"
  tap = "screenshot"
  hold = "record"

  # Per display: a section named builtin, a display key such as "Mac17,2-3024x1964", or a display id, holding any
  # capture, recording, or notch key:
  # [display.builtin.recording]
  # fps = 30

  """
}

// MARK: importing Shot's settings

/// Shot's settings (`~/.config/shot/config.json`) and its remembered region and notch state as Mimeo settings:
/// the config file's text, starting from the defaults, and a note for each Shot setting with no counterpart.
public func importShot(config: JSONValue?, region: String?, notch: String?) throws -> (text: String, notes: [String]) {
  var doc = try TOMLDocument(defaultConfigText())
  var notes: [String] = []
  func put(_ path: [String], _ v: TOMLValue, from: String) throws {
    let def = keyDefinitions.first { $0.path == path }!
    switch check(v, def) {
    case .success(let ok): try doc.set(path, ok)
    case .failure(let why): notes.append("\(from): \(why); kept the default")
    }
  }
  func toml(_ j: JSONValue) -> TOMLValue? {
    switch j {
    case .bool(let b): return .bool(b)
    case .integer(let i): return .integer(i)
    case .number(let d): return d == d.rounded() && abs(d) < 1e15 ? .integer(Int(d)) : .float(d)
    case .string(let s): return .string(s)
    default: return nil
    }
  }
  let map: [(String, [String])] = [
    ("screenshot.delay", ["capture", "delayed"]), ("screenshot.save", ["output", "save"]),
    ("screenshot.clipboard", ["output", "clipboard"]), ("screenshot.cursor", ["capture", "cursor"]),
    ("recording.delay", ["recording", "delay"]), ("recording.folder", ["output", "folder"]),
    ("recording.cursor", ["recording", "cursor"]), ("recording.fps", ["recording", "fps"]),
    ("display", ["capture", "display"]), ("sound", ["feedback", "sound"]), ("hud", ["feedback", "hud"]),
    ("outline", ["feedback", "outline"]), ("banner", ["feedback", "banner"]), ("hotkeys.holdMs", ["hotkeys", "hold"]),
  ]
  if let config {
    for (shot, path) in map {
      var v: JSONValue? = config
      for k in shot.split(separator: ".") { v = v?[String(k)] }
      guard let j = v, let t = toml(j) else { continue }
      try put(path, t, from: shot)
    }
    if config["recording"]?["duration"] != nil {
      notes.append(
        "recording.duration: Mimeo records until stopped, or until recording.limit; set limit to stop after a fixed time"
      )
    }
    if config["recording"]?["clipboard"] != nil {
      notes.append("recording.clipboard: Mimeo has one output.clipboard setting for both screenshots and recordings")
    }
    if config["notify"] != nil {
      notes.append("notify: Mimeo shows results with feedback.hud and feedback.banner")
    }
    if let list = config["hotkeys"]?["bindings"]?.arrayValue {
      notes.append(
        "hotkeys.bindings: \(list.count) Shot binding(s) not copied; the defaults include Hyper+R (tap: screenshot, hold: record)"
      )
    }
  }
  if let r = region?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty {
    try put(["capture", "preset"], .string(r), from: "the remembered region")
  }
  if notch?.trimmingCharacters(in: .whitespacesAndNewlines) == "off" {
    try doc.set(["notch", "copy"], .bool(false))
    notes.append(
      "notch off: Mimeo never covers the notch on screen; notch.copy = false stops it writing the filled-in copy")
  }
  return (doc.text, notes)
}
