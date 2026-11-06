// The app's methods as typed commands: each request's params checked and decoded, with an error that names the bad
// field. Settings given with a command form the command-line layer of the settings.
import NotchedCore

/// What a capture or recording takes.
public enum CaptureSpec: Equatable, Sendable {
  /// The whole display.
  case full
  /// A preset region of the display.
  case preset(Region)
  /// A region in the display's top-left points.
  case rect(Rect<DisplayPoints>)
  /// A window, by its window id.
  case window(UInt32)
  /// Chosen on the overlay: a region, or a window in window mode.
  case choose(windowMode: Bool)
}

public enum Command: Equatable, Sendable {
  /// A screenshot, with settings by dotted key for the command-line layer.
  case capture(CaptureSpec, settings: [String: String])
  case recordStart(CaptureSpec, settings: [String: String])
  case recordStop
  case status
  /// One setting, or all of them.
  case configGet(String?)
  case configSet(String, TOMLValue)
  case last

  public var method: Method {
    switch self {
    case .capture: return .capture
    case .recordStart: return .recordStart
    case .recordStop: return .recordStop
    case .status: return .status
    case .configGet: return .configGet
    case .configSet: return .configSet
    case .last: return .last
    }
  }
}

/// A request that can't be carried out as sent, with its JSON-RPC code.
public struct RequestError: Error, Equatable, Sendable {
  public let code: RPC.Code
  public let message: String
  public init(_ code: RPC.Code, _ message: String) {
    self.code = code
    self.message = message
  }
}

/// The command a request asks for.
///
///     decodeCommand(method: "capture", params: ["target": "region", "rect": [10, 20, 300, 200]])
///     // .capture(.rect(x 10, y 20, 300×200), settings: [:])
///     decodeCommand(method: "capture", params: ["target": "region"])  // .capture(.choose(windowMode: false), …)
public func decodeCommand(method name: String, params: JSONValue?) -> Result<Command, RequestError> {
  guard let method = Method(rawValue: name) else {
    return .failure(RequestError(.methodNotFound, "no method \(name)"))
  }
  let p = params ?? .object([:])
  guard case .object(let fields) = p else { return .failure(RequestError(.invalidParams, "params must be an object")) }
  func bad(_ m: String) -> Result<Command, RequestError> { .failure(RequestError(.invalidParams, m)) }
  func only(_ allowed: Set<String>) -> String? {
    fields.keys.sorted().first { !allowed.contains($0) }
  }
  switch method {
  case .capture, .recordStart:
    let record = method == .recordStart
    if let extra = only(["target", "rect", "preset", "window", "settings"]) { return bad("unknown param \(extra)") }
    let spec: CaptureSpec
    switch decodeSpec(fields, record: record) {
    case .success(let s): spec = s
    case .failure(let e): return .failure(e)
    }
    let settings: [String: String]
    switch decodeSettings(fields["settings"]) {
    case .success(let s): settings = s
    case .failure(let e): return .failure(e)
    }
    return .success(record ? .recordStart(spec, settings: settings) : .capture(spec, settings: settings))
  case .recordStop, .status, .last:
    if let extra = only([]) { return bad("unknown param \(extra)") }
    return .success(method == .recordStop ? .recordStop : method == .status ? .status : .last)
  case .configGet:
    if let extra = only(["key"]) { return bad("unknown param \(extra)") }
    guard let k = fields["key"] else { return .success(.configGet(nil)) }
    guard let key = k.stringValue, settingKeys.contains(key) else {
      return bad("key: \(k.stringValue ?? k.typeName) is not a setting")
    }
    return .success(.configGet(key))
  case .configSet:
    if let extra = only(["key", "value"]) { return bad("unknown param \(extra)") }
    guard let key = fields["key"]?.stringValue else { return bad("key: a setting's dotted name is required") }
    guard let raw = fields["value"]?.stringValue else { return bad("value: the value as text is required") }
    switch settingValue(key, raw) {
    case .success(let v): return .success(.configSet(key, v))
    case .failure(let e): return bad(e.message)
    }
  }
}

private func decodeSpec(_ f: [String: JSONValue], record: Bool) -> Result<CaptureSpec, RequestError> {
  func bad(_ m: String) -> Result<CaptureSpec, RequestError> { .failure(RequestError(.invalidParams, m)) }
  let target = f["target"]?.stringValue ?? "full"
  let given = ["rect", "preset", "window"].filter { f[$0] != nil }
  guard given.count <= 1 else {
    return bad("give one of rect, preset, or window, not \(given.joined(separator: " and "))")
  }
  switch target {
  case "full":
    guard given.isEmpty else { return bad("\(given[0]) needs target region or window") }
    return .success(.full)
  case "region":
    if let r = f["rect"] {
      let n = r.arrayValue?.compactMap(\.doubleValue) ?? []
      guard r.arrayValue?.count == 4, n.count == 4, n.allSatisfy({ $0.isFinite }) else {
        return bad("rect: expected [x, y, width, height] in points")
      }
      guard n[2] >= 1, n[3] >= 1 else { return bad("rect: width and height must be at least 1 point") }
      return .success(.rect(Rect(x: n[0], y: n[1], width: n[2], height: n[3])))
    }
    if let p = f["preset"] {
      guard let name = p.stringValue, let region = Region(name: name) else {
        return bad("preset: expected one of " + Region.allCases.map(\.rawValue).joined(separator: ", "))
      }
      return .success(.preset(region))
    }
    guard given.isEmpty else { return bad("\(given[0]) needs target window") }
    return .success(.choose(windowMode: false))
  case "window":
    guard !record else { return bad("target: windows are captured as screenshots only") }
    if let w = f["window"] {
      guard let id = w.intValue, id > 0, id <= Int(UInt32.max) else { return bad("window: expected a window id") }
      return .success(.window(UInt32(id)))
    }
    guard given.isEmpty else { return bad("\(given[0]) needs target region") }
    return .success(.choose(windowMode: true))
  default:
    return bad("target: expected full, region" + (record ? "" : ", or window"))
  }
}

private func decodeSettings(_ v: JSONValue?) -> Result<[String: String], RequestError> {
  guard let v else { return .success([:]) }
  guard case .object(let o) = v else {
    return .failure(RequestError(.invalidParams, "settings: expected an object of dotted keys"))
  }
  var out: [String: String] = [:]
  for (k, value) in o {
    guard let raw = value.stringValue else {
      return .failure(RequestError(.invalidParams, "settings.\(k): expected the value as text"))
    }
    if case .failure(let e) = settingValue(k, raw) {
      return .failure(RequestError(.invalidParams, "settings: \(e.message)"))
    }
    out[k] = raw
  }
  return .success(out)
}

/// Every setting's dotted name.
public let settingKeys: [String] = keyDefinitions.map(\.name)

/// A setting's value from text, as the environment and the command line give it, checked against the key's type
/// and range.
public func settingValue(_ key: String, _ raw: String) -> Result<TOMLValue, NotchedError> {
  guard let def = keyDefinitions.first(where: { $0.name == key }) else {
    return .failure(NotchedError(.usage, "\(key) is not a setting"))
  }
  switch check(parseLoose(raw, def), def) {
  case .success(let v): return .success(v)
  case .failure(let f): return .failure(NotchedError(.usage, "\(key): \(f.description)"))
  }
}

extension Settings {
  /// The settings by dotted key, as JSON.
  public var json: JSONValue {
    .object(Dictionary(uniqueKeysWithValues: keyDefinitions.map { ($0.name, values[$0.path].map(\.json) ?? .null) }))
  }
}

extension TOMLValue {
  /// The value as JSON: tables as objects, arrays as arrays.
  public var json: JSONValue {
    switch self {
    case .string(let s): return .string(s)
    case .integer(let n): return .integer(n)
    case .float(let d): return d.isFinite ? .number(d) : .string(text)
    case .bool(let b): return .bool(b)
    case .array(let a): return .array(a.map(\.json))
    case .table(let t): return .object(t.mapValues(\.json))
    }
  }
}
