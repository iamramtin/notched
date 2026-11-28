import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import NotchedTools
import Testing

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
let seedVector = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path

/// One request through a server, its reply parsed.
func call(_ server: inout MCPServer, _ request: String) throws -> JSONValue? {
  try server.handle(Array(request.utf8)).map { try JSONValue.parse($0) }
}

func tool(_ server: inout MCPServer, _ name: String, _ arguments: String, id: Int = 9) throws -> JSONValue {
  try #require(
    try call(
      &server,
      #"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"name":"\#(name)","arguments":\#(arguments)}}"#
    ))
}

@Suite struct MCPServerTests {
  func started(_ version: String = "2025-11-25") throws -> MCPServer {
    var s = MCPServer(profileDirectories: [packageRoot.appendingPathComponent("vectors").path])
    _ = try call(&s, #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"\#(version)"}}"#)
    return s
  }

  @Test func initializeNegotiatesTheVersion() throws {
    for (asked, agreed) in [
      ("2025-06-18", "2025-06-18"), ("2024-11-05", "2024-11-05"), ("2099-01-01", MCPSession.protocolVersions[0]),
    ] {
      var s = MCPServer(profileDirectories: [])
      let r = try #require(
        try call(&s, #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"\#(asked)"}}"#))
      #expect(r["result"]?["protocolVersion"]?.stringValue == agreed)
      #expect(r["result"]?["capabilities"]?["tools"] != nil)
      #expect(r["result"]?["serverInfo"]?["name"]?.stringValue == "notched-mcp")
      #expect(r["id"]?.intValue == 1)
    }
  }

  @Test func listsTheSevenTools() throws {
    var s = try started()
    let r = try #require(try call(&s, #"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#))
    let names = (r["result"]?["tools"]?.arrayValue ?? []).compactMap { $0["name"]?.stringValue }
    #expect(
      names == [
        "list_displays", "get_profile", "get_coverage", "export_path", "transform", "validate_shape",
        "get_reported_geometry",
      ])
    #expect(r["id"]?.stringValue == "a")
    for t in r["result"]?["tools"]?.arrayValue ?? [] {
      #expect(t["inputSchema"]?["type"]?.stringValue == "object")
      let description = t["description"]?.stringValue ?? ""
      #expect(description.count > 20)
    }
  }

  @Test func protocolErrors() throws {
    var s = try started()
    #expect(try call(&s, "{nope")?["error"]?["code"]?.intValue == -32700)
    #expect(try call(&s, #"{"jsonrpc":"1.0","id":1,"method":"ping"}"#)?["error"]?["code"]?.intValue == -32600)
    #expect(try call(&s, #"{"jsonrpc":"2.0","id":1,"method":"resources/list"}"#)?["error"]?["code"]?.intValue == -32601)
    #expect(try tool(&s, "capture", "{}")["error"]?["code"]?.intValue == -32602)
    #expect(
      try call(&s, #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{}}"#)?["error"]?["code"]?.intValue
        == -32602)
    #expect(try call(&s, "[]")?["error"]?["code"]?.intValue == -32600)
    // notifications and client responses are owed nothing
    #expect(try call(&s, #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
    #expect(try call(&s, #"{"jsonrpc":"2.0","id":3,"result":{}}"#) == nil)
    #expect(try call(&s, #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#)?["result"] == .object([:]))
  }

  @Test func batchesAnswerEachRequest() throws {
    var s = try started()
    let r = try #require(
      try call(
        &s,
        #"[{"jsonrpc":"2.0","id":1,"method":"ping"},{"jsonrpc":"2.0","method":"x"},{"jsonrpc":"2.0","id":2,"method":"ping"}]"#
      ))
    #expect(r.arrayValue?.compactMap { $0["id"]?.intValue } == [1, 2])
  }

  /// A tool's text and structured content are exactly the operation's JSON document.
  @Test func toolResultsAreTheOperationsDocuments() throws {
    var s = try started()
    let p = try Operations.loadProfile(seedVector)
    let r = try tool(&s, "get_profile", #"{"profile":"\#(seedVector)"}"#)["result"]
    let expected = try Operations.describe(p).canonicalCompact()
    #expect(r?["content"]?[0]?["text"]?.stringValue == String(decoding: expected, as: UTF8.self))
    #expect(try r?["structuredContent"]?.canonicalCompact() == expected)
    #expect(r?["isError"] == .bool(false))
    // by id, from the profile directories
    let byID = try tool(&s, "get_profile", #"{"profile":"synthetic-seed"}"#)["result"]
    #expect(try byID?["structuredContent"]?.canonicalCompact() == expected)
  }

  @Test func structuredContentFollowsTheVersion() throws {
    var old = try started("2025-03-26")
    let r = try tool(&old, "get_profile", #"{"profile":"\#(seedVector)"}"#)["result"]
    #expect(r?["structuredContent"] == nil && r?["content"] != nil)
  }

  @Test func failuresAreToolErrorsWithTheCommandLinesJSON() throws {
    var s = try started()
    let r = try tool(&s, "get_profile", #"{"profile":"no-such-profile"}"#)["result"]
    #expect(r?["isError"] == .bool(true))
    #expect(r?["structuredContent"]?["ok"] == .bool(false))
    #expect(r?["structuredContent"]?["error"]?.stringValue == "profile")
    let bad = try tool(&s, "export_path", #"{"profile":"\#(seedVector)","format":"png"}"#)["result"]
    #expect(bad?["structuredContent"]?["error"]?.stringValue == "usage")
  }

  /// A profile file whose contour reaches far beyond the panel is answered with a tool error, not a crash.
  @Test func anUnboundedContourIsAToolError() throws {
    let text = try String(contentsOfFile: seedVector, encoding: .utf8)
    let vertex = #"{"sigma": 0.250, "x": 1329.750, "y": 0.000}"#
    #expect(text.contains(vertex))
    let unbounded = text.replacingOccurrences(of: vertex, with: #"{"sigma": 0.250, "x": 1e300, "y": 0.000}"#)
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("unbounded-\(UUID().uuidString).json")
    try unbounded.write(to: path, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: path) }
    var s = try started()
    let r = try tool(&s, "get_profile", #"{"profile":"\#(path.path)"}"#)["result"]
    #expect(r?["isError"] == .bool(true))
    #expect(r?["structuredContent"]?["error"]?.stringValue == "profile")
  }

  @Test func exportPathCarriesTheDerivationAndOffset() throws {
    var s = try started()
    let p = try Operations.loadProfile(seedVector)
    let r = try tool(&s, "export_path", #"{"profile":"\#(seedVector)","format":"points","offset":4}"#)["result"]
    let doc = try #require(r?["structuredContent"])
    #expect(doc["derivation"]?["profileDigest"]?.stringValue == p.digest)
    #expect(doc["derivation"]?["operation"]?.stringValue == "offset-polygon/1")
    #expect(doc["status"]?.stringValue == "seed" && doc["authoritative"] == .bool(false))
    let loops: [Loop<PanelPixels>] = (doc["data"]?.arrayValue ?? []).map { l in
      (l.arrayValue ?? []).map { Point(x: $0[0]!.doubleValue!, y: $0[1]!.doubleValue!) }
    }
    let direct = try NotchContour(profile: p).offset(4)
    // the document holds coordinates at 0.001 px
    #expect(abs(area(loops) - area(direct.loops)) < 1)
    let svg = try tool(&s, "export_path", #"{"profile":"\#(seedVector)","format":"svg-path","offset":4}"#)["result"]
    let parsed: [Loop<PanelPixels>] = try parseSVGPath(try #require(svg?["structuredContent"]?["data"]?.stringValue))
    #expect(hausdorff(parsed, direct.loops) < 0.001)
  }

  @Test func transformRefusesAPointWithANonNumber() throws {
    var s = try started()
    let geometry =
      #"{"panelWidth":3024,"panelHeight":1964,"framebufferWidth":3024,"framebufferHeight":1964,"pointWidth":1512,"pointHeight":982}"#
    let r = try tool(
      &s, "transform", #"{"points":[[1,"x",2]],"from":"panel-px","to":"display-pt","geometry":\#(geometry)}"#)["result"]
    #expect(r?["isError"] == .bool(true))
    #expect(r?["structuredContent"]?["error"]?.stringValue == "usage")
  }

  @Test func validateShapeTakesAPictureOrPathDataNotBothNorNeither() throws {
    var s = try started()
    let list = try #require(try call(&s, #"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#))
    let validate = try #require(
      (list["result"]?["tools"]?.arrayValue ?? []).first { $0["name"]?.stringValue == "validate_shape" })
    let properties = try #require(validate["inputSchema"]?["properties"]?.objectValue)
    for name in ["image", "ink", "ink_tolerance", "region", "svg_or_path", "space", "geometry"] {
      #expect(properties[name] != nil, "\(name)")
    }
    for arguments in [
      #"{"profile":"\#(seedVector)"}"#,
      #"{"profile":"\#(seedVector)","svg_or_path":"M0 0 H1 V1 Z","image":"x.png","ink":"000000"}"#,
      #"{"profile":"\#(seedVector)","image":"x.png"}"#,
      #"{"profile":"\#(seedVector)","image":"x.png","ink":"000000","region":[1,2,3]}"#,
      // image-only arguments with path data are refused, not ignored
      #"{"profile":"\#(seedVector)","svg_or_path":"M0 0 H1 V1 Z","ink":"000000"}"#,
      #"{"profile":"\#(seedVector)","svg_or_path":"M0 0 H1 V1 Z","ink_tolerance":8}"#,
      #"{"profile":"\#(seedVector)","svg_or_path":"M0 0 H1 V1 Z","region":[0,0,1,1]}"#,
    ] {
      let r = try tool(&s, "validate_shape", arguments)["result"]
      #expect(r?["isError"] == .bool(true), "\(arguments)")
      #expect(r?["structuredContent"]?["error"]?.stringValue == "usage", "\(arguments)")
    }
  }

  /// A region of huge values ends the call with an error, not the server.
  @Test(.enabled(if: Operations.canReadImages, "the region is read after the macOS check"))
  func aRegionOfHugeValuesIsAUsageErrorAndTheServerLives() throws {
    var s = try started()
    for region in ["[9223372036854775807,0,1,1]", "[0,0,1,9223372036854775807]", "[1,1,9223372036854775807,1]"] {
      let r = try tool(
        &s, "validate_shape", #"{"profile":"\#(seedVector)","image":"x.png","ink":"000000","region":\#(region)}"#)[
          "result"]
      #expect(r?["isError"] == .bool(true), "\(region)")
      #expect(r?["structuredContent"]?["error"]?.stringValue == "usage", "\(region)")
      #expect(r?["structuredContent"]?["message"]?.stringValue?.contains("no value above") == true, "\(region)")
    }
    #expect(try call(&s, #"{"jsonrpc":"2.0","id":5,"method":"ping"}"#) != nil)
  }

  @Test(.enabled(if: Operations.canReadImages, "reading a picture file needs macOS (ImageIO)"))
  func inkOnATransparentBackgroundIsAUsageErrorAskingForASolidOne() throws {
    #if canImport(ImageIO)
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-mcp-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: dir) }
      let profile = try Operations.loadProfile(seedVector)
      let file = dir.appendingPathComponent("shape.png")
      try pngData(transparent(picture(of: [profile.polygon], width: 1800, height: 80))).write(to: file)
      var s = try started()
      let r = try tool(&s, "validate_shape", #"{"profile":"\#(seedVector)","image":"\#(file.path)","ink":"000000"}"#)[
        "result"]
      #expect(r?["isError"] == .bool(true))
      #expect(r?["structuredContent"]?["error"]?.stringValue == "usage")
      #expect(
        r?["structuredContent"]?["message"]?.stringValue
          == "the background is transparent; flatten the picture onto a solid colour first")
    #endif
  }

  @Test func anInkToleranceThatIsNotANumberIsAUsageError() throws {
    var s = try started()
    for bad in [#""8""#, "true", "null", "[8]"] {
      let r = try tool(
        &s, "validate_shape",
        #"{"profile":"\#(seedVector)","image":"missing.png","ink":"000000","ink_tolerance":\#(bad)}"#)["result"]
      #expect(r?["isError"] == .bool(true), "\(bad)")
      #expect(r?["structuredContent"]?["error"]?.stringValue == "usage", "\(bad): \(String(describing: r))")
      #expect(r?["structuredContent"]?["message"]?.stringValue == "ink_tolerance must be a number", "\(bad)")
    }
  }

  @Test func aToleranceThatIsNotANumberIsAUsageErrorForPathData() throws {
    var s = try started()
    for bad in [#""x""#, "true", "null", "[1]"] {
      let r = try tool(
        &s, "validate_shape",
        #"{"profile":"\#(seedVector)","svg_or_path":"M0 0 H1 V1 Z","tolerance":\#(bad)}"#)["result"]
      #expect(r?["isError"] == .bool(true), "\(bad)")
      #expect(r?["structuredContent"]?["error"]?.stringValue == "usage", "\(bad): \(String(describing: r))")
      #expect(r?["structuredContent"]?["message"]?.stringValue == "tolerance must be a number", "\(bad)")
    }
  }

  @Test func aToleranceThatIsNotANumberIsAUsageErrorForAPicture() throws {
    var s = try started()
    for bad in [#""x""#, "true", "null", "[1]"] {
      let r = try tool(
        &s, "validate_shape",
        #"{"profile":"\#(seedVector)","image":"missing.png","ink":"000000","tolerance":\#(bad)}"#)["result"]
      #expect(r?["isError"] == .bool(true), "\(bad)")
      #expect(r?["structuredContent"]?["error"]?.stringValue == "usage", "\(bad): \(String(describing: r))")
      #expect(r?["structuredContent"]?["message"]?.stringValue == "tolerance must be a number", "\(bad)")
    }
  }

  @Test func theValidateShapeDescriptionNamesThePictureUsageErrors() throws {
    var s = try started()
    let list = try #require(try call(&s, #"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#))
    let validate = try #require(
      (list["result"]?["tools"]?.arrayValue ?? []).first { $0["name"]?.stringValue == "validate_shape" })
    let text = try #require(validate["description"]?.stringValue)
    #expect(text.contains("no ink"))
    #expect(text.contains("transparent background"))
  }

  @Test(.enabled(if: !Operations.canReadImages, "the no-ImageIO message only appears off macOS"))
  func aPictureNeedsMacOSElsewhere() throws {
    var s = try started()
    let r = try tool(&s, "validate_shape", #"{"profile":"\#(seedVector)","image":"x.png","ink":"000000"}"#)["result"]
    #expect(r?["isError"] == .bool(true))
    #expect(r?["structuredContent"]?["error"]?.stringValue == "usage")
    #expect(r?["structuredContent"]?["message"]?.stringValue == "reading a picture needs macOS (ImageIO)")
  }

  @Test(.enabled(if: !Operations.canReadImages, "the no-ImageIO message only appears off macOS"))
  func theMacOSMessageComesBeforeAnythingElseIsChecked() throws {
    for arguments in [
      #"{"profile":"no-such-profile.json","image":"x.png"}"#,
      #"{"profile":"\#(seedVector)","image":"x.png","space":"nowhere"}"#,
      #"{"profile":"\#(seedVector)","image":"x.png","space":"framebuffer-px"}"#,
    ] {
      var s = try started()
      let r = try tool(&s, "validate_shape", arguments)["result"]
      #expect(
        r?["structuredContent"]?["message"]?.stringValue == "reading a picture needs macOS (ImageIO)", "\(arguments)")
    }
  }

  @Test func coverageForAMode() throws {
    var s = try started()
    let r = try tool(&s, "get_coverage", #"{"profile":"\#(seedVector)","display_mode":"1512x982"}"#)["result"]
    let p = try Operations.loadProfile(seedVector)
    #expect(
      try r?["structuredContent"]?.canonicalCompact()
        == Operations.coverage(p, mode: DisplayMode(width: 1512, height: 982)).canonicalCompact())
  }

  /// A mode over the raster limit is a usage error naming the limit, and the tool's schema states the limit.
  @Test func coverageOverTheRasterLimitIsRefused() throws {
    var s = try started()
    let side = Operations.maxRasterSide + 1
    let r = try tool(&s, "get_coverage", #"{"profile":"\#(seedVector)","display_mode":"\#(side)x10"}"#)["result"]
    #expect(r?["isError"] == .bool(true), "\(String(describing: r))")
    #expect(r?["structuredContent"]?["error"]?.stringValue == "usage")
    #expect(r?["structuredContent"]?["message"]?.stringValue?.contains("\(Operations.maxRasterSide)") == true)
    let response = try call(&s, #"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#)
    let listed = try #require(response)
    let tools = try #require(listed["result"]?["tools"]?.arrayValue)
    let coverage = try #require(tools.first { $0["name"]?.stringValue == "get_coverage" })
    let described = coverage["inputSchema"]?["properties"]?["display_mode"]?["description"]?.stringValue
    #expect(described?.contains("\(Operations.maxRasterSide)") == true, "\(String(describing: described))")
  }
}

@Suite struct OperationsTests {
  static let geometry = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
    pointHeight: 982, globalOrigin: Point(x: 0, y: 0))

  @Test func transformRoundTripsThroughEverySpace() throws {
    let pts: [[Double]] = [[1328, 0], [1512, 64], [0, 1964]]
    for from in Operations.Space.allCases {
      for to in Operations.Space.allCases {
        let there = try Operations.transform(pts, from: from, to: to, geometry: Self.geometry)
        let xy = (there["points"]?.arrayValue ?? []).map { $0.arrayValue!.map { $0.doubleValue! } }
        let back = try Operations.transform(xy, from: to, to: from, geometry: Self.geometry)
        let r = (back["points"]?.arrayValue ?? []).map { $0.arrayValue!.map { $0.doubleValue! } }
        for (a, b) in zip(pts, r) { #expect(abs(a[0] - b[0]) < 1e-9 && abs(a[1] - b[1]) < 1e-9, "\(from) \(to)") }
      }
    }
    // the notch's top-left in panel pixels is (664, 982) in AppKit's global points: y flips about the display's top
    let g = try Operations.transform([[1328, 0]], from: .panel, to: .global, geometry: Self.geometry)
    #expect(g["points"]?[0] == .array([.number(664), .number(982)]))
  }

  @Test func geometryFromJSON() throws {
    let v = Operations.geometryJSON(Self.geometry)
    #expect(try Operations.geometry(from: v) == Self.geometry)
    #expect(throws: NotchedError.self) { try Operations.geometry(from: .object(["panelWidth": .integer(1)])) }
  }

  @Test func theContourItselfIsWithinAndAShiftIsMeasured() throws {
    let p = try Operations.loadProfile(seedVector)
    let d = try svgPath(p).pathData
    let same = try Operations.validateShape(p, shape: d, tolerance: 0.01)
    #expect(same["within"] == .bool(true))
    #expect((same["maxDeviation"]?.doubleValue ?? 1) < 0.002)
    #expect(same["note"] != nil, "a seed is not authoritative")
    // the same outline 0.75 px lower
    let moved = p.polygon.map { Point<PanelPixels>(x: $0.x, y: $0.y + 0.75) }
    var path = "M \(moved[0].x) \(moved[0].y)"
    for q in moved.dropFirst() { path += " L \(q.x) \(q.y)" }
    let shifted = try Operations.validateShape(p, shape: path + " Z", tolerance: 0.5)
    #expect(shifted["within"] == .bool(false))
    #expect(abs((shifted["maxDeviation"]?.doubleValue ?? 0) - 0.75) < 0.01)
    #expect((shifted["segments"]?["bottom"]?.doubleValue ?? 0) > 0.7)
  }

  @Test func aShapeInPointsIsMovedToPanelPixels() throws {
    let p = try Operations.loadProfile(seedVector)
    // the panel-pixel contour, halved into points
    var path = ""
    for (i, q) in p.polygon.enumerated() { path += (i == 0 ? "M " : " L ") + "\(q.x / 2) \(q.y / 2)" }
    let r = try Operations.validateShape(
      p, shape: path + " Z", tolerance: 0.01, space: .points, geometry: Self.geometry)
    #expect(r["within"] == .bool(true), "\(r)")
  }
}
