import Foundation
import NotchAtlasCore
import NotchedCore
import Testing

/// What a fake app was asked.
final class Asked: @unchecked Sendable {
  var calls: [(NotchedCore.Method, JSONValue, Double)] = []
}

@Suite struct MCPTests {
  func server(_ answer: @escaping (NotchedCore.Method) -> Result<JSONValue, CallFailure>) -> (CaptureMCPServer, Asked) {
    let asked = Asked()
    let s = CaptureMCPServer { method, params, timeout in
      asked.calls.append((method, params, timeout))
      return answer(method)
    }
    return (s, asked)
  }

  func send(_ s: inout CaptureMCPServer, _ text: String) throws -> JSONValue? {
    guard let out = s.handle(Array(text.utf8)) else { return nil }
    #expect(out.last == 0x0a)
    return try JSONValue.parse(Array(out.dropLast()))
  }

  @Test func initializeAgreesOnAVersionAndListsFourTools() throws {
    var (s, _) = server { _ in .success(.null) }
    let i = try #require(
      try send(&s, #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#))
    #expect(i["result"]?["protocolVersion"] == .string("2025-06-18"))
    #expect(i["result"]?["serverInfo"]?["name"] == .string("notched-mcp"))
    #expect(try send(&s, #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
    let old = try #require(
      try send(&s, #"{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#))
    #expect(old["result"]?["protocolVersion"] == .string(CaptureMCPServer.protocolVersions[0]))
    let list = try #require(try send(&s, #"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#))
    let names = list["result"]?["tools"]?.arrayValue?.compactMap { $0["name"]?.stringValue }
    #expect(names == ["capture", "record_start", "record_stop", "last_result"])
    #expect(try send(&s, #"{"jsonrpc":"2.0","id":4,"method":"ping"}"#)?["result"] == .object([:]))
    #expect(try send(&s, #"{"jsonrpc":"2.0","id":5,"method":"resources/list"}"#)?["error"]?["code"] == .integer(-32601))
    #expect(try send(&s, "not json")?["error"]?["code"] == .integer(-32700))
  }

  /// A tool's result is the app's JSON, as `notched … --json` prints it, sent to the app unchanged.
  @Test func aCaptureIsOneRequestToTheApp() throws {
    let record: JSONValue = .object(["ok": .bool(true), "path": .string("/tmp/a.png")])
    var (s, asked) = server { _ in .success(record) }
    _ = try send(&s, #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#)
    let r = try #require(
      try send(
        &s,
        #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"capture","arguments":{"target":"region","preset":"top-half"}}}"#
      ))
    #expect(r["result"]?["isError"] == .bool(false))
    #expect(r["result"]?["structuredContent"] == record)
    #expect(r["result"]?["content"]?[0]?["text"] == .string(#"{"ok":true,"path":"/tmp/a.png"}"#))
    #expect(asked.calls.count == 1 && asked.calls[0].0 == .capture && asked.calls[0].2 == 600)
    #expect(asked.calls[0].1["preset"] == .string("top-half"))
  }

  @Test func failuresAreToolErrors() throws {
    var (s, asked) = server { m in
      switch m {
      case .recordStop: return .failure(.failed(AtlasError(.capture, "no recording is running")))
      case .last: return .success(.null)
      default: return .failure(.unreachable("the Notched app is not running"))
      }
    }
    func call(_ name: String, _ args: String = "{}") throws -> JSONValue? {
      try send(
        &s, #"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"\#(name)","arguments":\#(args)}}"#
      )?["result"]
    }
    let stop = try #require(try call("record_stop"))
    #expect(stop["isError"] == .bool(true) && stop["structuredContent"]?["error"] == .string("capture"))
    #expect(try call("last_result")?["structuredContent"]?["message"] == .string("no capture yet"))
    #expect(try call("record_start")?["structuredContent"]?["error"] == .string("unreachable"))
    // a bad argument is named without asking the app
    let before = asked.calls.count
    let bad = try #require(try call("capture", #"{"target":"region","rect":[1,2,3]}"#))
    #expect(bad["isError"] == .bool(true) && bad["structuredContent"]?["error"] == .string("usage"))
    #expect(asked.calls.count == before)
    let window = try #require(try call("record_start", #"{"target":"window"}"#))
    #expect(window["structuredContent"]?["error"] == .string("usage"))
    let unknown = try #require(
      try send(&s, #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"delete_everything"}}"#))
    #expect(unknown["error"]?["code"] == .integer(-32602))
  }

  @Test func olderClientsGetTextOnly() throws {
    var (s, _) = server { _ in .success(.object(["ok": .bool(true)])) }
    _ = try send(&s, #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}"#)
    let r = try #require(
      try send(&s, #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"last_result"}}"#))
    #expect(r["result"]?["structuredContent"] == nil && r["result"]?["content"] != nil)
  }
}
