import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import NotchedTools
import Testing

let holeVector = packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-hole.json").path

/// The tools on an interior contour: `vectors/schema-0.4/profile-synthetic-hole.json`, a circle of radius 12 px at
/// (1512, 40). Pictures are built in memory, so everything here runs on Linux too.
@Suite struct HoleShapeTests {
  static let profile = try! Operations.loadProfile(holeVector)
  static let circle = HoleModel.circle(centre: Point(x: 1512, y: 40), radius: 12)
  static let scaled = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: 1512, framebufferHeight: 982, pointWidth: 1512,
    pointHeight: 982, globalOrigin: Point(x: 0, y: 0))

  static func path(of model: HoleModel, dx: Double = 0, scale: Double = 1) throws -> String {
    pathData([try model.outline(step: 0.2).map { Point(x: ($0.x + dx) * scale, y: $0.y * scale) }])
  }

  @Test func theHoleVectorIsTheCircleItNames() throws {
    #expect(Self.profile.resolvedCutout == .hole(.interior))
    let fit = try NotchContour(profile: Self.profile).fitHole(.circle)
    #expect(fit.model.radius > 11.99 && fit.model.radius < 12.01)
  }

  @Test func theHolePathIsWithinAndAShiftedOneIsNot() throws {
    let exact = try Operations.validateShape(Self.profile, shape: Self.path(of: Self.circle), tolerance: 0.05)
    #expect(exact["within"] == .bool(true), "\(exact)")
    // the profile's vertices are 0.196 px apart: the chords lie 0.0005 px inside the circle
    #expect((exact["maxDeviation"]?.doubleValue ?? 1) < 0.01)
    let shifted = try Operations.validateShape(
      Self.profile, shape: Self.path(of: Self.circle, dx: 0.5), tolerance: 0.05)
    #expect(shifted["within"] == .bool(false))
    #expect(abs((shifted["maxDeviation"]?.doubleValue ?? 0) - 0.5) < 0.01, "\(shifted)")
    // the shift is along x: the right and left of the ring are off, and the segments name where
    #expect(shifted["segments"] != nil && (shifted["shapeArea"]?.doubleValue ?? 0) > 400)
  }

  @Test func theSameShapeInFramebufferPixelsGivesTheSameDeviation() throws {
    let panel = try Operations.validateShape(Self.profile, shape: Self.path(of: Self.circle, dx: 0.5), tolerance: 0.05)
    // half the scale: a 0.25 px shift in framebuffer pixels is 0.5 px in panel pixels
    let half = try Operations.validateShape(
      Self.profile, shape: Self.path(of: Self.circle, dx: 0.5, scale: 0.5), tolerance: 0.05, space: .framebuffer,
      geometry: Self.scaled)
    let a = try #require(panel["maxDeviation"]?.doubleValue)
    let b = try #require(half["maxDeviation"]?.doubleValue)
    #expect(abs(a - b) < 1e-6, "\(a) \(b)")
    #expect(half["space"] == .string("framebuffer-px"))
    // read as panel pixels the half-scale shape is a different shape
    let wrong = try Operations.validateShape(
      Self.profile, shape: Self.path(of: Self.circle, dx: 0.5, scale: 0.5), tolerance: 0.05)
    #expect((wrong["maxDeviation"]?.doubleValue ?? 0) > 700)
  }

  @Test func aPictureOfTheHoleIsTracedAndWithinTheTolerance() throws {
    let image = picture(of: [Self.profile.polygon], width: 1800, height: 80)
    let doc = try Operations.validateShape(Self.profile, image: image, ink: "000000", tolerance: 0.6)
    #expect(doc["within"] == .bool(true), "\(doc)")
    #expect((doc["traced"]?["vertices"]?.intValue ?? 0) > 0 && doc["traced"]?["blobs"] == .integer(1))
    // the same picture moved by 2 px is off by about that much
    let moved = picture(of: NotchedTestSupport.moved([Self.profile.polygon], dx: 2, dy: 0), width: 1800, height: 80)
    let off = try Operations.validateShape(Self.profile, image: moved, ink: "000000", tolerance: 0.6)
    #expect(off["within"] == .bool(false) && abs((off["maxDeviation"]?.doubleValue ?? 0) - 2) < 0.3, "\(off)")
  }

  @Test func theContourRoundTripsThroughEverySpaceInAScaledMode() throws {
    let g = DisplayGeometry(
      panelWidth: 3024, panelHeight: 1964, framebufferWidth: 2560, framebufferHeight: 1664, pointWidth: 1280,
      pointHeight: 832, globalOrigin: Point(x: -1280, y: 300))
    let points = Self.profile.polygon.map { [$0.x, $0.y] }
    var current = points
    var space = Operations.Space.panel
    for next in [Operations.Space.framebuffer, .global, .panel] {
      let r = try Operations.transform(current, from: space, to: next, geometry: g)
      current = (r["points"]?.arrayValue ?? []).map { $0.arrayValue!.map { $0.doubleValue! } }
      space = next
    }
    #expect(current.count == points.count)
    for (a, b) in zip(points, current) { #expect(abs(a[0] - b[0]) < 1e-9 && abs(a[1] - b[1]) < 1e-9) }
    // the framebuffer is smaller than the panel: the hole's centre lands at the scaled position
    let fb = try Operations.transform([[1512, 40]], from: .panel, to: .framebuffer, geometry: g)
    let centre = (fb["points"]?[0]?.arrayValue ?? []).map { $0.doubleValue! }
    #expect(abs(centre[0] - 1512 * 2560 / 3024) < 1e-9 && abs(centre[1] - 40 * 1664 / 1964) < 1e-9, "\(centre)")
  }

  @Test func coverageAddsUpToTheHolesArea() throws {
    let native = try coverageRaster(Self.profile, mode: DisplayMode(width: 3024, height: 1964))
    let area = Double.pi * 144
    // a 384-gon inscribed in the circle: its area is 0.0004 of the circle's below
    #expect(abs(native.values.reduce(0, +) - area) < 0.1)
    #expect(native.bounds == PixelRect(x: 1500, y: 28, width: 24, height: 24))
    let scaledMode = try coverageRaster(Self.profile, mode: DisplayMode(width: 1512, height: 982))
    #expect(abs(scaledMode.values.reduce(0, +) - area / 4) < 0.1)
    let rows = try rowSpans(Self.profile).rows
    #expect(rows.count == 24 && rows.allSatisfy { $0.left < $0.right && $0.rowCoverage > 0 && $0.rowCoverage <= 1 })
  }
}
