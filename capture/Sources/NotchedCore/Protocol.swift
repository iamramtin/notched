// The protocol between the app and its clients (the notched command line and notched-mcp): JSON-RPC 2.0, one
// message per line, over a Unix socket. Messages use NotchAtlas's canonical JSON.
import Foundation
import NotchAtlasCore

/// The app's methods.
public enum Method: String, CaseIterable, Sendable {
  case capture
  case recordStart = "record.start"
  case recordStop = "record.stop"
  case status
  case configGet = "config.get"
  case configSet = "config.set"
  case last
}

public enum RPC {
  /// JSON-RPC's own error codes, and one for the app's failures, whose `data.error` is a NotchAtlas error code.
  public enum Code: Int, Sendable {
    case parse = -32700
    case invalidRequest = -32600
    case methodNotFound = -32601
    case invalidParams = -32602
    case internalError = -32603
    case failed = -32000
  }

  public static func request(id: Int, method: Method, params: JSONValue = .object([:])) -> JSONValue {
    .object(["jsonrpc": .string("2.0"), "id": .integer(id), "method": .string(method.rawValue), "params": params])
  }

  public static func success(id: JSONValue, result: JSONValue) -> JSONValue {
    .object(["jsonrpc": .string("2.0"), "id": id, "result": result])
  }

  public static func failure(id: JSONValue, _ code: Code, _ message: String) -> JSONValue {
    .object([
      "jsonrpc": .string("2.0"), "id": id,
      "error": .object(["code": .integer(code.rawValue), "message": .string(message)]),
    ])
  }

  /// The app's failure: code -32000 with the NotchAtlas error code in `data.error`.
  public static func failure(id: JSONValue, _ e: AtlasError) -> JSONValue {
    .object([
      "jsonrpc": .string("2.0"), "id": id,
      "error": .object([
        "code": .integer(Code.failed.rawValue), "message": .string(e.message),
        "data": .object(["error": .string(e.code.rawValue)]),
      ]),
    ])
  }

  /// One line: the message's compact canonical JSON and a newline.
  public static func line(_ message: JSONValue) throws -> [UInt8] { try message.canonicalCompact() + [0x0a] }

  /// A reply's outcome: its result, or its failure as a NotchAtlas error (JSON-RPC's own errors as usage errors).
  public static func outcome(_ reply: JSONValue) -> Result<JSONValue, AtlasError> {
    if let r = reply["result"] { return .success(r) }
    guard let e = reply["error"] else { return .failure(AtlasError(.capture, "the app sent a reply with no result")) }
    let message = e["message"]?.stringValue ?? "the app reported a failure"
    if let raw = e["data"]?["error"]?.stringValue {
      // an app failure; a code this client doesn't know is still a failure, not a usage error
      return .failure(AtlasError(ErrorCode(rawValue: raw) ?? .capture, message))
    }
    return .failure(AtlasError(.usage, message))
  }
}

extension RPC {
  /// The reply line for a request line. Malformed requests, unknown methods, and bad params are answered here;
  /// a valid request's command is carried out by `run`. A notification (a request without an id) is run and gets
  /// no reply, as JSON-RPC asks.
  public static func respond(
    to line: [UInt8], run: (Command) async -> Result<JSONValue, AtlasError>
  ) async -> [UInt8] {
    func reply(_ v: JSONValue) -> [UInt8] { (try? RPC.line(v)) ?? [] }
    guard let request = try? JSONValue.parse(line) else {
      return reply(failure(id: .null, .parse, "the request is not JSON"))
    }
    guard case .object(let o) = request else { return reply(failure(id: .null, .invalidRequest, "expected an object")) }
    let id = o["id"]
    if let id {
      switch id {
      case .integer, .string, .null: break
      default: return reply(failure(id: .null, .invalidRequest, "id must be a number, a string, or null"))
      }
    }
    let rid = id ?? .null
    guard o["jsonrpc"] == .string("2.0") else {
      return reply(failure(id: rid, .invalidRequest, "jsonrpc must be \"2.0\""))
    }
    guard let method = o["method"]?.stringValue else {
      return reply(failure(id: rid, .invalidRequest, "method must be a string"))
    }
    let command: Command
    switch decodeCommand(method: method, params: o["params"]) {
    case .success(let c): command = c
    case .failure(let e): return id == nil ? [] : reply(failure(id: rid, e.code, e.message))
    }
    let outcome = await run(command)
    guard id != nil else { return [] }
    switch outcome {
    case .success(let r): return reply(success(id: rid, result: r))
    case .failure(let e): return reply(failure(id: rid, e))
    }
  }
}

/// The command line's exit status: 0 ok, 1 failed, 2 usage, 3 the app is unreachable.
public enum ExitStatus: Int32, Sendable {
  case ok = 0
  case failed = 1
  case usage = 2
  case unreachable = 3

  public init(_ e: AtlasError?) {
    guard let e else {
      self = .ok
      return
    }
    switch e.code {
    case .usage: self = .usage
    default: self = .failed
    }
  }
}
