import Foundation
import NotchedCore
import NotchedTestSupport
import NotchedTools
import Testing

#if canImport(CoreGraphics)
  import CoreGraphics
#endif

/// Whether a built-in display is active. A CI virtual machine has none: the tool is then a `display` error.
private let hasBuiltIn: Bool = {
  #if os(macOS)
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(32, &ids, &count) == .success else { return false }
    return ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) != 0 }
  #else
    return false
  #endif
}()

@Suite struct ReportedToolTests {
  func started() throws -> MCPServer {
    var s = MCPServer(profileDirectories: [])
    _ = try call(&s, #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#)
    return s
  }

  /// The tool is listed, takes no arguments, and says what it returns is reported geometry.
  @Test func theToolIsListedWithNoProperties() throws {
    var s = try started()
    let list = try #require(try call(&s, #"{"jsonrpc":"2.0","id":"l","method":"tools/list"}"#))
    let tool = try #require(
      list["result"]?["tools"]?.arrayValue?.first { $0["name"]?.stringValue == "get_reported_geometry" })
    #expect(tool["inputSchema"]?["properties"]?.objectValue?.isEmpty == true)
    #expect(tool["inputSchema"]?["additionalProperties"] == .bool(false))
    let summary = try #require(tool["description"]?.stringValue)
    #expect(summary.contains("never the real outline") && summary.contains("never raises"))
  }

  /// On the main actor: the reader asserts that it runs there, as the command line and the server's loop do.
  @MainActor
  @Test(.enabled(if: hasBuiltIn, "needs an active built-in display"))
  func theResultIsTheOperationsDocumentAndHoldsNothingPrivate() throws {
    var s = try started()
    let r = try tool(&s, "get_reported_geometry", "{}")["result"]
    #expect(r?["isError"] == .bool(false))
    let text = try #require(r?["content"]?[0]?["text"]?.stringValue)
    let expected = String(decoding: try Operations.reportedGeometry().canonicalCompact(), as: UTF8.self)
    #expect(text == expected, "the same bytes the command line prints")
    #expect(try r?["structuredContent"]?.canonicalCompact() == Array(expected.utf8))
    #expect(validateReportedGeometry(try #require(r?["structuredContent"]?["record"])).ok)
    #expect(privateFieldsFound(in: text) == [])
    // arguments are ignored, as an unknown argument is on every tool
    let extra = try tool(&s, "get_reported_geometry", #"{"x":1}"#)["result"]
    #expect(extra?["content"]?[0]?["text"]?.stringValue == text)
  }

  /// On the main actor, as the reader requires: off it the reader traps, display or not.
  @MainActor
  @Test(.enabled(if: !hasBuiltIn, "without a built-in display the tool is a display error"))
  func withoutABuiltInDisplayTheToolIsADisplayError() throws {
    var s = try started()
    let r = try tool(&s, "get_reported_geometry", "{}")["result"]
    #expect(r?["isError"] == .bool(true) && r?["structuredContent"]?["error"] == .string("display"))
  }
}
