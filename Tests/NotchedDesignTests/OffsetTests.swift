import Foundation
import NotchedCore
import NotchedDesign
import Testing

@Suite struct OffsetTests {
  static let distances: [Double] = [-8, -6, -4, -2, -1, -0.5, 0, 0.5, 1, 2, 4, 8, 12, 16, 24, 32]

  @Test(arguments: Shapes.all.map(\.0))
  func polygonAndFieldAgree(_ name: String) throws {
    let c = try Shapes.contour(Shapes.all.first { $0.0 == name }!.1)
    let poly = try c.offsets(Self.distances, method: .polygon)
    // the jittered contour has detail finer than the default grid
    let field = try c.offsets(Self.distances, method: .distanceField, spacing: name == "noisy" ? 0.1 : 0.25)
    for (p, f) in zip(poly, field) {
      let gap = hausdorff(p.loops, f.loops)
      #expect(p.loops.count == f.loops.count, "\(name) \(p.distance)")
      #expect(gap <= 0.05, "\(name) \(p.distance): \(gap)")
      #expect(p.maxDeviation <= 0.002, "\(name) \(p.distance)")
    }
  }

  /// A circle of radius 20 and a stadium of radius 18: the inscribed radius is the offset the contour cannot take.
  @Test(arguments: [("circle", Shapes.circleHole, 20.0), ("stadium", Shapes.stadiumHole, 18.0)])
  func aHoleRefusesAnInwardOffsetAtOrPastItsRadius(_ name: String, _ points: [Point<PanelPixels>], _ radius: Double)
    throws
  {
    let c = try Shapes.holeContour(points)
    for method in OffsetMethod.allCases {
      for d in [-radius, -radius - 0.001, -radius - 5, -500] {
        do {
          _ = try c.offset(d, method: method)
          Issue.record("\(name) \(method) \(d): no error")
        } catch let e as NotchedError {
          #expect(e.code == .usage && e.message.contains("offset \(d)") && e.message.contains(c.profile.id))
        }
      }
      // just under the radius: a small loop, region on the left, nothing turned inside out
      let shape = try c.offset(-radius + 0.5, method: method)
      #expect(!shape.loops.isEmpty && area(shape.loops) > 0, "\(name) \(method)")
    }
    // the refusal covers every entry that takes offsets
    #expect(throws: NotchedError.self) { try c.offsets([-1, -radius - 1]) }
    #expect(throws: NotchedError.self) { try c.ring(inner: -radius - 1, outer: 2) }
    // outward and zero offsets are untouched
    for d in [0.0, 4, 30] { #expect(!(try c.offset(d).loops.isEmpty)) }
  }

  @Test func aTopEdgeContourKeepsItsInwardOffsets() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    for d in [-8.0, -4, -1] { #expect(!(try c.offset(d).loops.isEmpty), "\(d)") }
  }
}
