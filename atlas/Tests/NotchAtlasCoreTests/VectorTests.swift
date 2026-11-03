// Language-neutral test vectors in atlas/vectors/. Each run checks this implementation against them; with
// NOTCHATLAS_WRITE_VECTORS=1 the generated files are written instead (review the diff before keeping it).
import Foundation
import NotchAtlasCore
import Testing

private let vectorDir = atlasRoot.appendingPathComponent("vectors")
private let writing = ProcessInfo.processInfo.environment["NOTCHATLAS_WRITE_VECTORS"] == "1"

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
    var modes: [JSONValue] = []
    for m in [
      DisplayMode(width: 3024, height: 1964), DisplayMode(width: 3456, height: 2234),
      DisplayMode(width: 1800, height: 1169),
    ] {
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
    try check(
      "profile-synthetic-seed.expected.json",
      .object([
        "description": .string(
          "What derives from profile-synthetic-seed.json: its digest, coverage rasters (8-bit alpha digest and total coverage in millionths), row spans, and SVG path data digest."
        ),
        "digest": .string(p.digest),
        "coverage": .array(modes),
        "rowSpans": .array(
          spans.rows.map { .array([.integer($0.row), micro($0.left), micro($0.right), micro($0.rowCoverage)]) }),
        "svgPathSHA256": .string(SHA256.hash(Array(try svgPath(p).pathData.utf8)).hex),
      ]))
  }

  @Test func everyVectorProfileValidates() throws {
    let names = try FileManager.default.contentsOfDirectory(atPath: vectorDir.path).filter {
      $0.hasPrefix("profile-") && !$0.contains(".expected.")
    }
    #expect(!names.isEmpty)
    for name in names {
      let report = try validateProfile(bytes: [UInt8](try Data(contentsOf: vectorDir.appendingPathComponent(name))))
      #expect(report.problems == [], "\(name)")
      #expect(
        report.profile.map { !$0.status.isAuthoritative } == true, "\(name): vectors never claim measured or better")
    }
  }
}
