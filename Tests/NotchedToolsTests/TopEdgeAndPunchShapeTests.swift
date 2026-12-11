import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import NotchedTools
import Testing

/// The tools on the two schema 0.5 hole vectors: `profile-synthetic-island.json`, a stadium on the top edge (kind
/// `hole`, attachment `top-edge`), and `profile-synthetic-hole-punch.json`, a circle inside the panel. Pictures are
/// built in memory, so everything here runs on Linux too.
@Suite struct TopEdgeAndPunchShapeTests {
  struct Case: Sendable, CustomStringConvertible {
    let name: String
    let model: HoleModel
    let attachment: CutoutAttachment
    var description: String { name }
    var profile: Profile {
      try! Operations.loadProfile(
        packageRoot.appendingPathComponent("vectors/schema-0.5/profile-synthetic-\(name).json").path)
    }
  }

  static let cases = [
    Case(
      name: "island", model: .stadium(centre: Point(x: 1512, y: 18), halfLength: 50, radius: 18, angle: 0),
      attachment: .topEdge),
    Case(name: "hole-punch", model: .circle(centre: Point(x: 1480, y: 36), radius: 14), attachment: .interior),
  ]

  static func path(_ model: HoleModel, dx: Double = 0) throws -> String {
    pathData([try model.outline(step: 0.2).map { Point(x: $0.x + dx, y: $0.y) }])
  }

  @Test(arguments: cases) func theVectorIsTheShapeItNames(_ c: Case) throws {
    let p = c.profile
    #expect(p.resolvedCutout == .hole(c.attachment))
    let contour = try NotchContour(profile: p)
    #expect(contour.isClosed == (c.attachment == .interior))
    let fit = try contour.fitHole(.stadium)
    #expect(fit.maxDeviation < 0.01, "\(fit.maxDeviation)")
  }

  @Test(arguments: cases) func theShapesPathIsWithinAndAShiftedOneIsNot(_ c: Case) throws {
    let exact = try Operations.validateShape(c.profile, shape: Self.path(c.model), tolerance: 0.05)
    #expect(exact["within"] == .bool(true), "\(exact)")
    #expect((exact["maxDeviation"]?.doubleValue ?? 1) < 0.01)
    let shifted = try Operations.validateShape(c.profile, shape: Self.path(c.model, dx: 0.5), tolerance: 0.05)
    #expect(shifted["within"] == .bool(false))
    #expect(abs((shifted["maxDeviation"]?.doubleValue ?? 0) - 0.5) < 0.01, "\(shifted)")
  }

  @Test(arguments: cases) func aPictureOfTheShapeIsTracedAndWithinTheTolerance(_ c: Case) throws {
    let p = c.profile
    let image = picture(of: [p.polygon], width: 1800, height: 80)
    let doc = try Operations.validateShape(p, image: image, ink: "000000", tolerance: 0.6)
    #expect(doc["within"] == .bool(true), "\(doc)")
    #expect(doc["traced"]?["blobs"] == .integer(1))
    let moved = picture(of: NotchedTestSupport.moved([p.polygon], dx: 2, dy: 0), width: 1800, height: 80)
    let off = try Operations.validateShape(p, image: moved, ink: "000000", tolerance: 0.6)
    #expect(off["within"] == .bool(false) && abs((off["maxDeviation"]?.doubleValue ?? 0) - 2) < 0.3, "\(off)")
  }

  /// `transform` takes points, not a profile: the contour round-trips through every space whatever its shape.
  @Test(arguments: cases) func theContourRoundTripsThroughEverySpace(_ c: Case) throws {
    let g = DisplayGeometry(
      panelWidth: 3024, panelHeight: 1964, framebufferWidth: 2560, framebufferHeight: 1664, pointWidth: 1280,
      pointHeight: 832, globalOrigin: Point(x: -1280, y: 300))
    let points = c.profile.polygon.map { [$0.x, $0.y] }
    var current = points
    var space = Operations.Space.panel
    for next in [Operations.Space.framebuffer, .global, .panel] {
      let r = try Operations.transform(current, from: space, to: next, geometry: g)
      current = (r["points"]?.arrayValue ?? []).map { $0.arrayValue!.map { $0.doubleValue! } }
      space = next
    }
    #expect(current.count == points.count)
    for (a, b) in zip(points, current) { #expect(abs(a[0] - b[0]) < 1e-9 && abs(a[1] - b[1]) < 1e-9) }
  }

  /// A stadium on the top edge is one run in every row it touches, the first row included; so is a circle.
  @Test(arguments: cases) func eachRowIsOneRunAndCoverageAddsUpToTheArea(_ c: Case) throws {
    let p = c.profile
    let rows = try rowSpans(p).rows
    #expect(rows.allSatisfy { $0.left < $0.right && $0.rowCoverage > 0 && $0.rowCoverage <= 1 })
    let bounds = c.model.bounds
    #expect(rows.count == Int(bounds.height.rounded(.up)))
    #expect(rows.first?.row == Int(bounds.minY.rounded(.down)))
    let native = try coverageRaster(p, mode: DisplayMode(width: 3024, height: 1964))
    #expect(abs(native.values.reduce(0, +) - c.model.area) < 0.5)
  }
}
