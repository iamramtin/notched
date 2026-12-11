// The operations behind the command line's JSON output and the MCP server's tools. Each returns the same JSON
// document to both, so `notched … --json` and the matching MCP tool give byte-identical results. None reads the
// screen: displays are identified from their properties, and no operation needs Screen Recording permission.
import Foundation
import NotchedCore
import NotchedDesign
import NotchedProfiles

#if canImport(NotchedMac)
  import NotchedMac
#endif

public enum Operations {
  // MARK: profiles

  /// The folder of the profiles published with Notched; nil when the resource bundle is not found.
  public static var publishedProfilesFolder: String? { BundledProfiles.directory?.path }

  /// A profile file, validated; a profile error lists its problems when it is not valid.
  public static func loadProfile(_ path: String) throws -> Profile { try NotchedCore.loadProfile(atPath: path) }

  /// Every valid profile in `directories`, by file name order, then the `published` profiles not among them; invalid
  /// files are skipped.
  public static func profiles(in directories: [String], published: [Profile] = BundledProfiles.all) -> [Profile] {
    let found = directories.flatMap(validProfiles(in:))
    let digests = Set(found.map(\.digest))
    return found + published.filter { !digests.contains($0.digest) }
  }

  /// A profile by file path, or by id among the profiles in `directories` and the `published` ones.
  public static func resolveProfile(
    _ reference: String, directories: [String], published: [Profile] = BundledProfiles.all
  ) throws -> Profile {
    if FileManager.default.fileExists(atPath: reference) { return try loadProfile(reference) }
    let matches = profiles(in: directories, published: published).filter { $0.id == reference }
    guard let p = mostTrusted(matches) else {
      throw NotchedError(
        .profile,
        "no profile file or id \(reference) among the published profiles"
          + (directories.isEmpty ? "" : " or in \(directories.joined(separator: ", "))")
      )
    }
    return p
  }

  /// The profile for the built-in display among `directories` and the `published` profiles: the most trusted, then
  /// the newest.
  public static func builtInProfile(directories: [String], published: [Profile] = BundledProfiles.all) throws
    -> Profile
  {
    #if canImport(NotchedMac)
      let facts = MainActor.assumeIsolated { activeDisplayFacts() }
      return try builtInProfile(facts, profiles: profiles(in: directories, published: published))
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

  // MARK: reported geometry

  /// The built-in display's record of what macOS reports. macOS only: elsewhere a `display` error.
  @MainActor
  public static func reportedGeometryRecord() throws -> ReportedGeometry {
    #if canImport(NotchedMac)
      return try ReportedGeometry.builtIn()
    #else
      throw NotchedError(.display, "reported geometry is read through macOS; it is not available on this platform")
    #endif
  }

  /// `{"ok": true, "record": ...}`: the built-in display's record, as `notched report --json` and the
  /// `get_reported_geometry` tool give it.
  @MainActor
  public static func reportedGeometry() throws -> JSONValue { reportedGeometryJSON(try reportedGeometryRecord()) }

  public static func reportedGeometryJSON(_ record: ReportedGeometry) -> JSONValue {
    .object(["ok": .bool(true), "record": record.json])
  }

  /// A record file, validated; a `file` error lists its problems when it is not valid.
  public static func loadRecord(_ path: String) throws -> ReportedGeometry {
    try loadReportedGeometry(atPath: path)
  }

  /// Which catalogued models have profiles and records.
  /// - Parameters:
  ///   - catalogue: A catalogue file; the published one when nil.
  ///   - profileDirectories: Folders of profiles, besides `publishedProfiles`; a profile in one of them that is also
  ///     published counts once.
  ///   - recordDirectories: Folders of records; none are published.
  /// - Throws: `file` for an unreadable or invalid catalogue, record, or folder; `profile` for an invalid profile. Unlike
  ///   `profiles(in:)`, an invalid file in a folder is an error, so the table never silently drops one.
  public static func modelCoverage(
    catalogue path: String?, profileDirectories: [String], recordDirectories: [String],
    publishedProfiles: [Profile] = BundledProfiles.all
  ) throws -> ModelCoverage {
    let catalogue: ModelCatalogue
    if let path {
      catalogue = try loadModelCatalogue(atPath: path)
    } else {
      guard let bytes = BundledCatalogue.bytes else {
        throw NotchedError(.file, "the published model catalogue is not found; pass --catalogue FILE")
      }
      catalogue = try modelCatalogue(bytes: bytes, named: "the published model catalogue")
    }
    let found = try profileDirectories.flatMap(strictProfiles(in:))
    let digests = Set(found.map(\.digest))
    let records = try recordDirectories.flatMap(validRecords(strictlyIn:))
    return ModelCoverage(
      catalogue: catalogue, catalogueDigest: try catalogue.digest(),
      profiles: found + publishedProfiles.filter { !digests.contains($0.digest) }, records: records)
  }

  /// A record as text: `notched report`.
  public static func reportText(_ r: ReportedGeometry) -> String {
    func n(_ v: Double) -> String { reportedNumber(v) }
    func area<S>(_ name: String, _ x: Rect<S>?, _ unit: String) -> String {
      guard let x else { return "\(name): none reported" }
      return "\(name): \(n(x.width))×\(n(x.height)) \(unit) at (\(n(x.x)), \(n(x.y)))"
    }
    let k = r.key
    let m = r.mode
    let i = r.safeAreaInsets
    return [
      "\(r.id)  \(r.digest)",
      "key: \(k.modelIdentifier), panel \(k.panelWidth)×\(k.panelHeight), vendor \(k.displayVendor), product \(k.displayProduct)",
      "os \(r.os.version) (\(r.os.build))",
      "mode: \(m.framebufferWidth)×\(m.framebufferHeight) px, \(n(m.pointWidth))×\(n(m.pointHeight)) pt, backing scale \(n(m.backingScale)), \(m.native ? "native" : "not native"), \(m.refreshRate.map { "\(n($0)) Hz" } ?? "refresh rate not reported")",
      "frame: \(n(r.frame.width))×\(n(r.frame.height)) pt",
      area("visible frame", r.visibleFrame, "pt"),
      "safe area insets: top \(n(i.top)), left \(n(i.left)), bottom \(n(i.bottom)), right \(n(i.right)) pt",
      area("top left area", r.auxiliaryTopLeftArea, "pt"),
      area("top right area", r.auxiliaryTopRightArea, "pt"),
      r.cutoutRectangle == nil
        ? "reported rectangle: none reported" : area("reported rectangle", r.cutoutRectangle, "panel px"),
      "reported geometry: what macOS says, never the real outline",
    ].joined(separator: "\n")
  }

  /// `profile` against `record`: `notched compare --json`.
  public static func compare(_ profile: Profile, record: ReportedGeometry) throws -> JSONValue {
    try ReportedComparison(profile: profile, record: record).json
  }

  /// The comparison as text: `notched compare`.
  public static func compareText(_ c: ReportedComparison) -> String {
    func box(_ r: Rect<PanelPixels>) -> String {
      "\(reportedNumber(r.width))×\(reportedNumber(r.height)) px at (\(reportedNumber(r.x)), \(reportedNumber(r.y)))"
    }
    func d(_ v: Double) -> String { String(format: "%+.3f", JSONValue.fixed(v) + 0) }
    let p = c.profile
    return [
      "profile \(p.id) (\(p.status.rawValue)\(p.status.isAuthoritative ? "" : ", not authoritative")) against record \(c.record.id)",
      "profile bounds: \(box(c.profileBounds))",
      "reported rectangle: \(box(c.reportedRectangle))",
      "difference (profile minus record, panel px): left \(d(c.left)), top \(d(c.top)), right \(d(c.right)), bottom \(d(c.bottom)), width \(d(c.width)), height \(d(c.height))",
      ReportedComparison.note,
    ].joined(separator: "\n")
  }

  // MARK: identify

  /// The active displays: model, panel, vendor, product, mode, the notch macOS reports, and the matching profiles
  /// among `profileDirectories` and the `published` ones.
  public static func displays(profileDirectories: [String], published: [Profile] = BundledProfiles.all) throws
    -> JSONValue
  {
    #if canImport(NotchedMac)
      let facts = MainActor.assumeIsolated { activeDisplayFacts() }
      return try displays(facts, profiles: profiles(in: profileDirectories, published: published))
    #else
      throw NotchedError(.display, "displays are read through macOS; they are not available on this platform")
    #endif
  }

  #if canImport(NotchedMac)
    /// The most trusted of `profiles` for the built-in display among `facts`, then the newest.
    public static func builtInProfile(_ facts: [DisplayFacts], profiles: [Profile]) throws -> Profile {
      guard let builtIn = facts.first(where: \.isBuiltIn) else {
        throw NotchedError(.display, "no built-in display is active")
      }
      guard let best = mostTrusted(profiles, for: builtIn.key) else {
        throw NotchedError(
          .profile,
          "no profile for the built-in display (\(builtIn.key.modelIdentifier)) among the published profiles or in the profile directories"
        )
      }
      return best
    }

    /// Each display of `facts` with the `profiles` for it, most trusted first: `identify --json` and `list_displays`.
    public static func displays(
      _ facts: [DisplayFacts], profiles: [Profile], catalogue: ModelCatalogue? = BundledCatalogue.catalogue
    ) throws -> JSONValue {
      guard !facts.isEmpty else { throw NotchedError(.display, "no active displays") }
      let items: [JSONValue] = facts.map { d in
        var o = d.json.objectValue!
        let matches = matchingProfiles(for: d.key, in: profiles)
        o["profiles"] = .array(
          matches.map {
            .object(["id": .string($0.id), "digest": .string($0.digest)].merging(status($0)) { a, _ in a })
          })
        o["cutout"] =
          CutoutAnswer(
            key: d.key, reportsCutout: d.fingerprint.reportedNotch != nil, profile: matches.first, catalogue: catalogue
          ).json
        return .object(o)
      }
      return .object(["ok": .bool(true), "displays": .array(items)])
    }

    /// Each display of `facts` on a line, with the `profiles` for it below, most trusted first: `identify`.
    public static func identifyText(_ facts: [DisplayFacts], profiles: [Profile]) throws -> String {
      guard !facts.isEmpty else { throw NotchedError(.display, "no active displays") }
      return facts.map { d in
        let k = d.key
        var line =
          "\(d.name) (\(d.displayID)\(d.isMain ? ", main" : "")): \(k.modelIdentifier), panel \(k.panelWidth)×\(k.panelHeight), "
          + "vendor \(k.displayVendor), product \(k.displayProduct), mode \(d.geometry.framebufferWidth)×\(d.geometry.framebufferHeight)"
        if let n = d.fingerprint.reportedNotch {
          line += ", reported rectangle \(n.width)×\(n.height) pt at (\(n.x), \(n.y))"
        }
        let matches = matchingProfiles(for: d.key, in: profiles)
        for m in matches { line += "\n  profile \(profileLine(m))" }
        let cutout = CutoutAnswer(
          key: k, reportsCutout: d.fingerprint.reportedNotch != nil, profile: matches.first,
          catalogue: BundledCatalogue.catalogue)
        if matches.isEmpty && cutout.isKnownNone {
          line += "\n  no cut-out (\(cutout.trust)); nothing to profile"
        } else if matches.isEmpty {
          line +=
            "\n  no published profile for \(k.modelIdentifier); outline falls back to the reported rectangle. Make one: docs/check-a-mac.md"
        }
        return line
      }.joined(separator: "\n")
    }
  #endif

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

  /// The methods of `measurements` in order, each observer method once: an observer profile records one measurement
  /// per tool version that wrote or reduced its log, which can repeat a method. Other methods keep one entry per
  /// measurement.
  public static func methodNames(_ measurements: [NotchedCore.Measurement]) -> [String] {
    var seen = Set<MeasurementMethod>()
    return measurements.compactMap { m in
      if m.method == .observerVernier || m.method == .observerMatching, !seen.insert(m.method).inserted { return nil }
      return m.method.rawValue
    }
  }

  /// A profile's summary: key, status, error figures, shape, and how it was measured.
  public static func describe(_ p: Profile) -> JSONValue {
    let xs = p.contour.map(\.x)
    let ys = p.contour.map(\.y)
    // a cut-out of kind none has no contour, so no bounds
    let bounds: JSONValue =
      p.contour.isEmpty
      ? .null
      : .object([
        "x": .number(xs.min()!), "y": .number(ys.min()!), "width": .number(xs.max()! - xs.min()!),
        "height": .number(ys.max()! - ys.min()!),
      ])
    var o: [String: JSONValue] = [
      "ok": .bool(true), "id": .string(p.id), "digest": .string(p.digest), "scope": .string(p.scope.rawValue),
      "key": p.json["key"]!, "vertices": .integer(p.contour.count), "area": .number(signedArea(p.polygon)),
      "bounds": bounds, "coveragePixels": .integer(p.coverage?.count ?? 0),
      "error": p.json["error"]!, "parallax": p.json["parallax"]!, "observer": p.json["observer"]!,
      "alignment": .string(p.alignment.rawValue), "instrumentVerification": .string(p.instrumentVerification.rawValue),
      "methods": .array(methodNames(p.measurements).map { .string($0) }),
    ]
    // only when stated, so the description of an older profile is unchanged
    for key in ["cutout", "panel"] { if let v = p.json[key] { o[key] = v } }
    o.merge(status(p)) { a, _ in a }
    return .object(o)
  }

  // MARK: export

  /// The coverage raster for a display mode (the panel's own size when nil).
  public static func coverage(_ p: Profile, mode: DisplayMode?) throws -> JSONValue {
    let m = mode ?? DisplayMode(width: p.key.panelWidth, height: p.key.panelHeight)
    try requireRasterSize(m)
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

  /// The coverage of a display mode (the panel's own size when nil) as a greyscale PNG.
  public static func coveragePNG(_ p: Profile, mode: DisplayMode?) throws -> CoveragePNG {
    let m = mode ?? DisplayMode(width: p.key.panelWidth, height: p.key.panelHeight)
    try requireRasterSize(m)
    return try NotchedCore.coveragePNG(p, mode: m)
  }

  /// The largest width or height of a framebuffer a raster output allocates, in px.
  public static let maxRasterSide = 16384

  private static func requireRasterSize(_ mode: DisplayMode) throws {
    guard mode.width <= maxRasterSide, mode.height <= maxRasterSide else {
      throw NotchedError(.usage, "display mode \(mode): a side is over the limit of \(maxRasterSide) px")
    }
  }

  /// The JSON document describing a coverage PNG: its derivation, size, and the digest of its bytes.
  public static func coveragePNGSummary(_ p: Profile, _ png: CoveragePNG) -> JSONValue {
    var o: [String: JSONValue] = [
      "ok": .bool(true), "derivation": png.derivation.json, "bytes": .integer(png.bytes.count),
      "sha256": .string(SHA256.hash(png.bytes).prefixed),
    ]
    o.merge(status(p)) { a, _ in a }
    return .object(o)
  }

  /// The contour as an SVG document, the derivation record and the profile's status in its metadata: the bytes of
  /// `notched export PROFILE --format svg`.
  public static func svgDocument(_ p: Profile) throws -> [UInt8] {
    let svg = try svgPath(p)
    let meta = String(
      decoding: try JSONValue.object(["derivation": svg.derivation.json, "status": .string(p.status.rawValue)])
        .canonicalCompact(), as: UTF8.self
    )
    .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
    return Array(svg.document.replacingOccurrences(of: "<path ", with: "<metadata>\(meta)</metadata>\n<path ").utf8)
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
        try drawingDocument(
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
      if let raw = v[k] {
        guard let x = raw.doubleValue, x.isFinite else { throw NotchedError(.usage, "geometry.\(k) must be a number") }
        return x
      }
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
    let loops: [Loop<PanelPixels>] = try parseSVGPath(try svgPathData(in: shape), tolerance: flatten)
    return try compare(p, loops: loops, tolerance: tolerance, space: space, geometry: g, flatteningTolerance: flatten)
  }

  /// `validateShape` for a picture of the shape: the outer outline of the largest area of `ink` (hex sRGB, `RRGGBB` or
  /// `#RRGGBB`) in `region` of `image` is compared with the profile's outline. Image pixel (i, j) is the square
  /// [i, i+1) × [j, j+1) of `space`, with the image's top-left at that space's origin: a full capture, or a strip
  /// anchored at the top. `space` is panel-px or framebuffer-px. `traced` in the result says what was found: the
  /// outline's vertex count, the region, the ink areas seen, the background colour, and the image's source colour
  /// space, which was converted to sRGB (an untagged image is read as sRGB; colours outside sRGB are clipped).
  public static func validateShape(
    _ p: Profile, image: SRGBImage, ink: String, inkTolerance: Double = defaultInkTolerance, region: PixelRect? = nil,
    tolerance: Double, space: Space = .panel, geometry g: DisplayGeometry? = nil
  ) throws -> JSONValue {
    let (inkColor, limit) = try pictureArguments(
      p, ink: ink, inkTolerance: inkTolerance, tolerance: tolerance, space: space, geometry: g)
    try requirePictureFits(width: image.width, height: image.height, limit: limit, space: space)
    let trace = try traceInk(image, ink: inkColor, tolerance: inkTolerance, region: region)
    let doc = try compare(
      p, loops: [trace.loop], tolerance: tolerance, space: space, geometry: g, flatteningTolerance: 0)
    var o = doc.objectValue ?? [:]
    o.removeValue(forKey: "flatteningTolerance")
    o["traced"] = .object([
      "vertices": .integer(trace.loop.count),
      "region": .object([
        "x": .integer(trace.region.x), "y": .integer(trace.region.y), "width": .integer(trace.region.width),
        "height": .integer(trace.region.height),
      ]),
      "blobs": .integer(trace.blobs), "ink": .string(inkColor.description),
      "inkTolerance": .number(inkTolerance), "background": .string(trace.background.description),
      "sourceColorSpace": .string(image.sourceColorSpace), "convertedToSRGB": .bool(true),
      "assumedSRGB": .bool(image.sourceColorSpace == SRGBImage.untagged),
    ])
    return .object(o)
  }

  /// `validateShape` for a picture file (see the `image:` form). Needs ImageIO, so macOS only: elsewhere a usage error.
  public static func validateShape(
    _ p: Profile, imageFile: String, ink: String, inkTolerance: Double = defaultInkTolerance, region: PixelRect? = nil,
    tolerance: Double, space: Space = .panel, geometry g: DisplayGeometry? = nil
  ) throws -> JSONValue {
    #if canImport(NotchedMac)
      // everything that can be refused without the picture is refused before the file is opened, and the picture's size
      // before it is decoded
      let (_, limit) = try pictureArguments(
        p, ink: ink, inkTolerance: inkTolerance, tolerance: tolerance, space: space, geometry: g)
      let image = try loadSRGBImage(
        URL(fileURLWithPath: imageFile),
        acceptingSize: { width, height in
          try requirePictureFits(width: width, height: height, limit: limit, space: space)
        })
      return try validateShape(
        p, image: image, ink: ink, inkTolerance: inkTolerance, region: region, tolerance: tolerance, space: space,
        geometry: g)
    #else
      throw NotchedError(.usage, imageNeedsMacOS)
    #endif
  }

  /// The arguments of a picture comparison that need no picture: the ink colour, and the largest width and height the
  /// picture may have in `space`. Throws `usage` for a bad tolerance, ink, ink tolerance or space, or for framebuffer-px
  /// without geometry.
  private static func pictureArguments(
    _ p: Profile, ink: String, inkTolerance: Double, tolerance: Double, space: Space, geometry g: DisplayGeometry?
  ) throws -> (ink: InkColor, limit: (width: Int, height: Int)) {
    guard tolerance >= 0, tolerance.isFinite else { throw NotchedError(.usage, "tolerance must be zero or more") }
    guard space == .panel || space == .framebuffer else {
      throw NotchedError(.usage, "a picture is in panel-px or framebuffer-px, not \(space.rawValue)")
    }
    let inkColor = try InkColor(hex: ink)
    try checkInkTolerance(inkTolerance)
    if space == .framebuffer {
      guard let g else { throw NotchedError(.usage, "a picture in framebuffer-px needs a display or geometry") }
      return (inkColor, (g.framebufferWidth, g.framebufferHeight))
    }
    return (inkColor, (p.key.panelWidth, p.key.panelHeight))
  }

  /// Throws `usage` when a `width`×`height` picture is larger than `limit`, the size of `space`.
  private static func requirePictureFits(
    width: Int, height: Int, limit: (width: Int, height: Int), space: Space
  ) throws {
    guard width <= limit.width, height <= limit.height else {
      throw NotchedError(
        .usage,
        "the \(width)×\(height) picture is larger than the \(limit.width)×\(limit.height) \(space.rawValue) space"
          + (space == .panel ? "; use space framebuffer-px for a capture in framebuffer pixels" : ""))
    }
  }

  /// How far from the ink colour a pixel may be and still count as ink, in 8-bit RGB units.
  public static let defaultInkTolerance = 16.0

  /// The largest value in a picture region, in pixels: above any picture that is read (32768 a side), and far from
  /// the integer overflow that a sum of two region values would risk.
  public static let maxRegionValue = 1 << 20

  /// A region of a picture from `[x, y, width, height]`: whole pixels, the origin zero or more, the size above zero,
  /// every value at most `maxRegionValue`.
  public static func pixelRegion(_ v: [Int?], named name: String) throws -> PixelRect {
    guard v.count == 4, let x = v[0], let y = v[1], let w = v[2], let h = v[3], w > 0, h > 0, x >= 0, y >= 0,
      max(x, y, w, h) <= maxRegionValue
    else {
      throw NotchedError(
        .usage, "\(name): use X,Y,W,H, whole pixels, W and H above zero, no value above \(maxRegionValue)")
    }
    return PixelRect(x: x, y: y, width: w, height: h)
  }

  /// Whether this platform decodes pictures (ImageIO, macOS).
  public static var canReadImages: Bool {
    #if canImport(NotchedMac)
      return true
    #else
      return false
    #endif
  }

  /// The refusal of a display or geometry given with panel-px, which needs neither; one message for both sides.
  public static let geometryNotForPanel =
    "display and geometry are for a space other than panel-px; leave them out for panel-px"
  /// The message when `--image` is used where ImageIO is missing.
  public static let imageNeedsMacOS = "reading a picture needs macOS (ImageIO)"

  /// The comparison both forms share: `loops`, given in `space`, against the profile's outline on the panel.
  private static func compare(
    _ p: Profile, loops given: [Loop<PanelPixels>], tolerance: Double, space: Space, geometry g: DisplayGeometry?,
    flatteningTolerance flatten: Double
  ) throws -> JSONValue {
    try requireContour(p)
    var loops = given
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

/// NotchedDesign's SVG document builder, reached from inside `Operations`, whose own `svgDocument` hides it.
private func drawingDocument(layers: [SVGLayer], viewBox: Rect<PanelPixels>) throws -> String {
  try svgDocument(layers: layers, viewBox: viewBox)
}
