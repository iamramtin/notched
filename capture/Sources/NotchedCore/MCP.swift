// The capture MCP server's protocol: initialize, ping, tools/list, and tools/call over newline-delimited JSON-RPC.
// Each tool is one request to the Notched app over its socket, so a tool's result is the JSON `notched … --json`
// prints, and the app, not the server, decides whether the client may capture.
import NotchAtlasCore

public struct CaptureMCPServer {
  /// The protocol versions spoken, newest first.
  public static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

  /// Sends one request to the app; `callApp` in use, a fake in tests.
  public typealias Call = (Method, JSONValue, Double) -> Result<JSONValue, CallFailure>

  public private(set) var protocolVersion: String?
  private let call: Call

  public init(call: @escaping Call) { self.call = call }

  struct Tool {
    let name: String
    let summary: String
    let method: Method
    let input: JSONValue
    let timeout: Double
  }

  static let captureProperties: [String: JSONValue] = [
    "target": .object([
      "type": .string("string"), "enum": .array([.string("full"), .string("region"), .string("window")]),
      "description": .string("full (the default), region, or window"),
    ]),
    "rect": .object([
      "type": .string("array"), "items": .object(["type": .string("number")]), "minItems": .integer(4),
      "maxItems": .integer(4),
      "description": .string("For target region: [x, y, width, height] in the display's points from its top left"),
    ]),
    "preset": .object([
      "type": .string("string"),
      "enum": .array(Region.allCases.map { .string($0.rawValue) }),
      "description": .string("For target region: a preset region of the display"),
    ]),
    "window": .object([
      "type": .string("integer"), "description": .string("For target window: the window's id"),
    ]),
    "settings": .object([
      "type": .string("object"), "additionalProperties": .object(["type": .string("string")]),
      "description": .string(
        "Settings for this request by dotted key, values as text, such as {\"output.folder\": \"/tmp\", \"capture.delay\": \"2\"}"
      ),
    ]),
  ]

  static let tools: [Tool] = [
    Tool(
      name: "capture",
      summary:
        "Take a screenshot with the Notched app: the whole display, a region (given, a preset, or chosen by the person on an overlay), or a window. Returns the files written and the notch copy's record. The app asks the person before a client's first capture.",
      method: .capture,
      input: .object(["type": .string("object"), "properties": .object(captureProperties)]), timeout: 600),
    Tool(
      name: "record_start",
      summary:
        "Start recording the whole display or a region with the Notched app. Returns once recording, with the file's path.",
      method: .recordStart,
      input: .object([
        "type": .string("object"),
        "properties": .object(
          captureProperties.filter { $0.key != "window" }.merging(
            [
              "target": .object([
                "type": .string("string"), "enum": .array([.string("full"), .string("region")]),
                "description": .string("full (the default) or region"),
              ])
            ]
          ) { $1 }),
      ]), timeout: 600),
    Tool(
      name: "record_stop",
      summary:
        "Stop the running recording and return its file and record. A notch copy, when the display's profile allows one, is written afterwards: notchPath names it, and last_result shows notch.written true once it is complete.",
      method: .recordStop, input: .object(["type": .string("object"), "properties": .object([:])]), timeout: 60),
    Tool(
      name: "last_result", summary: "The last capture's or recording's result.", method: .last,
      input: .object(["type": .string("object"), "properties": .object([:])]), timeout: 10),
  ]

  /// The reply line for a message line; nil for notifications and for replies sent by the client.
  public mutating func handle(_ line: [UInt8]) -> [UInt8]? {
    guard let message = try? JSONValue.parse(line), case .object(let o) = message else {
      return try? RPC.line(RPC.failure(id: .null, .parse, "the message is not a JSON object"))
    }
    guard let method = o["method"]?.stringValue else { return nil }
    guard let id = o["id"] else { return nil }
    let params = o["params"] ?? .object([:])
    func reply(_ v: JSONValue) -> [UInt8]? { try? RPC.line(v) }
    switch method {
    case "initialize":
      let asked = params["protocolVersion"]?.stringValue ?? ""
      let version = Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions[0]
      protocolVersion = version
      return reply(
        RPC.success(
          id: id,
          result: .object([
            "protocolVersion": .string(version),
            "capabilities": .object(["tools": .object(["listChanged": .bool(false)])]),
            "serverInfo": .object(["name": .string("notched-mcp"), "version": .string(Notched.version)]),
          ])))
    case "ping":
      return reply(RPC.success(id: id, result: .object([:])))
    case "tools/list":
      return reply(
        RPC.success(
          id: id,
          result: .object([
            "tools": .array(
              Self.tools.map {
                .object(["name": .string($0.name), "description": .string($0.summary), "inputSchema": $0.input])
              })
          ])))
    case "tools/call":
      guard let name = params["name"]?.stringValue, let tool = Self.tools.first(where: { $0.name == name }) else {
        return reply(RPC.failure(id: id, .invalidParams, "no tool \(params["name"]?.stringValue ?? "named")"))
      }
      let output = run(tool, arguments: params["arguments"] ?? .object([:]))
      return reply(RPC.success(id: id, result: content(output)))
    default:
      return reply(RPC.failure(id: id, .methodNotFound, "no method \(method)"))
    }
  }

  /// A tool's output, and whether it failed.
  private func run(_ tool: Tool, arguments: JSONValue) -> (JSONValue, Bool) {
    func failure(_ code: String, _ message: String) -> (JSONValue, Bool) {
      (.object(["ok": .bool(false), "error": .string(code), "message": .string(message)]), true)
    }
    // checked here as the app would, so a bad argument is named without asking the app
    if case .failure(let e) = decodeCommand(method: tool.method.rawValue, params: arguments) {
      return failure("usage", e.message)
    }
    switch call(tool.method, arguments, tool.timeout) {
    case .success(.null) where tool.method == .last:
      return failure("capture", "no capture yet")
    case .success(let r):
      return (r, false)
    case .failure(let f):
      return failure(f.code, f.message)
    }
  }

  private func content(_ output: (JSONValue, Bool)) -> JSONValue {
    let text = String(decoding: (try? output.0.canonicalCompact()) ?? [], as: UTF8.self)
    var result: [String: JSONValue] = [
      "content": .array([.object(["type": .string("text"), "text": .string(text)])]), "isError": .bool(output.1),
    ]
    if (protocolVersion ?? Self.protocolVersions[0]) >= "2025-06-18", case .object = output.0 {
      result["structuredContent"] = output.0
    }
    return .object(result)
  }
}
