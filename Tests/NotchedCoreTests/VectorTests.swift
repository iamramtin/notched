// Language-neutral test vectors in vectors/. Each run checks this implementation against them; with
// NOTCHED_WRITE_VECTORS=1 the generated files are written instead (review the diff before keeping it).
import Foundation
import NotchedCore
import Testing

private let vectorDir = packageRoot.appendingPathComponent("vectors")
private let writing = ProcessInfo.processInfo.environment["NOTCHED_WRITE_VECTORS"] == "1"

/// Micro-units, for exact comparison of values the canonical form would round to 0.001.
private func micro(_ v: Double) -> JSONValue { .integer(Int((v * 1_000_000).rounded())) }

private func check(_ name: String, _ generated: JSONValue) throws {
  let url = vectorDir.appendingPathComponent(name)
  let bytes = try generated.canonicalPretty()
  if writing {
    try FileManager.default.createDirectory(at: vectorDir, withIntermediateDirectories: true)
    try Data(bytes).write(to: url)
    return
  }
  let stored = try #require(FileManager.default.contents(atPath: url.path), "missing \(name)")
  #expect([UInt8](stored) == bytes, "\(name) differs from this implementation")
}

private let canonicalCases: [String] = [
  #"{"b":1,"a":[true,false,null],"c":{"z":"é","y":"a\"b"}}"#,
  #"[0.0005,-0.0004,1.25,-3,1e2,0.1]"#,
  #"{"key":"tab\tnewline\ncontrol\u0001"}"#,
  #"{"Z":1,"a":2,"é":3,"z":4}"#,
  #"[]"#,
  #"{}"#,
]

/// Numbers as they appear in a profile field of each type: JSON text in, canonical text out. Decimal output rounds the
/// binary64 product x × 1000 half away from zero, so 1.0005 (stored as 1.000499…, whose product rounds to exactly
/// 1000.5) is written 1.001.
private let numberCases: [(input: String, type: String)] = [
  ("1.0005", "decimal"), ("2.675", "decimal"), ("1328", "decimal"), ("-0.0005", "decimal"), ("-0.0004", "decimal"),
  ("1e2", "decimal"), ("1328", "integer"), ("1328.0", "integer"), ("-3", "integer"),
]

private let polygons: [(name: String, points: [(Double, Double)], bounds: PixelRect)] = [
  (
    "unit square offset by a quarter", [(0.25, 0.25), (1.25, 0.25), (1.25, 1.25), (0.25, 1.25)],
    PixelRect(x: 0, y: 0, width: 2, height: 2)
  ),
  ("triangle", [(0.3, 0.1), (4.7, 1.9), (1.2, 3.8)], PixelRect(x: 0, y: 0, width: 5, height: 4)),
  (
    "concave L", [(0.5, 0.5), (3.5, 0.5), (3.5, 1.5), (1.5, 1.5), (1.5, 3.5), (0.5, 3.5)],
    PixelRect(x: 0, y: 0, width: 4, height: 4)
  ),
  ("thin sliver", [(0.1, 0.45), (5.9, 0.5), (0.1, 0.55)], PixelRect(x: 0, y: 0, width: 6, height: 1)),
]

@Suite struct VectorTests {
  @Test func canonicalNumbers() throws {
    let cases: [JSONValue] = try numberCases.map { c in
      let v = try JSONValue.parse(Array(c.input.utf8))
      let typed: JSONValue
      if c.type == "integer" {
        typed = .integer(try #require(v.intValue, "\(c.input) is not an integer"))
      } else {
        typed = .number(try #require(v.doubleValue))
      }
      return .object([
        "input": .string(c.input), "type": .string(c.type),
        "canonical": .string(String(decoding: try typed.canonicalCompact(), as: UTF8.self)),
      ])
    }
    try check(
      "canonical-numbers.json",
      .object([
        "description": .string(
          "A number's JSON text in a profile field of the given schema type, and its canonical text. The field's type, not the text, decides between integer and decimal output; decimal output is round half away from zero of the IEEE 754 binary64 product x × 1000."
        ),
        "cases": .array(cases),
      ]))
    // the stored cases this text names
    let byInput = Dictionary(
      cases.map { (($0["input"]!.stringValue! + "/" + $0["type"]!.stringValue!), $0["canonical"]!.stringValue!) },
      uniquingKeysWith: { a, _ in a })
    #expect(byInput["1.0005/decimal"] == "1.001")
    #expect(byInput["2.675/decimal"] == "2.675")
    #expect(byInput["1328/decimal"] == "1328.000")
    #expect(byInput["1328.0/integer"] == "1328")
    #expect(byInput["-0.0004/decimal"] == "0.000")
  }

  /// A profile written with an integer in a decimal field has the same digest and canonical bytes as its canonical
  /// form: the schema field's type decides the output.
  @Test func integerInADecimalFieldIsCanonicalised() throws {
    let url = vectorDir.appendingPathComponent("profile-synthetic-seed.json")
    let bytes = [UInt8](try #require(FileManager.default.contents(atPath: url.path)))
    let text = String(decoding: bytes, as: UTF8.self)
    let original = try #require(validateProfile(bytes: bytes).profile)
    // the first vertex's x, written as 1328.000, becomes the integer 1328
    let first = try fixedDecimal(original.contour[0].x)
    #expect(first.hasSuffix(".000"))
    let marker = "\"x\": \(first)"
    let range = try #require(text.range(of: marker))
    let rewritten = text.replacingCharacters(in: range, with: "\"x\": \(first.dropLast(4))")
    let report = try validateProfile(bytes: Array(rewritten.utf8))
    #expect(report.ok, "\(report.problems)")
    let p = try #require(report.profile)
    #expect(p.digest == original.digest)
    #expect(try p.computedDigest() == original.digest)
    #expect(try p.fileBytes() == bytes)
  }

  @Test func canonicalJSON() throws {
    let cases: [JSONValue] = try canonicalCases.map { text in
      let v = try JSONValue.parse(text)
      let compact = try v.canonicalCompact()
      return .object([
        "input": .string(text), "canonical": .string(String(decoding: compact, as: UTF8.self)),
        "sha256": .string(SHA256.hash(compact).hex),
      ])
    }
    try check(
      "canonical-json.json",
      .object([
        "description": .string("JSON text, its compact canonical form, and that form's SHA-256."),
        "cases": .array(cases),
      ]))
  }

  @Test func rasterization() throws {
    let cases: [JSONValue] = polygons.map { c in
      let pts = c.points.map { Point<PanelPixels>(x: $0.0, y: $0.1) }
      return .object([
        "name": .string(c.name),
        "polygon": .array(c.points.map { .array([micro($0.0), micro($0.1)]) }),
        "bounds": .array([
          .integer(c.bounds.x), .integer(c.bounds.y), .integer(c.bounds.width), .integer(c.bounds.height),
        ]),
        "coverage": .array(rasterize(pts, bounds: c.bounds).map(micro)),
      ])
    }
    try check(
      "rasterize.json",
      .object([
        "description": .string(
          "Exact area coverage: polygon vertices and per-pixel coverage in millionths, row-major over bounds [x, y, width, height]."
        ),
        "cases": .array(cases),
      ]))
    // the first case by hand: the square covers 0.75² of pixel (0,0), 0.75 × 0.25 of (1,0) and (0,1), 0.25² of (1,1)
    #expect(
      rasterize(polygons[0].points.map { Point<PanelPixels>(x: $0.0, y: $0.1) }, bounds: polygons[0].bounds)
        .map { ($0 * 1e6).rounded() } == [562_500, 187_500, 187_500, 62_500])
  }

  @Test func transforms() throws {
    let g = DisplayGeometry(
      panelWidth: 3024, panelHeight: 1964, framebufferWidth: 2560, framebufferHeight: 1664, pointWidth: 1280,
      pointHeight: 832, globalOrigin: Point(x: -1280, y: 300))
    let points: [(Double, Double)] = [(0, 0), (3024, 1964), (1512, 32), (1328.5, 63.25)]
    let cases: [JSONValue] = points.map { p in
      let pp = Point<PanelPixels>(x: p.0, y: p.1)
      let fb = g.panelToFramebuffer.apply(pp)
      let pt = g.panelToPoints.apply(pp)
      let gl = g.panelToGlobal.apply(pp)
      return .object([
        "panel": .array([micro(p.0), micro(p.1)]), "framebuffer": .array([micro(fb.x), micro(fb.y)]),
        "points": .array([micro(pt.x), micro(pt.y)]), "global": .array([micro(gl.x), micro(gl.y)]),
      ])
    }
    try check(
      "transforms.json",
      .object([
        "description": .string(
          "Panel pixels to framebuffer pixels, display points (top-left, y down), and AppKit global points (bottom-left, y up), in millionths."
        ),
        "display": .object([
          "panelWidth": .integer(3024), "panelHeight": .integer(1964), "framebufferWidth": .integer(2560),
          "framebufferHeight": .integer(1664), "pointWidth": .integer(1280), "pointHeight": .integer(832),
          "globalOriginX": .integer(-1280), "globalOriginY": .integer(300),
        ]),
        "cases": .array(cases),
      ]))
  }

  /// A synthetic seed profile and what derives from it. The profile file round-trips byte for byte.
  @Test func seedProfile() throws {
    let p = try syntheticProfile(status: .seed, id: "synthetic-seed")
    let bytes = try p.fileBytes()
    let url = vectorDir.appendingPathComponent("profile-synthetic-seed.json")
    if writing { try Data(bytes).write(to: url) }
    let stored = [UInt8](try #require(FileManager.default.contents(atPath: url.path)))
    #expect(stored == bytes)
    let back = try validateProfile(bytes: stored)
    #expect(back.problems == [] && back.profile == p)
    #expect(try back.profile!.fileBytes() == stored)
    try check(
      "profile-synthetic-seed.expected.json",
      try derivedVector(
        p, file: "profile-synthetic-seed.json",
        modes: [
          DisplayMode(width: 3024, height: 1964), DisplayMode(width: 3456, height: 2234),
          DisplayMode(width: 1800, height: 1169),
        ]))
  }

  /// What derives from a profile: its digest, coverage rasters for `modes`, row spans, and SVG path digest.
  private func derivedVector(_ p: Profile, file: String, modes displayModes: [DisplayMode]) throws -> JSONValue {
    var modes: [JSONValue] = []
    for m in displayModes {
      let r = try coverageRaster(p, mode: m)
      modes.append(
        .object([
          "mode": .string(m.description),
          "bounds": .array([
            .integer(r.bounds.x), .integer(r.bounds.y), .integer(r.bounds.width), .integer(r.bounds.height),
          ]),
          "totalCoverage": micro(r.values.reduce(0, +)),
          "alphaSHA256": .string(SHA256.hash(r.alpha.bytes).hex),
        ]))
    }
    let spans = try rowSpans(p)
    return .object([
      "description": .string(
        "What derives from \(file): its digest, coverage rasters (8-bit alpha digest and total coverage in millionths), row spans, and SVG path data digest."
      ),
      "digest": .string(p.digest),
      "coverage": .array(modes),
      "rowSpans": .array(
        spans.rows.map { .array([.integer($0.row), micro($0.left), micro($0.right), micro($0.rowCoverage)]) }),
      "svgPathSHA256": .string(SHA256.hash(Array(try svgPath(p).pathData.utf8)).hex),
    ])
  }

  /// A profile vector: its file holds the fixture's canonical form, validates, and decodes back to the fixture.
  private func checkProfileVector(_ p: Profile, folder: String, name: String, refusal: String? = nil) throws {
    let dir = vectorDir.appendingPathComponent(folder)
    let url = dir.appendingPathComponent(name)
    let bytes = try p.fileBytes()
    if writing {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try Data(bytes).write(to: url)
    }
    let stored = [UInt8](try #require(FileManager.default.contents(atPath: url.path), "missing \(name)"))
    #expect(stored == bytes, "\(name) differs from this implementation")
    let report = try validateProfile(bytes: stored)
    if let refusal {
      #expect(report.problems.count == 1 && report.problems[0].hasPrefix(refusal + ": "), "\(name): \(report.problems)")
    } else {
      #expect(report.problems == [], "\(name)")
    }
    #expect(report.profile == p)
    #expect(try report.profile?.fileBytes() == stored)
    #expect(try p.sealed() == p)
  }

  /// A synthetic hole in schema 0.4: a cutout and a panel, a contour inside the panel.
  @Test func holeProfile() throws {
    let p = try syntheticHoleProfile()
    try checkProfileVector(p, folder: "schema-0.4", name: "profile-synthetic-hole.json")
    #expect(p.schema == "0.4" && p.cutout == .hole(.interior) && p.panel?.technology == .oled)
    let modes = [
      DisplayMode(width: 3024, height: 1964), DisplayMode(width: 1512, height: 982),
      DisplayMode(width: 1800, height: 1169),
    ]
    try check(
      "schema-0.4/profile-synthetic-hole.expected.json",
      try derivedVector(p, file: "schema-0.4/profile-synthetic-hole.json", modes: modes))
    // the coverage of a mode that maps panel pixels one to one adds up to the polygon's area, and a scaled mode's
    // to the area scaled by the squared factor
    let polygon = p.polygon
    var twiceArea = 0.0
    for i in polygon.indices {
      let a = polygon[i]
      let b = polygon[(i + 1) % polygon.count]
      twiceArea += a.x * b.y - b.x * a.y
    }
    let area = abs(twiceArea) / 2
    let native = try coverageRaster(p, mode: modes[0])
    #expect(abs(native.values.reduce(0, +) - area) < 1e-6)
    let half = try coverageRaster(p, mode: modes[1])
    #expect(abs(half.values.reduce(0, +) - area / 4) < 1e-6)
    // a circle is one run in every row it touches: rows come in 1-pixel steps from its top to its bottom
    let rows = try rowSpans(p).rows
    #expect(rows.first?.row == 28 && rows.last?.row == 51 && rows.count == 24)
  }

  /// A synthetic island-style cut-out in schema 0.5: a stadium on the top edge, kind `hole`, attachment `top-edge`.
  @Test func islandProfile() throws {
    let p = try syntheticIslandProfile()
    try checkProfileVector(p, folder: "schema-0.5", name: "profile-synthetic-island.json")
    #expect(p.schema == "0.5" && p.cutout == .hole(.topEdge) && p.status == .seed)
    let modes = [
      DisplayMode(width: 3024, height: 1964), DisplayMode(width: 1512, height: 982),
      DisplayMode(width: 1800, height: 1169),
    ]
    try check(
      "schema-0.5/profile-synthetic-island.expected.json",
      try derivedVector(p, file: "schema-0.5/profile-synthetic-island.json", modes: modes))
    // native coverage adds up to the stadium's area, 100 × 36 plus a circle of radius 18, within the contour's chords
    let native = try coverageRaster(p, mode: modes[0])
    let area = 100 * 36 + Double.pi * 18 * 18
    #expect(abs(native.values.reduce(0, +) - area) < 0.5)
    // one run in each of rows 0 to 35, the first from the top edge
    let rows = try rowSpans(p).rows
    #expect(rows.first?.row == 0 && rows.last?.row == 35 && rows.count == 36)
    #expect(rows[0].left < 1462 && rows[0].right > 1562)
  }

  /// A synthetic hole-punch cut-out in schema 0.5: a circle inside the panel, kind `hole`, attachment `interior`.
  @Test func holePunchProfile() throws {
    let p = try syntheticHolePunchProfile()
    try checkProfileVector(p, folder: "schema-0.5", name: "profile-synthetic-hole-punch.json")
    #expect(p.schema == "0.5" && p.cutout == .hole(.interior) && p.status == .seed)
    let modes = [
      DisplayMode(width: 3024, height: 1964), DisplayMode(width: 1512, height: 982),
      DisplayMode(width: 1800, height: 1169),
    ]
    try check(
      "schema-0.5/profile-synthetic-hole-punch.expected.json",
      try derivedVector(p, file: "schema-0.5/profile-synthetic-hole-punch.json", modes: modes))
    let native = try coverageRaster(p, mode: modes[0])
    #expect(abs(native.values.reduce(0, +) - Double.pi * 14 * 14) < 0.5)
    let rows = try rowSpans(p).rows
    #expect(rows.first?.row == 22 && rows.last?.row == 49 && rows.count == 28)
  }

  /// A refusal vector: a synthetic display with no cut-out in schema 0.4, no `contour` key at all. Validation refuses
  /// it by name and that is its only problem.
  @Test func noneProfile() throws {
    let p = try syntheticNoneProfile()
    try checkProfileVector(p, folder: "schema-0.4", name: "profile-synthetic-none.json", refusal: "cutout-none-refused")
    let text = String(decoding: try p.fileBytes(), as: UTF8.self)
    #expect(!text.contains("\"contour\""))
    #expect(p.status == .reported && p.cutout == Cutout.noOpening && p.contour.isEmpty)
  }

  /// A synthetic notch seed in schema 0.5 with four corners: a circular pair and a superellipse pair.
  @Test func cornersProfile() throws {
    let p = try syntheticCornersProfile()
    try checkProfileVector(p, folder: "schema-0.5", name: "profile-synthetic-corners.json")
    #expect(p.schema == "0.5" && p.status == .seed && p.panel?.corners?.bottomLeft.radius == 56)
    try check(
      "schema-0.5/profile-synthetic-corners.expected.json",
      try derivedVector(
        p, file: "schema-0.5/profile-synthetic-corners.json",
        modes: [
          DisplayMode(width: 3024, height: 1964), DisplayMode(width: 1512, height: 982),
          DisplayMode(width: 1800, height: 1169),
        ]))
  }

  /// A valid notchless display in schema 0.5: no `contour` key, four circular corners. The same display in schema 0.4
  /// is the refusal vector.
  @Test func noneProfileIsValidInSchema05() throws {
    let p = try syntheticNoneProfile05()
    try checkProfileVector(p, folder: "schema-0.5", name: "profile-synthetic-none.json")
    #expect(!String(decoding: try p.fileBytes(), as: UTF8.self).contains("\"contour\""))
    #expect(p.schema == "0.5" && p.status == .reported && p.cutout == Cutout.noOpening && p.contour.isEmpty)
  }

  /// Every profile vector, in every folder, validates (the none vector is refused by name) and none claims measured
  /// or better.
  @Test func everyVectorProfileValidates() throws {
    let names = try #require(FileManager.default.enumerator(atPath: vectorDir.path)).compactMap { $0 as? String }
      .filter { ($0 as NSString).lastPathComponent.hasPrefix("profile-") && !$0.contains(".expected.") }
    #expect(names.contains("schema-0.2/profile-synthetic-seed.json"))
    #expect(names.contains("schema-0.4/profile-synthetic-hole.json"))
    #expect(names.contains("schema-0.4/profile-synthetic-none.json"))
    #expect(names.contains("schema-0.5/profile-synthetic-none.json"))
    #expect(names.contains("schema-0.5/profile-synthetic-corners.json"))
    #expect(names.contains("schema-0.5/profile-synthetic-island.json"))
    #expect(names.contains("schema-0.5/profile-synthetic-hole-punch.json"))
    for name in names {
      let report = try validateProfile(bytes: [UInt8](try Data(contentsOf: vectorDir.appendingPathComponent(name))))
      if name == "schema-0.4/profile-synthetic-none.json" {
        #expect(report.problems.map { String($0.prefix(19)) } == ["cutout-none-refused"], "\(name)")
      } else {
        #expect(report.problems == [], "\(name)")
      }
      #expect(
        report.profile.map { !$0.status.isAuthoritative } == true, "\(name): vectors never claim measured or better")
    }
  }
}
