// The operations behind the command line's JSON output and the MCP server's tools. Each returns the same JSON
// document to both, so `notched … --json` and the matching MCP tool give byte-identical results. None reads the
// screen: displays are identified from their properties, and no operation needs Screen Recording permission.
import Foundation
import NotchedCore
import NotchedDesign

#if canImport(NotchedMac)
  import NotchedMac
#endif

public enum Operations {
  // MARK: profiles

  /// A profile file, validated; a profile error lists its problems when it is not valid.
  public static func loadProfile(_ path: String) throws -> Profile {
    guard let data = FileManager.default.contents(atPath: path) else {
      throw NotchedError(.file, "cannot read \(path)")
    }
    let report = try validateProfile(bytes: [UInt8](data))
    guard report.ok, let p = report.profile else {
      throw NotchedError(
        .profile, "\(path) is not a valid profile: " + report.problems.prefix(5).joined(separator: "; "))
    }
    return p
  }

  /// Every valid profile in `directories`, by file name order; invalid files are skipped.
  public static func profiles(in directories: [String]) -> [Profile] {
    var out: [Profile] = []
    for dir in directories {
      let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
      for name in names.sorted() where name.hasSuffix(".json") {
        if let p = try? loadProfile((dir as NSString).appendingPathComponent(name)) { out.append(p) }
      }
    }
    return out
  }

  /// A profile by file path, or by id among the profiles in `directories`.
  public static func resolveProfile(_ reference: String, directories: [String]) throws -> Profile {
    if FileManager.default.fileExists(atPath: reference) { return try loadProfile(reference) }
    let matches = profiles(in: directories).filter { $0.id == reference }
    guard let p = matches.first else {
      throw NotchedError(
        .profile,
        "no profile file or id \(reference) in \(directories.isEmpty ? "no directories" : directories.joined(separator: ", "))"
      )
    }
    return p
  }

  /// The profile for the built-in display among `directories`: the most trusted, then the newest.
  public static func builtInProfile(directories: [String]) throws -> Profile {
    #if canImport(NotchedMac)
      let facts = MainActor.assumeIsolated { activeDisplayFacts() }
      guard let builtIn = facts.first(where: \.isBuiltIn) else {
        throw NotchedError(.display, "no built-in display is active")
      }
      let matches = profiles(in: directories).filter { $0.key == builtIn.key }
      guard
        let best = matches.max(by: {
          ($0.status, $0.measurements.map(\.date).max() ?? "") < ($1.status, $1.measurements.map(\.date).max() ?? "")
        })
      else {
        throw NotchedError(
          .profile, "no profile for the built-in display (\(builtIn.key.modelIdentifier)) in the profile directories")
      }
      return best
    #else
      throw NotchedError(.display, "displays are read through macOS; give a profile on this platform")
    #endif
  }

  /// A profile's status, and whether it may be presented as the real outline.
  public static func status(_ p: Profile) -> [String: JSONValue] {
    ["status": .string(p.status.rawValue), "authoritative": .bool(p.status.isAuthoritative)]
  }

  static func profileRef(_ p: Profile) -> [String: JSONValue] {
    ["profile": .string(p.id), "digest": .string(p.digest)].merging(status(p)) { a, _ in a }
  }

  // MARK: identify

  /// The active displays: model, panel, vendor, product, mode, the notch macOS reports, and the matching profiles.
  public static func displays(profileDirectories: [String]) throws -> JSONValue {
    #if canImport(NotchedMac)
      let facts = MainActor.assumeIsolated { activeDisplayFacts() }
      guard !facts.isEmpty else { throw NotchedError(.display, "no active displays") }
      let known = profiles(in: profileDirectories)
      let items: [JSONValue] = facts.map { d in
        var o = d.json.objectValue!
        o["profiles"] = .array(
          known.filter { $0.key == d.key }.map {
            .object(["id": .string($0.id), "digest": .string($0.digest)].merging(status($0)) { a, _ in a })
          })
        return .object(o)
      }
      return .object(["ok": .bool(true), "displays": .array(items)])
    #else
      throw NotchedError(.display, "displays are read through macOS; they are not available on this platform")
    #endif
  }

  /// The geometry of the active display `id`.
  public static func displayGeometry(_ id: UInt32) throws -> DisplayGeometry {
    #if canImport(NotchedMac)
      let facts = MainActor.assumeIsolated { activeDisplayFacts() }
      guard let d = facts.first(where: { $0.displayID == id }) else {
        throw NotchedError(.display, "no active display \(id)")
      }
      return d.geometry
    #else
      throw NotchedError(.display, "displays are read through macOS; give the geometry on this platform")
    #endif
  }

  // MARK: show

  /// A profile's summary: key, status, error figures, shape, and how it was measured.
  public static func describe(_ p: Profile) -> JSONValue {
    let xs = p.contour.map(\.x)
    let ys = p.contour.map(\.y)
    let bounds: JSONValue = .object([
      "x": .number(xs.min()!), "y": .number(ys.min()!), "width": .number(xs.max()! - xs.min()!),
      "height": .number(ys.max()! - ys.min()!),
    ])
    var o: [String: JSONValue] = [
      "ok": .bool(true), "id": .string(p.id), "digest": .string(p.digest), "scope": .string(p.scope.rawValue),
      "key": p.json["key"]!, "vertices": .integer(p.contour.count), "area": .number(signedArea(p.polygon)),
      "bounds": bounds, "coveragePixels": .integer(p.coverage?.count ?? 0),
      "error": p.json["error"]!, "parallax": p.json["parallax"]!, "observer": p.json["observer"]!,
      "alignment": .string(p.alignment.rawValue), "instrumentVerification": .string(p.instrumentVerification.rawValue),
      "methods": .array(p.measurements.map { .string($0.method.rawValue) }),
    ]
    o.merge(status(p)) { a, _ in a }
    return .object(o)
  }

  // MARK: export

  /// The coverage raster for a display mode (the panel's own size when nil).
  public static func coverage(_ p: Profile, mode: DisplayMode?) throws -> JSONValue {
    let m = mode ?? DisplayMode(width: p.key.panelWidth, height: p.key.panelHeight)
    let r = try coverageRaster(p, mode: m)
    var o: [String: JSONValue] = [
      "ok": .bool(true), "derivation": r.derivation.json, "native": .bool(r.native),
      "bounds": .object([
        "x": .integer(r.bounds.x), "y": .integer(r.bounds.y), "width": .integer(r.bounds.width),
        "height": .integer(r.bounds.height),
      ]),
      "values": .array(r.values.map(JSONValue.number)), "resolution": .number(0.001),
    ]
    o.merge(status(p)) { a, _ in a }
    return .object(o)
  }

  /// Row spans in panel pixels.
  public static func rows(_ p: Profile) throws -> JSONValue {
    let r = try rowSpans(p)
    var o: [String: JSONValue] = [
      "ok": .bool(true), "derivation": r.derivation.json,
      "rows": .array(
        r.rows.map {
          .object([
            "row": .integer($0.row), "left": .number($0.left), "right": .number($0.right),
            "rowCoverage": .number($0.rowCoverage),
          ])
        }),
    ]
    o.merge(status(p)) { a, _ in a }
    return .object(o)
  }

  public enum PathFormat: String, Sendable, CaseIterable {
    /// A complete SVG document, viewBox the panel.
    case svg
    /// SVG path data alone.
    case svgPath = "svg-path"
    /// The loops as arrays of [x, y] points.
    case points
  }

  /// The outline grown by `offset` px (the contour itself at 0), clipped to the panel, in panel pixels.
  public static func path(_ p: Profile, format: PathFormat, offset: Double) throws -> JSONValue {
    let shape = try NotchContour(profile: p).offset(offset)
    // the document holds coordinates at 0.001 px: points that round together are written once
    func key(_ q: Point<PanelPixels>) -> String {
      ((try? fixedDecimal(q.x)) ?? "") + " " + ((try? fixedDecimal(q.y)) ?? "")
    }
    let loops = shape.loops.map { l -> Loop<PanelPixels> in
      var out: Loop<PanelPixels> = []
      for q in l where out.last.map({ key($0) != key(q) }) ?? true { out.append(q) }
      while out.count > 1, key(out[0]) == key(out[out.count - 1]) { out.removeLast() }
      return out
    }.filter { $0.count >= 3 }
    let drawn = DesignPath(loops: loops)
    var o: [String: JSONValue] = [
      "ok": .bool(true), "format": .string(format.rawValue), "offset": .number(offset),
      "maxDeviation": .number(shape.maxDeviation), "derivation": shape.derivation.json,
    ]
    switch format {
    case .svg:
      let w = Double(p.key.panelWidth)
      let h = Double(p.key.panelHeight)
      o["data"] = .string(
        try svgDocument(
          layers: [SVGLayer(drawn, fill: "black")], viewBox: Rect(x: 0, y: 0, width: w, height: h)))
    case .svgPath:
      o["data"] = .string(try drawn.svgData())
    case .points:
      o["data"] = .array(loops.map { .array($0.map { .array([.number($0.x), .number($0.y)]) }) })
    }
    o.merge(status(p)) { a, _ in a }
    return .object(o)
  }

  // MARK: transform

  /// The spaces points can be moved between.
  public enum Space: String, Sendable, CaseIterable {
    case panel = "panel-px"
    case framebuffer = "framebuffer-px"
    case points = "display-pt"
    case global = "global-pt"
  }

  /// Points moved from one space to another by a display's geometry, through panel pixels.
  public static func transform(_ points: [[Double]], from: Space, to: Space, geometry g: DisplayGeometry) throws
    -> JSONValue
  {
    guard points.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isFinite) }) else {
      throw NotchedError(.usage, "points must be [x, y] pairs of finite numbers")
    }
    func toPanel(_ x: Double, _ y: Double) throws -> Point<PanelPixels> {
      func back<S>(_ t: Transform<PanelPixels, S>, _ p: Point<S>) throws -> Point<PanelPixels> {
        guard let inv = t.inverse else { throw NotchedError(.display, "the display geometry is singular") }
        return inv.apply(p)
      }
      switch from {
      case .panel: return Point(x: x, y: y)
      case .framebuffer: return try back(g.panelToFramebuffer, Point<FramebufferPixels>(x: x, y: y))
      case .points: return try back(g.panelToPoints, Point<DisplayPoints>(x: x, y: y))
      case .global: return try back(g.panelToGlobal, Point<GlobalPoints>(x: x, y: y))
      }
    }
    func fromPanel(_ p: Point<PanelPixels>) -> [Double] {
      switch to {
      case .panel: return [p.x, p.y]
      case .framebuffer:
        let q = g.panelToFramebuffer.apply(p)
        return [q.x, q.y]
      case .points:
        let q = g.panelToPoints.apply(p)
        return [q.x, q.y]
      case .global:
        let q = g.panelToGlobal.apply(p)
        return [q.x, q.y]
      }
    }
    let moved = try points.map { fromPanel(try toPanel($0[0], $0[1])) }
    return .object([
      "ok": .bool(true), "from": .string(from.rawValue), "to": .string(to.rawValue), "geometry": geometryJSON(g),
      "points": .array(moved.map { .array($0.map(JSONValue.number)) }),
    ])
  }

  public static func geometryJSON(_ g: DisplayGeometry) -> JSONValue {
    .object([
      "panelWidth": .integer(g.panelWidth), "panelHeight": .integer(g.panelHeight),
      "framebufferWidth": .integer(g.framebufferWidth), "framebufferHeight": .integer(g.framebufferHeight),
      "pointWidth": .number(g.pointWidth), "pointHeight": .number(g.pointHeight),
      "originX": .number(g.globalOrigin.x), "originY": .number(g.globalOrigin.y),
    ])
  }

  /// Display geometry from its JSON form, as `geometryJSON` writes it; `originX` and `originY` default to 0.
  public static func geometry(from v: JSONValue) throws -> DisplayGeometry {
    func int(_ k: String) throws -> Int {
      guard let i = v[k]?.intValue, i > 0 else {
        throw NotchedError(.usage, "geometry.\(k) must be a positive integer")
      }
      return i
    }
    func num(_ k: String, _ d: Double? = nil) throws -> Double {
      if let x = v[k]?.doubleValue, x.isFinite { return x }
      if let d { return d }
      throw NotchedError(.usage, "geometry.\(k) must be a number")
    }
    let pw = try num("pointWidth")
    let ph = try num("pointHeight")
    guard pw > 0, ph > 0 else { throw NotchedError(.usage, "geometry point sizes must be positive") }
    return DisplayGeometry(
      panelWidth: try int("panelWidth"), panelHeight: try int("panelHeight"),
      framebufferWidth: try int("framebufferWidth"), framebufferHeight: try int("framebufferHeight"),
      pointWidth: pw, pointHeight: ph, globalOrigin: Point(x: try num("originX", 0), y: try num("originY", 0)))
  }

  // MARK: validate a shape

  /// How far a drawn shape (SVG path data or a document's first path, in `space`) departs from the profile's
  /// outline, both clipped to the panel: the symmetric Hausdorff distance, the largest gap per segment, and whether it
  /// is within `tolerance` px. Curves are flattened to 0.01 px.
  public static func validateShape(
    _ p: Profile, shape: String, tolerance: Double, space: Space = .panel, geometry g: DisplayGeometry? = nil
  ) throws -> JSONValue {
    guard tolerance >= 0, tolerance.isFinite else { throw NotchedError(.usage, "tolerance must be zero or more") }
    let flatten = 0.01
    var loops: [Loop<PanelPixels>] = try parseSVGPath(try svgPathData(in: shape), tolerance: flatten)
    if space != .panel {
      guard let g else { throw NotchedError(.usage, "a shape in \(space.rawValue) needs a display or geometry") }
      let moved = try transform(loops.flatMap { $0.map { [$0.x, $0.y] } }, from: space, to: .panel, geometry: g)
      var flat = (moved["points"]?.arrayValue ?? []).map { a in
        Point<PanelPixels>(x: a.arrayValue![0].doubleValue!, y: a.arrayValue![1].doubleValue!)
      }
      loops = loops.map { l in
        let head = Array(flat.prefix(l.count))
        flat.removeFirst(l.count)
        return head
      }
    }
    let panel = Rect<PanelPixels>(x: 0, y: 0, width: Double(p.key.panelWidth), height: Double(p.key.panelHeight))
    // the drawn shape as a region, oriented like profiles, cut to the panel
    let clipped = loops.filter { $0.count >= 3 }.map { l -> Loop<PanelPixels> in
      let oriented = signedArea(l) < 0 ? Array(l.reversed()) : l
      return clipPolygon(oriented, to: panel)
    }.filter { !$0.isEmpty }
    guard !clipped.isEmpty else { throw NotchedError(.usage, "the shape has no closed area on the panel") }
    let contour = p.polygon
    let gap = hausdorff(clipped, [contour])
    let field = PolygonShape(loops: clipped)
    // per segment: the largest distance from the profile's outline to the shape's
    let shape = try ContourCurvature(contour)
    var bySegment: [String: Double] = [:]
    for (i, v) in contour.enumerated() {
      guard let seg = shape.vertexSegments[i] else { continue }
      bySegment[seg.name] = max(bySegment[seg.name] ?? 0, abs(field.value(at: v)))
    }
    var o: [String: JSONValue] = [
      "ok": .bool(true), "within": .bool(gap <= tolerance), "tolerance": .number(tolerance),
      "maxDeviation": .number(gap), "flatteningTolerance": .number(flatten), "space": .string(space.rawValue),
      "segments": .object(bySegment.mapValues(JSONValue.number)), "shapeArea": .number(area(clipped)),
      "profileArea": .number(signedArea(contour)),
    ]
    o.merge(profileRef(p)) { a, _ in a }
    if !p.status.isAuthoritative {
      o["note"] = .string(
        "the profile's status is \(p.status.rawValue): this compares against an outline that is not authoritative")
    }
    return .object(o)
  }
}
