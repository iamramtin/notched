// The capture MCP server: an MCPSession and its tools. Each tool is one request to the Mimeo app over its socket, so
// a tool's result is the JSON `mimeo … --json` prints, and the app, not the server, decides whether the client may
// capture.
import NotchedCore

public struct CaptureMCPServer {
  /// Sends one request to the app; `callApp` in use, a fake in tests.
  public typealias Call = (Method, JSONValue, Double) -> Result<JSONValue, CallFailure>

  private var session = MCPSession(name: "mimeo-mcp", version: Mimeo.version, tools: Self.tools.map(\.mcp))
  private let call: Call

  /// The protocol version agreed at initialize.
  public var protocolVersion: String? { session.protocolVersion }

  public init(call: @escaping Call) { self.call = call }

  struct Tool {
    let name: String
    let summary: String
    let method: Method
    let input: JSONValue
    let timeout: Double

    var mcp: MCPTool { MCPTool(name: name, summary: summary, input: input) }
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
        "Take a screenshot with the Mimeo app: the whole display, a region (given, a preset, or chosen by the person on an overlay), or a window. Returns the files written and the notch copy's record. The app asks the person before a client's first capture.",
      method: .capture,
      input: .object(["type": .string("object"), "properties": .object(captureProperties)]), timeout: 600),
    Tool(
      name: "record_start",
      summary:
        "Start recording the whole display or a region with the Mimeo app. Returns once recording, with the file's path.",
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

  /// The reply to one line, as one line without its newline; nil for notifications and for replies sent by the
  /// client.
  public mutating func handle(_ line: [UInt8]) -> [UInt8]? {
    let call = self.call
    return session.handle(line) { tool, arguments in
      guard let t = Self.tools.first(where: { $0.name == tool.name }) else {
        return (NotchedError(.usage, "no tool \(tool.name)").json, true)
      }
      return Self.run(t, arguments: arguments, call: call)
    }
  }

  /// A tool's output, and whether it failed.
  private static func run(_ tool: Tool, arguments: JSONValue, call: Call) -> (output: JSONValue, isError: Bool) {
    // checked here as the app would, so a bad argument is named without asking the app
    if case .failure(let e) = decodeCommand(method: tool.method.rawValue, params: arguments) {
      return (NotchedError(.usage, e.message).json, true)
    }
    switch call(tool.method, arguments, tool.timeout) {
    case .success(.null) where tool.method == .last:
      return (NotchedError(.capture, "no capture yet").json, true)
    case .success(let r):
      return (r, false)
    case .failure(let f):
      return (f.error.json, true)
    }
  }
}
