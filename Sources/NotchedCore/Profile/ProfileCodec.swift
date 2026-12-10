// Profile <-> JSON. Encoding writes every length at 0.001 px through JSONValue's canonical forms; decoding expects a
// document that already passed the schema, and reports anything else as a profile error.

extension Profile {
  /// The profile as JSON, `digest` included.
  public var json: JSONValue {
    var o = jsonWithoutDigest
    o["digest"] = .string(digest)
    return .object(o)
  }

  private var jsonWithoutDigest: [String: JSONValue] {
    func n(_ d: Double) -> JSONValue { .number(d) }
    func opt(_ d: Double?) -> JSONValue { d.map(JSONValue.number) ?? .null }
    var o: [String: JSONValue] = [
      "schema": .string(schema),
      "id": .string(id),
      "key": .object([
        "modelIdentifier": .string(key.modelIdentifier), "panelWidth": .integer(key.panelWidth),
        "panelHeight": .integer(key.panelHeight), "displayVendor": .integer(key.displayVendor),
        "displayProduct": .integer(key.displayProduct),
      ]),
      "fingerprint": .object([
        "reportedNotch": fingerprint.reportedNotch.map {
          .object(["x": n($0.x), "y": n($0.y), "width": n($0.width), "height": n($0.height)])
        } ?? .null,
        "scale": n(fingerprint.scale),
      ]),
      "definition": .string(Profile.definition),
      "status": .string(status.rawValue),
      "scope": .string(scope.rawValue),
      "error": .object([
        "contourMax95Straight": opt(error.contourMax95Straight),
        "contourMax95Corner": opt(error.contourMax95Corner), "coverageRMS": opt(error.coverageRMS),
      ]),
      "parallax": parallax.map { .object(["d": n($0.d), "sigma": n($0.sigma)]) } ?? .null,
      "units": .object(["length": .string("panel-px"), "parallax": .string("mm")]),
      "measurements": .array(
        measurements.map {
          .object([
            "method": .string($0.method.rawValue), "version": .string($0.version), "date": .string($0.date),
            "contributor": .string($0.contributor),
          ])
        }),
      "evidenceDigest": evidenceDigest.map(JSONValue.string) ?? .null,
      "observer": observer.map(\.json) ?? .null,
      "alignment": .string(alignment.rawValue),
      "instrumentVerification": .string(instrumentVerification.rawValue),
    ]
    // a cut-out of kind none has no contour to write; any other profile always writes one
    if !(cutout?.kind == .noCutout && contour.isEmpty) {
      o["contour"] = .array(contour.map { .object(["x": n($0.x), "y": n($0.y), "sigma": opt($0.sigma)]) })
    }
    if let cutout { o["cutout"] = cutout.json }
    if let panel { o["panel"] = panel.json }
    if let coverage {
      o["coverage"] = .array(
        coverage.map {
          .object(["x": .integer($0.x), "y": .integer($0.y), "value": n($0.value), "sigma": n($0.sigma)])
        })
    }
    return o
  }

  /// SHA-256 of the compact canonical serialisation without the `digest` field.
  public func computedDigest() throws -> String {
    SHA256.hash(try JSONValue.object(jsonWithoutDigest).canonicalCompact()).prefixed
  }

  /// The profile as it serialises: every number at 0.001 resolution, and `digest` computed. What a file holds.
  public func sealed() throws -> Profile {
    var p = try Profile.decode(JSONValue.parse(JSONValue.object(jsonWithoutDigest).canonicalCompact()), digest: "")
    p.digest = try p.computedDigest()
    return p
  }

  /// The file form: pretty canonical JSON.
  public func fileBytes() throws -> [UInt8] { try json.canonicalPretty() }

  /// Decodes a document that conforms to the schema. Does not check the digest; see `validate`.
  public static func decode(_ v: JSONValue) throws -> Profile {
    guard let digest = v["digest"]?.stringValue else { throw NotchedError(.profile, "no digest") }
    return try decode(v, digest: digest)
  }

  private static func decode(_ v: JSONValue, digest: String) throws -> Profile {
    func fail(_ what: String) -> NotchedError { NotchedError(.profile, "profile: \(what)") }
    func num(_ x: JSONValue?, _ what: String) throws -> Double {
      guard let d = x?.doubleValue else { throw fail("\(what) is not a number") }
      return d
    }
    func optNum(_ x: JSONValue?, _ what: String) throws -> Double? {
      guard let x, !x.isNull else { return nil }
      return try num(x, what)
    }
    func int(_ x: JSONValue?, _ what: String) throws -> Int {
      guard let i = x?.intValue else { throw fail("\(what) is not an integer") }
      return i
    }
    func str(_ x: JSONValue?, _ what: String) throws -> String {
      guard let s = x?.stringValue else { throw fail("\(what) is not a string") }
      return s
    }
    guard let schema = v["schema"]?.stringValue, supportedSchemaVersions.contains(schema) else {
      throw fail("schema is not one of \(supportedSchemaVersions.joined(separator: ", "))")
    }
    guard v["definition"]?.stringValue == definition else { throw fail("definition is not \(definition)") }
    let k = v["key"]
    let key = ProfileKey(
      modelIdentifier: try str(k?["modelIdentifier"], "key.modelIdentifier"),
      panelWidth: try int(k?["panelWidth"], "key.panelWidth"),
      panelHeight: try int(k?["panelHeight"], "key.panelHeight"),
      displayVendor: try int(k?["displayVendor"], "key.displayVendor"),
      displayProduct: try int(k?["displayProduct"], "key.displayProduct"))
    let f = v["fingerprint"]
    var notch: Rect<DisplayPoints>?
    if let r = f?["reportedNotch"], !r.isNull {
      notch = Rect(
        x: try num(r["x"], "x"), y: try num(r["y"], "y"), width: try num(r["width"], "width"),
        height: try num(r["height"], "height"))
    }
    let fingerprint = Fingerprint(reportedNotch: notch, scale: try num(f?["scale"], "fingerprint.scale"))
    var contourItems: [JSONValue] = []
    if let c = v["contour"] {
      guard let items = c.arrayValue else { throw fail("contour is not a list") }
      contourItems = items
    }
    let contour = try contourItems.map {
      ContourVertex(
        x: try num($0["x"], "contour x"), y: try num($0["y"], "contour y"), sigma: try optNum($0["sigma"], "sigma"))
    }
    var coverage: [CoveragePixel]?
    if let items = v["coverage"]?.arrayValue {
      coverage = try items.map {
        CoveragePixel(
          x: try int($0["x"], "coverage x"), y: try int($0["y"], "coverage y"), value: try num($0["value"], "value"),
          sigma: try num($0["sigma"], "sigma"))
      }
    }
    guard let status = ProfileStatus(rawValue: try str(v["status"], "status")) else { throw fail("unknown status") }
    guard let scope = ProfileScope(rawValue: try str(v["scope"], "scope")) else { throw fail("unknown scope") }
    let e = v["error"]
    let error = ProfileError(
      contourMax95Straight: try optNum(e?["contourMax95Straight"], "error"),
      contourMax95Corner: try optNum(e?["contourMax95Corner"], "error"),
      coverageRMS: try optNum(e?["coverageRMS"], "error"))
    var parallax: Parallax?
    if let p = v["parallax"], !p.isNull {
      parallax = Parallax(d: try num(p["d"], "d"), sigma: try num(p["sigma"], "sigma"))
    }
    guard let ms = v["measurements"]?.arrayValue else { throw fail("measurements is not a list") }
    let measurements = try ms.map { m -> Measurement in
      guard let method = MeasurementMethod(rawValue: try str(m["method"], "method")) else {
        throw fail("unknown method")
      }
      return Measurement(
        method: method, version: try str(m["version"], "version"), date: try str(m["date"], "date"),
        contributor: try str(m["contributor"], "contributor"))
    }
    let evidence = v["evidenceDigest"].flatMap { $0.isNull ? nil : $0.stringValue }
    var observer: ObserverSummary?
    if let o = v["observer"], !o.isNull { observer = try ObserverSummary.decode(o) }
    guard let alignment = Alignment(rawValue: try str(v["alignment"], "alignment")) else {
      throw fail("unknown alignment")
    }
    guard
      let verification = InstrumentVerification(
        rawValue: try str(v["instrumentVerification"], "instrumentVerification"))
    else { throw fail("unknown instrumentVerification") }
    var cutout: Cutout?
    if let c = v["cutout"] { cutout = try Cutout.decode(c) }
    var panel: PanelConstruction?
    if let p = v["panel"] { panel = try PanelConstruction.decode(p) }
    return Profile(
      schema: schema, id: try str(v["id"], "id"), key: key, fingerprint: fingerprint, contour: contour,
      coverage: coverage,
      status: status, scope: scope, error: error, parallax: parallax, measurements: measurements,
      evidenceDigest: evidence, observer: observer, alignment: alignment, instrumentVerification: verification,
      cutout: cutout, panel: panel, digest: digest)
  }
}

extension Cutout {
  var json: JSONValue {
    var o: [String: JSONValue] = ["kind": .string(kind.rawValue)]
    if let attachment { o["attachment"] = .string(attachment.rawValue) }
    return .object(o)
  }

  static func decode(_ v: JSONValue) throws -> Cutout {
    func fail(_ what: String) -> NotchedError { NotchedError(.profile, "profile: cutout \(what)") }
    guard let kind = v["kind"]?.stringValue.flatMap(CutoutKind.init(rawValue:)) else {
      throw fail("has an unknown kind")
    }
    let attachmentText = v["attachment"]?.stringValue
    switch kind {
    case .noCutout:
      guard v["attachment"] == nil else { throw fail("of kind none has an attachment") }
      return .noOpening
    case .notch, .hole:
      guard let attachment = attachmentText.flatMap(CutoutAttachment.init(rawValue:)) else {
        throw fail("of kind \(kind.rawValue) has no known attachment")
      }
      return kind == .notch ? .notch(attachment) : .hole(attachment)
    }
  }
}

extension PanelConstruction {
  var json: JSONValue {
    var o: [String: JSONValue] = ["technology": .string(technology.rawValue)]
    if let subpixelLayout {
      var l: [String: JSONValue] = ["name": .string(subpixelLayout.name)]
      switch subpixelLayout.verification {
      case .none: l["verification"] = .string("none")
      case .photo(let digest):
        l["verification"] = .string("photo")
        l["photoDigest"] = .string(digest)
      }
      o["subpixelLayout"] = .object(l)
    }
    if let corners { o["corners"] = corners.json }
    return .object(o)
  }

  /// The violations of the profile schema's `panel` definition by `block`.
  private static func panelSchemaViolations(_ block: JSONValue) throws -> [SchemaViolation] {
    guard let defs = try JSONValue.parse(profileSchemaText)["$defs"] else { return [] }
    let schema = try JSONSchema(.object(["$ref": .string("#/$defs/panel"), "$defs": defs]))
    return try schema.validate(block)
  }

  /// The first violation of the schema's own subschema for the `subpixelLayout` field `name` or `photoDigest` in
  /// `block`, worded `subpixelLayout.<field> ...`, or nil when both satisfy it. The `subpixelLayout` definition is a
  /// `oneOf`, whose violation names neither field.
  private static func panelLayoutFieldViolation(_ block: JSONValue) throws -> String? {
    guard let layout = block["subpixelLayout"]?.objectValue,
      let defs = try JSONValue.parse(profileSchemaText)["$defs"],
      let fields = defs["subpixelLayout"]?["oneOf"]?[0]?["properties"]?.objectValue
    else { return nil }
    for field in ["name", "photoDigest"] {
      guard let value = layout[field], var sub = fields[field]?.objectValue else { continue }
      sub["$defs"] = defs
      if let v = try JSONSchema(.object(sub)).validate(value).first {
        return "subpixelLayout.\(field) \(v.message)"
      }
    }
    return nil
  }

  /// Reads a panel description file: exactly the `panel` block of a profile (`technology`, and optionally
  /// `subpixelLayout` with `name`, `verification`, and `photoDigest`, and `corners`). A file that is not JSON, names a key the block
  /// does not have, or does not satisfy the schema's `panel` definition (a layout name outside lowercase letters, digits
  /// and hyphens, a photo digest that is not `sha256:` and 64 lowercase hex digits) is a `.file` error.
  public static func decodeFile(_ bytes: [UInt8]) throws -> PanelConstruction {
    func fail(_ what: String) -> NotchedError { NotchedError(.file, "panel description: \(what)") }
    let v: JSONValue
    do { v = try JSONValue.parse(bytes) } catch { throw fail("not JSON") }
    guard let top = v.objectValue else { throw fail("not a JSON object") }
    if let key = top.keys.sorted().first(where: { !["technology", "subpixelLayout", "corners"].contains($0) }) {
      throw fail("unknown key \(key)")
    }
    if let layout = top["subpixelLayout"] {
      guard let o = layout.objectValue else { throw fail("subpixelLayout is not an object") }
      if let key = o.keys.sorted().first(where: { !["name", "verification", "photoDigest"].contains($0) }) {
        throw fail("unknown key subpixelLayout.\(key)")
      }
    }
    // the layout name and the digest are checked against the schema's `panel` definition, the one place their
    // patterns are stated; the key checks above stay for their clearer message. A block the schema accepts always
    // decodes, so `decode` below cannot throw here.
    if let first = try panelSchemaViolations(v).first {
      throw fail(try panelLayoutFieldViolation(v) ?? first.description)
    }
    return try decode(v)
  }

  static func decode(_ v: JSONValue) throws -> PanelConstruction {
    func fail(_ what: String) -> NotchedError { NotchedError(.profile, "profile: panel \(what)") }
    guard let technology = v["technology"]?.stringValue.flatMap(PanelTechnology.init(rawValue:)) else {
      throw fail("has an unknown technology")
    }
    var corners: PanelCorners?
    if let c = v["corners"] { corners = try PanelCorners.decode(c) }
    guard let l = v["subpixelLayout"] else { return PanelConstruction(technology: technology, corners: corners) }
    guard let name = l["name"]?.stringValue else { throw fail("subpixel layout has no name") }
    let verification: SubpixelVerification
    switch l["verification"]?.stringValue {
    case "none":
      guard l["photoDigest"] == nil else { throw fail("subpixel layout without a photo has a photo digest") }
      verification = .none
    case "photo":
      guard let digest = l["photoDigest"]?.stringValue else {
        throw fail("subpixel layout checked by photo has no digest")
      }
      verification = .photo(digest: digest)
    default: throw fail("subpixel layout has an unknown verification")
    }
    return PanelConstruction(
      technology: technology, subpixelLayout: PanelSubpixelLayout(name: name, verification: verification),
      corners: corners)
  }
}

extension PanelCorner {
  var json: JSONValue {
    switch curve {
    case .circular: return .object(["curve": .string("circular"), "radius": .number(radius)])
    case .superellipse(let exponent):
      return .object(["curve": .string("superellipse"), "radius": .number(radius), "exponent": .number(exponent)])
    }
  }

  static func decode(_ v: JSONValue?, _ name: String) throws -> PanelCorner {
    func fail(_ what: String) -> NotchedError { NotchedError(.profile, "profile: panel corner \(name) \(what)") }
    guard let radius = v?["radius"]?.doubleValue else { throw fail("has no radius") }
    switch v?["curve"]?.stringValue {
    case "circular":
      guard v?["exponent"] == nil else { throw fail("is circular and has an exponent") }
      return .circular(radius: radius)
    case "superellipse":
      guard let exponent = v?["exponent"]?.doubleValue else { throw fail("is a superellipse without an exponent") }
      return .superellipse(radius: radius, exponent: exponent)
    default: throw fail("has an unknown curve")
    }
  }
}

extension PanelCorners {
  var json: JSONValue {
    .object([
      "topLeft": topLeft.json, "topRight": topRight.json, "bottomLeft": bottomLeft.json,
      "bottomRight": bottomRight.json,
    ])
  }

  static func decode(_ v: JSONValue) throws -> PanelCorners {
    PanelCorners(
      topLeft: try PanelCorner.decode(v["topLeft"], "topLeft"),
      topRight: try PanelCorner.decode(v["topRight"], "topRight"),
      bottomLeft: try PanelCorner.decode(v["bottomLeft"], "bottomLeft"),
      bottomRight: try PanelCorner.decode(v["bottomRight"], "bottomRight"))
  }
}

extension Interval {
  var json: JSONValue { .object(["value": .number(value), "lower": .number(lower), "upper": .number(upper)]) }
  static func decode(_ v: JSONValue?) throws -> Interval? {
    guard let v, !v.isNull else { return nil }
    guard let a = v["value"]?.doubleValue, let l = v["lower"]?.doubleValue, let u = v["upper"]?.doubleValue else {
      throw NotchedError(.profile, "profile: bad interval")
    }
    return Interval(value: a, lower: l, upper: u)
  }
}

extension ObserverSummary {
  var json: JSONValue {
    .object([
      "handle": .string(handle),
      "vernierCalibration": .array(
        vernier.map {
          .object(["configuration": .string($0.configuration), "bias": $0.bias.json, "sigma": .number($0.sigma)])
        }),
      "matchingCalibration": .object([
        "offset": .number(matching.offset), "gain": .number(matching.gain), "maxBias": .number(matching.maxBias),
      ]),
      "width": width?.json ?? .null, "centre": centre?.json ?? .null, "canCorroborate": .bool(canCorroborate),
    ])
  }

  static func decode(_ v: JSONValue) throws -> ObserverSummary {
    func fail() -> NotchedError { NotchedError(.profile, "profile: bad observer record") }
    guard let handle = v["handle"]?.stringValue, let vs = v["vernierCalibration"]?.arrayValue,
      let m = v["matchingCalibration"], let offset = m["offset"]?.doubleValue, let gain = m["gain"]?.doubleValue,
      let maxBias = m["maxBias"]?.doubleValue, let can = v["canCorroborate"]?.boolValue
    else { throw fail() }
    let vernier = try vs.map { c -> VernierCalibration in
      guard let config = c["configuration"]?.stringValue, let bias = try Interval.decode(c["bias"]),
        let sigma = c["sigma"]?.doubleValue
      else { throw fail() }
      return VernierCalibration(configuration: config, bias: bias, sigma: sigma)
    }
    return ObserverSummary(
      handle: handle, vernier: vernier, matching: MatchingCalibration(offset: offset, gain: gain, maxBias: maxBias),
      width: try Interval.decode(v["width"]), centre: try Interval.decode(v["centre"]), canCorroborate: can)
  }
}
