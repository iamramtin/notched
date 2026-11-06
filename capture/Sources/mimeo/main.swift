// mimeo: the command-line client of the Mimeo app. Each command is one request over the app's socket.
//
// Exit status: 0 ok, 1 failed, 2 usage, 3 the app is unreachable.
import ArgumentParser
import Foundation
import MimeoCore
import NotchedCore

struct MimeoCLI: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "mimeo", abstract: "Screenshots and recordings from the Mimeo menu bar app.",
    discussion: "Exit status: 0 ok, 1 failed, 2 usage, 3 the app is not running.", version: Mimeo.version,
    subcommands: [Capture.self, Record.self, Status.self, Config.self, Last.self])
}

struct Output: ParsableArguments {
  @Flag(help: "Print the result as JSON.") var json = false
}

/// Settings for one capture, sent as the command-line layer of the app's settings.
struct SettingOptions: ParsableArguments {
  @Option(help: "main, pointer, or a display id.") var display: String?
  @Option(help: "Seconds to wait first.") var delay: Double?
  @Option(help: "The folder to save in.") var folder: String?
  @Option(help: "The file name template, such as \"Screenshot {date} at {time}\".") var template: String?
  @Flag(inversion: .prefixedNo, help: "Put the capture on the clipboard.") var clipboard: Bool?
  @Flag(inversion: .prefixedNo, help: "Save the capture to a file.") var save: Bool?
  @Flag(inversion: .prefixedNo, help: "Include the pointer.") var cursor: Bool?
  @Flag(inversion: .prefixedNo, help: "Open the file afterwards.") var open: Bool?
  @Option(name: .customLong("set"), help: ArgumentHelp("Any setting, as key=value.", valueName: "key=value"))
  var set: [String] = []

  func validate() throws { _ = try settings(record: false) }

  /// The settings by dotted key; `record` picks the recording keys for the delay, pointer, and name template.
  func settings(record: Bool, extra: [String: String] = [:]) throws -> [String: String] {
    var s: [String: String] = [:]
    if let display { s["capture.display"] = display }
    if let delay { s[record ? "recording.delay" : "capture.delay"] = String(delay) }
    if let folder { s["output.folder"] = absolutePath(folder) }
    if let template { s[record ? "recording.template" : "output.template"] = template }
    if let clipboard { s["output.clipboard"] = String(clipboard) }
    if let save { s["output.save"] = String(save) }
    if let cursor { s[record ? "recording.cursor" : "capture.cursor"] = String(cursor) }
    if let open { s["output.open"] = String(open) }
    s.merge(extra) { $1 }
    for pair in set {
      guard let eq = pair.firstIndex(of: "=") else { throw ValidationError("--set \(pair): expected key=value") }
      s[String(pair[..<eq])] = String(pair[pair.index(after: eq)...])
    }
    for (k, v) in s {
      if case .failure(let e) = settingValue(k, v) { throw ValidationError(e.message) }
    }
    return s
  }
}

/// A path as the app should see it: `~` expanded and relative to this command's folder, since the app runs
/// elsewhere.
func absolutePath(_ p: String) -> String {
  let home = FileManager.default.homeDirectoryForCurrentUser.path
  if p == "~" { return home }
  if p.hasPrefix("~/") { return home + String(p.dropFirst(1)) }
  if p.hasPrefix("/") { return p }
  return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(p).standardized.path
}

/// Sends a request and prints the result, or the failure, then exits with the matching status.
func call(
  _ method: MimeoCore.Method, _ params: JSONValue = .object([:]), timeout: Double, json: Bool,
  print show: (JSONValue) -> Void
)
  throws
{
  try report(callApp(method, params: params, timeout: timeout), json: json, print: show)
}

/// Prints a reply, or its failure, and exits with the matching status on failure.
func report(_ reply: Result<JSONValue, CallFailure>, json: Bool, print show: (JSONValue) -> Void) throws {
  switch reply {
  case .success(let r):
    if json { emit(r) } else { show(r) }
  case .failure(let f):
    if json {
      emit(.object(["ok": .bool(false), "error": .string(f.code), "message": .string(f.message)]))
    }
    var message = "mimeo: \(f.message)"
    if case .unreachable = f { message += "\nStart it with: open -a Mimeo" }
    FileHandle.standardError.write(Data((message + "\n").utf8))
    throw ExitCode(f.exitStatus.rawValue)
  }
}

func emit(_ v: JSONValue) {
  print(String(decoding: (try? v.canonicalCompact()) ?? Array("null".utf8), as: UTF8.self))
}

func note(_ s: String) { FileHandle.standardError.write(Data("mimeo: \(s)\n".utf8)) }

/// What a capture or recording wrote, one path per line, and why there is no notch copy when that is news.
func showCapture(_ r: JSONValue) {
  let paths = [r["path"]?.stringValue, r["notchPath"]?.stringValue].compactMap { $0 }
  for p in paths { print(p) }
  if paths.isEmpty && r["clipboard"] == .bool(true) { note("on the clipboard") }
  if let n = r["notch"], n["applied"] != .bool(true), n["refusal"] != .string("off"),
    let reason = n["reason"]?.stringValue
  {
    note("no notch copy: \(reason)")
  }
  if r["notch"]?["written"] == .bool(false) {
    note("the notch copy is being written; mimeo last shows notch.written true once it is done")
  }
}

// MARK: capture

struct Capture: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Take a screenshot.", subcommands: [Full.self, RegionCommand.self, Window.self])

  struct Full: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "The whole display.")
    @OptionGroup var settings: SettingOptions
    @OptionGroup var output: Output

    func run() throws {
      let params: JSONValue = .object([
        "target": .string("full"), "settings": try settingsJSON(settings, record: false),
      ])
      try call(.capture, params, timeout: 600, json: output.json, print: showCapture)
    }
  }

  struct RegionCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "region",
      abstract: "A region: given in points, a preset, or chosen on the overlay.")
    @Option(help: "x,y,width,height in the display's points from its top left.") var rect: String?
    @Option(help: "full, top-half, bottom-half, left-half, right-half, or top-quarter.") var preset: String?
    @OptionGroup var settings: SettingOptions
    @OptionGroup var output: Output

    func validate() throws {
      if rect != nil && preset != nil { throw ValidationError("give --rect or --preset, not both") }
      if let rect { _ = try rectJSON(rect) }
    }

    func run() throws {
      var p: [String: JSONValue] = [
        "target": .string("region"), "settings": try settingsJSON(settings, record: false),
      ]
      if let rect { p["rect"] = try rectJSON(rect) }
      if let preset { p["preset"] = .string(preset) }
      try call(.capture, .object(p), timeout: 600, json: output.json, print: showCapture)
    }
  }

  struct Window: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "A window, by id or chosen on the overlay.")
    @Option(help: "The window's id.") var window: UInt32?
    @OptionGroup var settings: SettingOptions
    @OptionGroup var output: Output

    func run() throws {
      var p: [String: JSONValue] = [
        "target": .string("window"), "settings": try settingsJSON(settings, record: false),
      ]
      if let window { p["window"] = .integer(Int(window)) }
      try call(.capture, .object(p), timeout: 600, json: output.json, print: showCapture)
    }
  }
}

func settingsJSON(_ o: SettingOptions, record: Bool, extra: [String: String] = [:]) throws -> JSONValue {
  .object(try o.settings(record: record, extra: extra).mapValues { .string($0) })
}

func rectJSON(_ text: String) throws -> JSONValue {
  let parts = text.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
  guard parts.count == 4, parts.allSatisfy({ $0 != nil }) else {
    throw ValidationError("--rect: expected x,y,width,height, such as 0,0,800,600")
  }
  return .array(parts.map { .number($0!) })
}

// MARK: record

struct Record: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Start or stop a recording.", subcommands: [Start.self, Stop.self])

  enum Target: String, ExpressibleByArgument, CaseIterable {
    case full
    case region
  }

  struct Start: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Start recording the whole display or a region; returns once recording.")
    @Argument(help: "full or region.") var target: Target = .full
    @Option(help: "x,y,width,height in the display's points from its top left.") var rect: String?
    @Option(help: "A preset region.") var preset: String?
    @Option(help: "Frames per second.") var fps: Int?
    @Option(help: "h264 or hevc.") var codec: String?
    @Option(help: "Stop after this many seconds.") var limit: Double?
    @OptionGroup var settings: SettingOptions
    @OptionGroup var output: Output

    func validate() throws {
      if rect != nil && preset != nil { throw ValidationError("give --rect or --preset, not both") }
      if target == .full && (rect != nil || preset != nil) { throw ValidationError("--rect and --preset need region") }
      if let rect { _ = try rectJSON(rect) }
      var extra: [String: String] = [:]
      if let fps { extra["recording.fps"] = String(fps) }
      if let codec { extra["recording.codec"] = codec }
      if let limit { extra["recording.limit"] = String(limit) }
      _ = try settings.settings(record: true, extra: extra)
    }

    func run() throws {
      var extra: [String: String] = [:]
      if let fps { extra["recording.fps"] = String(fps) }
      if let codec { extra["recording.codec"] = codec }
      if let limit { extra["recording.limit"] = String(limit) }
      var p: [String: JSONValue] = [
        "target": .string(target.rawValue), "settings": try settingsJSON(settings, record: true, extra: extra),
      ]
      if let rect { p["rect"] = try rectJSON(rect) }
      if let preset { p["preset"] = .string(preset) }
      try call(.recordStart, .object(p), timeout: 600, json: output.json) { r in
        if let path = r["path"]?.stringValue { print("recording to \(path)") }
      }
    }
  }

  struct Stop: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Stop the recording and print its file.")
    @OptionGroup var output: Output

    func run() throws { try call(.recordStop, timeout: 60, json: output.json, print: showCapture) }
  }
}

// MARK: status, config, last

struct Status: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "The app's state: permission, recording, and displays.")
  @OptionGroup var output: Output

  func run() throws {
    try call(.status, timeout: 10, json: output.json) { r in
      print("Mimeo \(r["version"]?.stringValue ?? "?")")
      print("Screen Recording: \(r["permission"] == .bool(true) ? "allowed" : "not allowed")")
      if let rec = r["recording"], rec != .null {
        print(
          "Recording: \(elapsedText(rec["seconds"]?.doubleValue ?? 0)) to \(rec["path"]?.stringValue ?? "?")")
      } else {
        print("Recording: no")
      }
      for d in r["displays"]?.arrayValue ?? [] {
        var line = "Display \(d["id"]?.intValue ?? 0): \(d["key"]?.stringValue ?? "")"
        if d["main"] == .bool(true) { line += ", main" }
        if d["builtIn"] == .bool(true) { line += ", built in" }
        line += ", profile \(d["profile"]?.stringValue ?? "none")"
        print(line)
      }
      for w in r["warnings"]?.arrayValue ?? [] { note(w.stringValue ?? "") }
    }
  }
}

struct Config: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Read or change the app's settings.", subcommands: [Get.self, SetCommand.self])

  struct Get: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "One setting, or all of them.")
    @Argument(help: "A dotted key, such as recording.fps.") var key: String?
    @OptionGroup var output: Output

    func validate() throws {
      if let key, !settingKeys.contains(key) { throw ValidationError("\(key) is not a setting") }
    }

    func run() throws {
      var p: [String: JSONValue] = [:]
      if let key { p["key"] = .string(key) }
      try call(.configGet, .object(p), timeout: 10, json: output.json) { r in
        if key != nil {
          print(text(r))
        } else {
          for k in settingKeys { print("\(k) = \(text(r[k] ?? .null))") }
        }
      }
    }
  }

  struct SetCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "set", abstract: "Change a setting in the config file.")
    @Argument(help: "A dotted key, such as recording.fps.") var key: String
    @Argument(help: "The value, as in the config file.") var value: String
    @OptionGroup var output: Output

    func validate() throws {
      if case .failure(let e) = settingValue(key, value) { throw ValidationError(e.message) }
    }

    func run() throws {
      let v = key == "output.folder" && !value.isEmpty ? absolutePath(value) : value
      try call(.configSet, .object(["key": .string(key), "value": .string(v)]), timeout: 10, json: output.json) {
        r in print("\(key) = \(text(r))")
      }
    }
  }
}

/// A setting's value as the config file writes it.
func text(_ v: JSONValue) -> String {
  switch v {
  case .string(let s): return "\"\(s)\""
  case .integer(let n): return String(n)
  case .number(let d): return d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : String(d)
  case .bool(let b): return String(b)
  default: return String(decoding: (try? v.canonicalCompact()) ?? [], as: UTF8.self)
  }
}

struct Last: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "The last capture's result.")
  @OptionGroup var output: Output

  func run() throws {
    // with --json, nothing yet is a failure document, as mimeo-mcp's last_result gives
    let reply = callApp(.last, timeout: 10)
    if case .success(.null) = reply {
      if output.json {
        emit(.object(["ok": .bool(false), "error": .string("capture"), "message": .string("no capture yet")]))
      }
      note("no capture yet")
      throw ExitCode(ExitStatus.failed.rawValue)
    }
    try report(reply, json: output.json, print: showCapture)
  }
}

// Usage errors exit 2, not ArgumentParser's 64.
do {
  var command = try MimeoCLI.parseAsRoot()
  try command.run()
} catch let e as ExitCode {
  exit(e.rawValue)
} catch {
  if MimeoCLI.exitCode(for: error) == .success {
    print(MimeoCLI.fullMessage(for: error))
    exit(0)
  }
  FileHandle.standardError.write(Data((MimeoCLI.fullMessage(for: error) + "\n").utf8))
  // with --json, a usage error is a failure document too, so a program reading standard output sees why
  if CommandLine.arguments.contains("--json") {
    let message = (error as? ValidationError)?.message ?? MimeoCLI.message(for: error)
    emit(.object(["ok": .bool(false), "error": .string("usage"), "message": .string(message)]))
  }
  exit(ExitStatus.usage.rawValue)
}
