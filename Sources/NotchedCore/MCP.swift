// The Model Context Protocol over standard input and output: JSON-RPC 2.0, one message per line. A session answers
// initialize (negotiating the protocol version), ping, tools/list, and tools/call, ignores notifications and the
// client's own responses, and leaves running a tool to its server. Notched's notched-mcp and Mimeo's mimeo-mcp are
// both a session and a list of tools.
import Foundation

/// A tool as a session lists it.
public struct MCPTool: Equatable, Sendable {
  public let name: String
  public let summary: String
  /// The tool's input schema.
  public let input: JSONValue

  public init(name: String, summary: String, input: JSONValue) {
    self.name = name
    self.summary = summary
    self.input = input
  }

  /// The tool as tools/list describes it.
  public var description: JSONValue {
    .object(["name": .string(name), "description": .string(summary), "inputSchema": input])
  }
}

/// One client's conversation with an MCP server.
public struct MCPSession: Sendable {
  /// Protocol versions spoken, newest first.
  public static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

  public let name: String
  public let version: String
  public let instructions: String?
  public let tools: [MCPTool]
  /// The protocol version agreed at initialize.
  public private(set) var protocolVersion: String?

  public init(name: String, version: String, instructions: String? = nil, tools: [MCPTool]) {
    self.name = name
    self.version = version
    self.instructions = instructions
    self.tools = tools
  }

  /// The reply to one line of input, as one line without its newline; nil when nothing is owed (a notification, a
  /// response from the client, or a batch of them). `run` carries out a listed tool with its arguments, and returns
  /// the tool's JSON document and whether it is a failure.
  public mutating func handle(_ line: [UInt8], run: (MCPTool, JSONValue) -> (output: JSONValue, isError: Bool))
    -> [UInt8]?
  {
    let message: JSONValue
    do {
      message = try JSONValue.parse(line)
    } catch {
      return encode(Self.failure(.null, -32700, "Parse error"))
    }
    if let batch = message.arrayValue {
      guard !batch.isEmpty else { return encode(Self.failure(.null, -32600, "Invalid Request: empty batch")) }
      let replies = batch.compactMap { respond($0, run: run) }
      return replies.isEmpty ? nil : encode(.array(replies))
    }
    return respond(message, run: run).map(encode)
  }

  /// A message in compact canonical JSON; a reply that cannot be written so becomes an internal error that keeps
  /// its id.
  func encode(_ v: JSONValue) -> [UInt8] {
    if let bytes = try? v.canonicalCompact() { return bytes }
    let failure = Self.failure(v["id"] ?? .null, -32603, "Internal error: the reply cannot be written as JSON")
    return (try? failure.canonicalCompact())
      ?? Array(#"{"error":{"code":-32603,"message":"Internal error"},"id":null,"jsonrpc":"2.0"}"#.utf8)
  }

  static func failure(_ id: JSONValue, _ code: Int, _ message: String) -> JSONValue {
    .object([
      "jsonrpc": .string("2.0"), "id": id, "error": .object(["code": .integer(code), "message": .string(message)]),
    ])
  }

  static func success(_ id: JSONValue, _ result: JSONValue) -> JSONValue {
    .object(["jsonrpc": .string("2.0"), "id": id, "result": result])
  }

  mutating func respond(_ message: JSONValue, run: (MCPTool, JSONValue) -> (output: JSONValue, isError: Bool))
    -> JSONValue?
  {
    guard message.objectValue != nil, message["jsonrpc"]?.stringValue == "2.0",
      let method = message["method"]?.stringValue
    else {
      // a response from the client, or something that is not a request
      if message["result"] != nil || message["error"] != nil { return nil }
      return Self.failure(message["id"] ?? .null, -32600, "Invalid Request")
    }
    guard let id = message["id"] else { return nil }  // a notification: nothing is owed
    let params = message["params"] ?? .object([:])
    switch method {
    case "initialize":
      let asked = params["protocolVersion"]?.stringValue ?? ""
      let version = Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions[0]
      protocolVersion = version
      var result: [String: JSONValue] = [
        "protocolVersion": .string(version),
        "capabilities": .object(["tools": .object(["listChanged": .bool(false)])]),
        "serverInfo": .object(["name": .string(name), "version": .string(self.version)]),
      ]
      if let instructions { result["instructions"] = .string(instructions) }
      return Self.success(id, .object(result))
    case "ping":
      return Self.success(id, .object([:]))
    case "tools/list":
      return Self.success(id, .object(["tools": .array(tools.map(\.description))]))
    case "tools/call":
      guard let toolName = params["name"]?.stringValue else {
        return Self.failure(id, -32602, "Invalid params: no tool name")
      }
      guard let tool = tools.first(where: { $0.name == toolName }) else {
        return Self.failure(id, -32602, "Unknown tool: \(toolName)")
      }
      let arguments = params["arguments"] ?? .object([:])
      guard arguments.objectValue != nil else {
        return Self.failure(id, -32602, "Invalid params: arguments must be an object")
      }
      let (output, isError) = run(tool, arguments)
      guard let text = try? output.canonicalCompact() else {
        return Self.failure(id, -32603, "Internal error: the tool's result cannot be written as JSON")
      }
      var result: [String: JSONValue] = [
        "content": .array([.object(["type": .string("text"), "text": .string(String(decoding: text, as: UTF8.self))])]),
        "isError": .bool(isError),
      ]
      // structured content arrived with 2025-06-18, and must be an object
      if (protocolVersion ?? Self.protocolVersions[0]) >= "2025-06-18", output.objectValue != nil {
        result["structuredContent"] = output
      }
      return Self.success(id, .object(result))
    default:
      return Self.failure(id, -32601, "Method not found: \(method)")
    }
  }
}
