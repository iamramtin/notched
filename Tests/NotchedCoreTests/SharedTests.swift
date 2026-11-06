import Foundation
import NotchedCore
import Testing

@Suite struct MCPSessionTests {
  let tool = MCPTool(name: "echo", summary: "Returns its arguments", input: .object(["type": .string("object")]))

  func reply(_ session: inout MCPSession, _ text: String, output: JSONValue = .object(["ok": .bool(true)]))
    throws -> JSONValue?
  {
    guard let line = session.handle(Array(text.utf8), run: { _, _ in (output, false) }) else { return nil }
    #expect(!line.contains(0x0a), "one line, without its newline")
    return try JSONValue.parse(line)
  }

  @Test func anUnwritableResultIsAnErrorThatKeepsItsID() throws {
    var s = MCPSession(name: "test", version: "0", tools: [tool])
    let r = try reply(
      &s, #"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"echo"}}"#, output: .number(1e300))
    #expect(r?["id"] == .integer(7))
    #expect(r?["error"]?["code"] == .integer(-32603))
  }

  @Test func structuredContentOnlyForObjectsFromItsVersion() throws {
    var s = MCPSession(name: "test", version: "0", tools: [tool])
    _ = try reply(&s, #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#)
    let call = #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"echo"}}"#
    #expect(try reply(&s, call)?["result"]?["structuredContent"] == .object(["ok": .bool(true)]))
    #expect(try reply(&s, call, output: .array([]))?["result"]?["structuredContent"] == nil)
    var old = MCPSession(name: "test", version: "0", tools: [tool])
    _ = try reply(&old, #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}"#)
    #expect(try reply(&old, call)?["result"]?["structuredContent"] == nil)
  }

  @Test func notificationsAndClientResponsesAreOwedNothing() throws {
    var s = MCPSession(name: "test", version: "0", tools: [tool])
    #expect(try reply(&s, #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
    #expect(try reply(&s, #"{"jsonrpc":"2.0","id":3,"result":{}}"#) == nil)
    #expect(try reply(&s, #"{"id":4,"method":"ping"}"#)?["error"]?["code"] == .integer(-32600), "jsonrpc is required")
  }
}

@Suite struct SharedErrorTests {
  @Test func everyCodeHasItsExitStatus() {
    for code in ErrorCode.allCases {
      let want: Int32 = code == .usage ? 2 : code == .unreachable ? 3 : 1
      #expect(NotchedError(code, "x").exitStatus == want, "\(code)")
    }
  }
}

@Suite struct ProfileChoiceTests {
  @Test func theMostTrustedIsChosen() throws {
    let seed = try syntheticProfile(status: .seed)
    #expect(mostTrusted([]) == nil)
    #expect(mostTrusted([seed]) == seed)
    let measured = try syntheticProfile(status: .measured, id: "synthetic-measured")
    #expect(mostTrusted([seed, measured, seed]) == measured)
  }

  /// Only profiles for the key are candidates, however trusted another display's profile is.
  @Test func theMostTrustedForAKeyIgnoresOtherDisplays() throws {
    let seed = try syntheticProfile(status: .seed)
    var other = try syntheticProfile(status: .validated, id: "synthetic-other")
    other.key.displayProduct += 1
    other = try other.sealed()
    let measured = try syntheticProfile(status: .measured, id: "synthetic-measured")
    #expect(mostTrusted([other, seed], for: seed.key)?.id == seed.id)
    #expect(mostTrusted([other, seed, measured], for: seed.key)?.id == measured.id)
    #expect(mostTrusted([other], for: seed.key) == nil)
    #expect(mostTrusted([seed, measured], for: other.key) == nil)
  }

  /// Among equally trusted profiles, the most recently measured wins, wherever it sits in the list.
  @Test func theNewestOfEquallyTrustedIsChosen() throws {
    var older = try syntheticProfile(status: .measured, id: "synthetic-older")
    older.measurements[0].date = "2026-01-01"
    older = try older.sealed()
    let newer = try syntheticProfile(status: .measured, id: "synthetic-newer")
    #expect(mostTrusted([older, newer], for: newer.key)?.id == newer.id)
    #expect(mostTrusted([newer, older], for: newer.key)?.id == newer.id)
  }
}
