import Foundation
import NotchedCore
import NotchedTools
import Testing

/// An argument of the wrong JSON type, null included, is a usage error naming it and the type, on every tool.
@Suite struct MCPArgumentTypeTests {
  static let geometryJSON =
    #"{"panelWidth":3024,"panelHeight":1964,"framebufferWidth":3024,"framebufferHeight":1964,"pointWidth":1512,"pointHeight":982}"#

  func started() -> MCPServer {
    var s = MCPServer(profileDirectories: [packageRoot.appendingPathComponent("vectors").path])
    _ = try? call(&s, #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#)
    return s
  }

  /// The tool's error: `isError`, code `usage`, and the exact message.
  func expectUsage(
    _ name: String, _ arguments: String, _ message: String, sourceLocation: SourceLocation = #_sourceLocation
  )
    throws
  {
    var s = started()
    let r = try tool(&s, name, arguments)["result"]
    #expect(r?["isError"] == .bool(true), "\(name) \(arguments)", sourceLocation: sourceLocation)
    #expect(r?["structuredContent"]?["ok"] == .bool(false), "\(name) \(arguments)", sourceLocation: sourceLocation)
    #expect(
      r?["structuredContent"]?["error"]?.stringValue == "usage", "\(name) \(arguments)", sourceLocation: sourceLocation)
    #expect(
      r?["structuredContent"]?["message"]?.stringValue == message, "\(name) \(arguments)",
      sourceLocation: sourceLocation)
  }

  func result(_ name: String, _ arguments: String) throws -> JSONValue? {
    var s = started()
    let r = try tool(&s, name, arguments)["result"]
    #expect(r?["isError"] == .bool(false), "\(name) \(arguments)")
    return r?["structuredContent"]
  }

  @Test func listDisplaysRefusesArgumentsThatAreNotAnObject() throws {
    var s = started()
    let r = try #require(
      try call(&s, #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_displays","arguments":[1]}}"#)
    )
    #expect(r["error"]?["code"]?.intValue == -32602)
    #expect(r["error"]?["message"]?.stringValue == "Invalid params: arguments must be an object")
  }

  @Test func getProfileRefusesANumberForProfile() throws {
    try expectUsage("get_profile", #"{"profile":5}"#, "profile must be a string")
  }

  @Test func getCoverageRefusesANumberForDisplayMode() throws {
    try expectUsage(
      "get_coverage", #"{"profile":"\#(seedVector)","display_mode":1512}"#, "display_mode must be a string")
  }

  @Test func exportPathRefusesAStringForOffset() throws {
    try expectUsage(
      "export_path", #"{"profile":"\#(seedVector)","format":"points","offset":"4"}"#, "offset must be a number")
  }

  @Test func transformRefusesAStringForPoints() throws {
    try expectUsage(
      "transform", #"{"points":"x","from":"panel-px","to":"display-pt","geometry":\#(Self.geometryJSON)}"#,
      "points must be an array")
  }

  @Test func validateShapeRefusesANumberForSpace() throws {
    try expectUsage(
      "validate_shape", #"{"profile":"\#(seedVector)","svg_or_path":"M0 0 H1 V1 Z","space":5}"#,
      "space must be a string")
  }

  /// The four arguments of the picture path, wrong-typed, are named whatever the platform.
  @Test func validateShapeRefusesWrongTypedPictureArguments() throws {
    let base = #""profile":"\#(seedVector)""#
    try expectUsage("validate_shape", #"{\#(base),"image":5}"#, "image must be a string")
    try expectUsage("validate_shape", #"{\#(base),"image":"a.png","ink":5}"#, "ink must be a string")
    try expectUsage(
      "validate_shape", #"{\#(base),"image":"a.png","ink":"000000","ink_tolerance":"8"}"#,
      "ink_tolerance must be a number")
    try expectUsage(
      "validate_shape", #"{\#(base),"image":"a.png","ink":"000000","region":"x"}"#, "region must be an array")
    try expectUsage(
      "validate_shape", #"{\#(base),"svg_or_path":"M0 0 H1 V1 Z","tolerance":null}"#, "tolerance must be a number")
  }

  /// The property names each tool declares, pinned: a property dropped or renamed in a tool's schema fails
  /// `everyToolDeclaresItsPinnedProperties`, and the sweep below walks only what is pinned here.
  static let pinnedProperties: [String: Set<String>] = [
    "list_displays": [],
    "get_reported_geometry": [],
    "get_profile": ["profile"],
    "get_coverage": ["profile", "display_mode"],
    "export_path": ["profile", "format", "offset"],
    "transform": ["points", "from", "to", "display", "geometry"],
    "validate_shape": [
      "profile", "svg_or_path", "image", "ink", "ink_tolerance", "region", "tolerance", "space", "display", "geometry",
    ],
  ]

  func listedTools() throws -> [JSONValue] {
    var s = started()
    let list = try #require(try call(&s, #"{"jsonrpc":"2.0","id":"l","method":"tools/list"}"#))
    return list["result"]?["tools"]?.arrayValue ?? []
  }

  /// Each tool lists exactly the properties pinned for it, and no tool is unpinned.
  @Test func everyToolDeclaresItsPinnedProperties() throws {
    let tools = try listedTools()
    #expect(Set(tools.compactMap { $0["name"]?.stringValue }) == Set(Self.pinnedProperties.keys))
    #expect(tools.count == Self.pinnedProperties.count)
    for t in tools {
      let name = try #require(t["name"]?.stringValue)
      let declared = Set(t["inputSchema"]?["properties"]?.objectValue?.keys.map { $0 } ?? [])
      #expect(declared == Self.pinnedProperties[name], "\(name) declares \(declared.sorted())")
      #expect(t["inputSchema"]?["additionalProperties"] == .bool(false), "\(name) is closed")
    }
  }

  /// Every pinned property of every tool, alone and wrong, is named; null is wrong for each.
  @Test func everyDeclaredPropertyRefusesAWrongTypeAndNull() throws {
    let tools = try listedTools()
    let pinned = Self.pinnedProperties.values.reduce(0) { $0 + $1.count }
    #expect(pinned == 21, "the pinned list has the properties the sweep expects")
    var checked = 0
    for t in tools {
      let name = try #require(t["name"]?.stringValue)
      for property in Self.pinnedProperties[name] ?? [] {
        let spec = try #require(t["inputSchema"]?["properties"]?[property], "\(name).\(property) is declared")
        let type = try #require(spec["type"]?.stringValue, "\(name).\(property) has a type")
        let article = ["array": "an array", "object": "an object", "integer": "an integer"][type] ?? "a \(type)"
        let wrong = type == "string" ? "42" : #""x""#
        for value in [wrong, "null"] {
          try expectUsage(name, #"{"\#(property)":\#(value)}"#, "\(property) must be \(article)")
          checked += 1
        }
      }
    }
    // a literal, not derived from `pinned`: a sweep that skipped a tool would still match a count taken from its own loop
    #expect(checked == 42, "each of the 21 pinned properties was checked with a wrong type and with null")
  }

  @Test func anUnknownArgumentIsIgnored() throws {
    let plain = try result("get_profile", #"{"profile":"\#(seedVector)"}"#)
    let extra = try result("get_profile", #"{"profile":"\#(seedVector)","x":null}"#)
    #expect(try plain?.canonicalCompact() == extra?.canonicalCompact())
  }

  @Test func nullIsAWrongTypeNotAnAbsentArgument() throws {
    try expectUsage(
      "transform", #"{"points":[[1,2]],"from":"panel-px","to":"display-pt","geometry":null,"display":1}"#,
      "geometry must be an object")
  }

  @Test func aWrongTypedNestedGeometryFieldIsNamed() throws {
    try expectUsage(
      "transform",
      #"{"points":[[1,2]],"from":"panel-px","to":"display-pt","geometry":{"panelWidth":3024,"panelHeight":1964,"framebufferWidth":3024,"framebufferHeight":1964,"pointWidth":1512,"pointHeight":982,"originX":"5"}}"#,
      "geometry.originX must be a number")
  }

  @Test func anAbsentArgumentTakesItsDefault() throws {
    let p = try Operations.loadProfile(seedVector)
    let plain = try result("export_path", #"{"profile":"\#(seedVector)","format":"svg-path"}"#)
    let zero = try result("export_path", #"{"profile":"\#(seedVector)","format":"svg-path","offset":0}"#)
    #expect(try plain?.canonicalCompact() == zero?.canonicalCompact())
    let coverage = try result("get_coverage", #"{"profile":"\#(seedVector)"}"#)
    #expect(try coverage?.canonicalCompact() == Operations.coverage(p, mode: nil).canonicalCompact())
    let shape = #""profile":"\#(seedVector)","svg_or_path":"M0 0 H1 V1 Z""#
    let noSpace = try result("validate_shape", "{\(shape)}")
    let panel = try result("validate_shape", #"{\#(shape),"space":"panel-px"}"#)
    #expect(try noSpace?.canonicalCompact() == panel?.canonicalCompact())
  }

  @Test func aWholeDecimalIsAnIntegerAndAnIntegerIsANumber() throws {
    let doc = try result(
      "transform",
      #"{"points":[[1,2]],"from":"panel-px","to":"display-pt","display":1.0,"geometry":\#(Self.geometryJSON)}"#)
    #expect(doc?["ok"] == .bool(true))
    _ = try result("export_path", #"{"profile":"\#(seedVector)","format":"svg-path","offset":4}"#)
  }
}
