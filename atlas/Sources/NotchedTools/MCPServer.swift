// The geometry MCP server's protocol: JSON-RPC 2.0, one message per line on standard input and output (the MCP
// stdio transport). It answers initialize (negotiating the protocol version), ping, tools/list, and tools/call, and
// ignores notifications. Each tool runs an Operations function, so its result is the JSON the command line prints
// with --json. Nothing here captures the screen.
import Foundation
import NotchedCore

public struct MCPServer: Sendable {
  /// Protocol versions this server speaks, newest first.
  public static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

  /// Directories searched for profiles by id, and for the built-in display's profile.
  public var profileDirectories: [String]
  /// The protocol version agreed at initialize.
  public private(set) var protocolVersion: String?

  public init(profileDirectories: [String]) {
    self.profileDirectories = profileDirectories
  }

  /// The response to one line of input, as one line without its newline; nil when nothing is owed (a notification,
  /// or a batch of them).
  public mutating func handle(_ line: [UInt8]) -> [UInt8]? {
    let message: JSONValue
    do {
      message = try JSONValue.parse(line)
    } catch {
      return encode(failure(.null, -32700, "Parse error"))
    }
    if let batch = message.arrayValue {
      guard !batch.isEmpty else { return encode(failure(.null, -32600, "Invalid Request: empty batch")) }
      let replies = batch.compactMap { respond($0) }
      return replies.isEmpty ? nil : encode(.array(replies))
    }
    return respond(message).map(encode)
  }

  func encode(_ v: JSONValue) -> [UInt8] {
    (try? v.canonicalCompact())
      ?? Array(#"{"error":{"code":-32603,"message":"Internal error"},"id":null,"jsonrpc":"2.0"}"#.utf8)
  }

  func failure(_ id: JSONValue, _ code: Int, _ message: String) -> JSONValue {
    .object([
      "jsonrpc": .string("2.0"), "id": id, "error": .object(["code": .integer(code), "message": .string(message)]),
    ])
  }

  func success(_ id: JSONValue, _ result: JSONValue) -> JSONValue {
    .object(["jsonrpc": .string("2.0"), "id": id, "result": result])
  }

  mutating func respond(_ message: JSONValue) -> JSONValue? {
    guard message.objectValue != nil, message["jsonrpc"]?.stringValue == "2.0",
      let method = message["method"]?.stringValue
    else {
      // a response from the client, or something that is not a request
      if message["result"] != nil || message["error"] != nil { return nil }
      return failure(message["id"] ?? .null, -32600, "Invalid Request")
    }
    guard let id = message["id"] else { return nil }  // a notification: nothing is owed
    let params = message["params"] ?? .object([:])
    switch method {
    case "initialize":
      let asked = params["protocolVersion"]?.stringValue ?? ""
      let version = Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions[0]
      protocolVersion = version
      return success(
        id,
        .object([
          "protocolVersion": .string(version),
          "capabilities": .object(["tools": .object(["listChanged": .bool(false)])]),
          "serverInfo": .object(["name": .string("notched-mcp"), "version": .string(Notched.version)]),
          "instructions": .string(
            "Measured display cut-out geometry in panel pixels (origin top-left, y down). Results carry the profile's status; only measured or better may be presented as the real outline. No tool captures the screen."
          ),
        ]))
    case "ping":
      return success(id, .object([:]))
    case "tools/list":
      return success(id, .object(["tools": .array(Self.tools.map(\.description))]))
    case "tools/call":
      guard let name = params["name"]?.stringValue else { return failure(id, -32602, "Invalid params: no tool name") }
      guard let tool = Self.tools.first(where: { $0.name == name }) else {
        return failure(id, -32602, "Unknown tool: \(name)")
      }
      let arguments = params["arguments"] ?? .object([:])
      guard arguments.objectValue != nil else {
        return failure(id, -32602, "Invalid params: arguments must be an object")
      }
      let output: JSONValue
      var isError = false
      do {
        output = try tool.run(arguments, self)
      } catch let e as NotchedError {
        output = e.json
        isError = true
      } catch {
        output = NotchedError(.usage, "\(error)").json
        isError = true
      }
      var result: [String: JSONValue] = [
        "content": .array([
          .object(["type": .string("text"), "text": .string(String(decoding: encode(output), as: UTF8.self))])
        ]),
        "isError": .bool(isError),
      ]
      // structured content arrived with 2025-06-18
      if (protocolVersion ?? Self.protocolVersions[0]) >= "2025-06-18" { result["structuredContent"] = output }
      return success(id, .object(result))
    default:
      return failure(id, -32601, "Method not found: \(method)")
    }
  }

  // MARK: tools

  struct Tool: Sendable {
    let name: String
    let summary: String
    let input: JSONValue
    let run: @Sendable (JSONValue, MCPServer) throws -> JSONValue

    var description: JSONValue {
      .object(["name": .string(name), "description": .string(summary), "inputSchema": input])
    }
  }

  static func schema(_ properties: [String: JSONValue], required: [String] = []) -> JSONValue {
    .object([
      "type": .string("object"), "properties": .object(properties), "required": .array(required.map(JSONValue.string)),
      "additionalProperties": .bool(false),
    ])
  }

  static func prop(_ type: String, _ description: String, _ extra: [String: JSONValue] = [:]) -> JSONValue {
    .object(["type": .string(type), "description": .string(description)].merging(extra) { a, _ in a })
  }

  static let profileProperty = prop(
    "string",
    "A profile file path, or a profile id in the server's profile directories. Omitted: the built-in display's profile there."
  )

  static let spaces = JSONValue.array(Operations.Space.allCases.map { .string($0.rawValue) })

  func profile(_ args: JSONValue) throws -> Profile {
    if let ref = args["profile"]?.stringValue {
      return try Operations.resolveProfile(ref, directories: profileDirectories)
    }
    return try Operations.builtInProfile(directories: profileDirectories)
  }

  func geometry(_ args: JSONValue) throws -> DisplayGeometry {
    if let g = args["geometry"], g != .null { return try Operations.geometry(from: g) }
    if let id = args["display"]?.intValue {
      guard id >= 0, id <= Int(UInt32.max) else { throw NotchedError(.usage, "display must be a display id") }
      return try Operations.displayGeometry(UInt32(id))
    }
    throw NotchedError(.usage, "give a display id or a geometry")
  }

  static func space(_ v: JSONValue?, _ name: String, default d: Operations.Space? = nil) throws -> Operations.Space {
    guard let s = v?.stringValue else {
      if let d { return d }
      throw NotchedError(
        .usage, "\(name) must be one of \(Operations.Space.allCases.map(\.rawValue).joined(separator: ", "))")
    }
    guard let space = Operations.Space(rawValue: s) else {
      throw NotchedError(
        .usage, "\(name) \(s): use \(Operations.Space.allCases.map(\.rawValue).joined(separator: ", "))")
    }
    return space
  }

  static let geometryProperty = prop(
    "object",
    "A display's geometry: panelWidth, panelHeight, framebufferWidth, framebufferHeight (pixels), pointWidth, pointHeight (points), and optionally originX, originY (the display's bottom-left in AppKit global points). Instead of display."
  )

  static let tools: [Tool] = [
    Tool(
      name: "list_displays",
      summary:
        "The active displays: model, native panel size, vendor, product, current mode, the notch macOS reports, and the matching profiles with their status. macOS only; needs no Screen Recording permission.",
      input: schema([:]), run: { _, s in try Operations.displays(profileDirectories: s.profileDirectories) }),
    Tool(
      name: "get_profile",
      summary: "A profile's summary: key, status, whether it is authoritative, error figures, shape, and methods.",
      input: schema(["profile": profileProperty]), run: { a, s in Operations.describe(try s.profile(a)) }),
    Tool(
      name: "get_coverage",
      summary:
        "The fraction of each framebuffer pixel the cut-out covers, by exact area, for a display mode, with the derivation record and status.",
      input: schema([
        "profile": profileProperty,
        "display_mode": prop("string", "The framebuffer size, such as 3024x1964; the panel's own size when omitted."),
      ]),
      run: { a, s in
        var mode: DisplayMode?
        if let m = a["display_mode"]?.stringValue {
          guard let parsed = DisplayMode(m) else { throw NotchedError(.usage, "display_mode \(m): use WIDTHxHEIGHT") }
          mode = parsed
        }
        return try Operations.coverage(try s.profile(a), mode: mode)
      }),
    Tool(
      name: "export_path",
      summary:
        "The outline in panel pixels, grown by offset px (shrunk when negative; 0 is the contour itself), clipped to the panel: an SVG document, SVG path data, or point loops, with the derivation record, its largest deviation, and status.",
      input: schema(
        [
          "profile": profileProperty,
          "format": prop(
            "string", "svg, svg-path, or points.",
            ["enum": .array(Operations.PathFormat.allCases.map { .string($0.rawValue) })]),
          "offset": prop("number", "Offset in panel pixels; 0 when omitted."),
        ], required: ["format"]),
      run: { a, s in
        guard let f = a["format"]?.stringValue.flatMap(Operations.PathFormat.init(rawValue:)) else {
          throw NotchedError(.usage, "format must be svg, svg-path, or points")
        }
        return try Operations.path(try s.profile(a), format: f, offset: a["offset"]?.doubleValue ?? 0)
      }),
    Tool(
      name: "transform",
      summary:
        "Points moved between panel pixels (panel-px), framebuffer pixels (framebuffer-px), display points from the top-left (display-pt), and AppKit global points (global-pt), by an active display's geometry or a given one.",
      input: schema(
        [
          "points": prop(
            "array", "Points as [x, y] pairs.",
            ["items": .object(["type": .string("array"), "items": .object(["type": .string("number")])])]),
          "from": prop("string", "The points' space.", ["enum": spaces]),
          "to": prop("string", "The space to move them to.", ["enum": spaces]),
          "display": prop("integer", "An active display's id, from list_displays."),
          "geometry": geometryProperty,
        ], required: ["points", "from", "to"]),
      run: { a, s in
        let points = try (a["points"]?.arrayValue ?? []).map { p -> [Double] in
          guard let xy = p.arrayValue?.map(\.doubleValue), xy.count == 2, let x = xy[0], let y = xy[1] else {
            throw NotchedError(.usage, "points must be [x, y] pairs")
          }
          return [x, y]
        }
        return try Operations.transform(
          points, from: try space(a["from"], "from"), to: try space(a["to"], "to"), geometry: try s.geometry(a))
      }),
    Tool(
      name: "validate_shape",
      summary:
        "How far a drawn shape departs from the profile's outline, both clipped to the panel: the largest distance between the two outlines, the largest per segment, and whether it is within tolerance. Takes SVG path data or an SVG document's first path.",
      input: schema(
        [
          "profile": profileProperty,
          "svg_or_path": prop("string", "SVG path data, or an SVG document whose first <path> is the shape."),
          "tolerance": prop("number", "The largest acceptable distance, panel pixels; 0.5 when omitted."),
          "space": prop("string", "The shape's coordinate space; panel-px when omitted.", ["enum": spaces]),
          "display": prop("integer", "For a shape outside panel pixels: an active display's id."),
          "geometry": geometryProperty,
        ], required: ["svg_or_path"]),
      run: { a, s in
        guard let shape = a["svg_or_path"]?.stringValue else { throw NotchedError(.usage, "svg_or_path is required") }
        let sp = try space(a["space"], "space", default: .panel)
        return try Operations.validateShape(
          try s.profile(a), shape: shape, tolerance: a["tolerance"]?.doubleValue ?? 0.5, space: sp,
          geometry: sp == .panel ? nil : try s.geometry(a))
      }),
  ]
}
