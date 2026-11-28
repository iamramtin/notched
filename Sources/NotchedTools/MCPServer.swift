// The geometry MCP server: an MCPSession and its tools. Each tool runs an Operations function, so its result is the
// JSON the command line prints with --json. Nothing here captures the screen.
import Foundation
import NotchedCore
import NotchedProfiles

public struct MCPServer: Sendable {
  /// Directories searched for profiles by id, and for the built-in display's profile.
  public var profileDirectories: [String]
  /// The published profiles, searched with the directories.
  public var publishedProfiles: [Profile]
  var session: MCPSession

  /// The protocol version agreed at initialize.
  public var protocolVersion: String? { session.protocolVersion }

  public init(profileDirectories: [String], publishedProfiles: [Profile] = BundledProfiles.all) {
    self.profileDirectories = profileDirectories
    self.publishedProfiles = publishedProfiles
    session = MCPSession(
      name: "notched-mcp", version: Notched.version,
      instructions:
        "Measured display cut-out geometry in panel pixels (origin top-left, y down). Results carry the profile's status; only measured or better may be presented as the real outline. No tool captures the screen.",
      tools: Self.tools.map(\.mcp))
  }

  /// The response to one line of input, as one line without its newline; nil when nothing is owed (a notification,
  /// or a batch of them).
  public mutating func handle(_ line: [UInt8]) -> [UInt8]? {
    let server = self
    return session.handle(line) { tool, arguments in
      guard let t = Self.tools.first(where: { $0.name == tool.name }) else {
        return (NotchedError(.usage, "no tool \(tool.name)").json, true)
      }
      do {
        return (try t.run(try ToolArguments(arguments, schema: t.input), server), false)
      } catch let e as NotchedError {
        return (e.json, true)
      } catch {
        return (NotchedError(.usage, "\(error)").json, true)
      }
    }
  }

  // MARK: tools

  struct Tool: Sendable {
    let name: String
    let summary: String
    let input: JSONValue
    let run: @Sendable (ToolArguments, MCPServer) throws -> JSONValue

    var mcp: MCPTool { MCPTool(name: name, summary: summary, input: input) }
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
    "A profile file path, or a profile id among the published profiles and the server's profile directories. Omitted: the built-in display's most trusted profile there."
  )

  static let spaces = JSONValue.array(Operations.Space.allCases.map { .string($0.rawValue) })

  func profile(_ args: ToolArguments) throws -> Profile {
    if let ref = try args.string("profile") {
      return try Operations.resolveProfile(ref, directories: profileDirectories, published: publishedProfiles)
    }
    return try Operations.builtInProfile(directories: profileDirectories, published: publishedProfiles)
  }

  func geometry(_ args: ToolArguments) throws -> DisplayGeometry {
    if let g = try args.object("geometry") { return try Operations.geometry(from: g) }
    if let id = try args.integer("display") {
      guard id >= 0, id <= Int(UInt32.max) else { throw NotchedError(.usage, "display must be a display id") }
      return try Operations.displayGeometry(UInt32(id))
    }
    throw NotchedError(.usage, "give a display id or a geometry")
  }

  static func space(_ args: ToolArguments, _ name: String, default d: Operations.Space? = nil) throws
    -> Operations.Space
  {
    guard let s = try args.string(name) else {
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
      input: schema([:]),
      run: { _, s in
        try Operations.displays(profileDirectories: s.profileDirectories, published: s.publishedProfiles)
      }),
    Tool(
      name: "get_profile",
      summary: "A profile's summary: key, status, whether it is authoritative, error figures, shape, and methods.",
      input: schema(["profile": profileProperty]), run: { a, s in Operations.describe(try s.profile(a)) }),
    Tool(
      name: "get_coverage",
      summary:
        "The fraction of each framebuffer pixel the cut-out covers, by exact area, or the profile's measured coverage where it lists some, for a display mode, with the derivation record and status.",
      input: schema([
        "profile": profileProperty,
        "display_mode": prop(
          "string",
          "The framebuffer size, such as 3024x1964, at most \(Operations.maxRasterSide) px a side; the panel's own size when omitted."
        ),
      ]),
      run: { a, s in
        var mode: DisplayMode?
        if let m = try a.string("display_mode") {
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
        guard let f = try a.string("format").flatMap(Operations.PathFormat.init(rawValue:)) else {
          throw NotchedError(.usage, "format must be svg, svg-path, or points")
        }
        return try Operations.path(try s.profile(a), format: f, offset: try a.number("offset") ?? 0)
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
        let points = try (try a.array("points") ?? []).map { p -> [Double] in
          guard let xy = p.arrayValue?.map(\.doubleValue), xy.count == 2, let x = xy[0], let y = xy[1] else {
            throw NotchedError(.usage, "points must be [x, y] pairs")
          }
          return [x, y]
        }
        return try Operations.transform(
          points, from: try space(a, "from"), to: try space(a, "to"), geometry: try s.geometry(a))
      }),
    Tool(
      name: "validate_shape",
      summary:
        "How far a drawn shape departs from the profile's outline, both clipped to the panel: the largest distance between the two outlines, the largest per segment, and whether it is within tolerance. Give exactly one of svg_or_path (SVG path data or an SVG document's first path) or image (a picture of the shape, macOS only: the outline of the largest area of the ink colour is traced; the picture is converted to sRGB, an untagged one is read as sRGB, colours outside sRGB are clipped, and the result's traced says so). A picture with no ink in it, or on a transparent background, is a usage error.",
      input: schema(
        [
          "profile": profileProperty,
          "svg_or_path": prop("string", "SVG path data, or an SVG document whose first <path> is the shape."),
          "image": prop("string", "Path of a picture of the shape; needs ink. macOS only."),
          "ink": prop("string", "For image: the ink's colour in sRGB, RRGGBB."),
          "ink_tolerance": prop(
            "number", "For image: how far from the ink a pixel counts as ink, in 8-bit RGB units; 16 when omitted."),
          "region": prop(
            "array",
            "For image: trace only inside [x, y, width, height], picture pixels; the whole picture when omitted.",
            ["items": .object(["type": .string("integer")])]),
          "tolerance": prop("number", "The largest acceptable distance, panel pixels; 0.5 when omitted."),
          "space": prop(
            "string", "The shape's coordinate space; panel-px when omitted. A picture: panel-px or framebuffer-px.",
            ["enum": spaces]),
          "display": prop("integer", "An active display's id; only with a space other than panel-px."),
          "geometry": geometryProperty,
        ], required: []),
      run: { a, s in
        // first after the type check, so that image gives the same answer on Linux whatever else is wrong
        if a.has("image"), !Operations.canReadImages { throw NotchedError(.usage, Operations.imageNeedsMacOS) }
        let sp = try space(a, "space", default: .panel)
        let tolerance = try a.number("tolerance") ?? 0.5
        let profile = try s.profile(a)
        // none given is left to the operation, whose message is the same one the command line gives
        let given = a.has("geometry") || a.has("display")
        if sp == .panel, given { throw NotchedError(.usage, Operations.geometryNotForPanel) }
        let geometry = sp != .panel && given ? try s.geometry(a) : nil
        if let image = try a.string("image") {
          guard !a.has("svg_or_path") else { throw NotchedError(.usage, "give one of svg_or_path and image") }
          guard let ink = try a.string("ink") else { throw NotchedError(.usage, "image needs ink, RRGGBB") }
          let inkTolerance = try a.number("ink_tolerance") ?? Operations.defaultInkTolerance
          return try Operations.validateShape(
            profile, imageFile: image, ink: ink,
            inkTolerance: inkTolerance,
            region: try a.array("region").map {
              try Operations.pixelRegion($0.map(\.intValue), named: "region")
            },
            tolerance: tolerance, space: sp, geometry: geometry)
        }
        guard !a.has("image"), let shape = try a.string("svg_or_path") else {
          throw NotchedError(.usage, "give svg_or_path or image")
        }
        guard !a.has("ink"), !a.has("ink_tolerance"), !a.has("region") else {
          throw NotchedError(.usage, "ink, ink_tolerance, and region go with image")
        }
        return try Operations.validateShape(profile, shape: shape, tolerance: tolerance, space: sp, geometry: geometry)
      }),
    Tool(
      name: "get_reported_geometry",
      summary:
        "What macOS reports about the built-in display in its current mode: its OS build, mode, frame, safe-area insets, the notch areas, and the cut-out rectangle they imply in panel pixels, as a sealed record. Reported geometry, never the real outline: it carries no profile status and never raises one. macOS only; changes no display mode and needs no permission.",
      input: schema([:]),
      run: { _, _ in try MainActor.assumeIsolated { try Operations.reportedGeometry() } }),
  ]
}
