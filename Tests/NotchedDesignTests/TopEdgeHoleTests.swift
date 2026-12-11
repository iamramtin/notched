// A hole on the panel's top edge (an island-style stadium, cut-out kind `hole`, attachment `top-edge`) through the
// design operations: offsets, rings, free rectangles, and fits.
import Foundation
import NotchedCore
import NotchedDesign
import Testing

@Suite struct TopEdgeHoleTests {
  private func island() throws -> NotchContour { try Shapes.islandContour(Shapes.islandHole) }

  @Test func theContourMeetsTheTopEdgeAlongItsStraightSide() throws {
    let c = try island()
    let top = try #require(c.topEdge)
    #expect(abs(top.lowerBound - 1462) < 0.3 && abs(top.upperBound - 1562) < 0.3)
    #expect(c.verticalExtent.lowerBound == 0 && abs(c.verticalExtent.upperBound - 36) < 1e-6)
    #expect(abs(c.depth - 36) < 1e-6)
  }

  /// Outward offsets of the stadium lie at the offset from the exact stadium, off the panel's edge, and the polygon and
  /// distance-field methods agree.
  @Test(arguments: [0.0, 2, 8, 24]) func offsetsLieAtTheDistanceFromTheStadium(_ d: Double) throws {
    let c = try island()
    let poly = try c.offset(d, method: .polygon)
    let field = try c.offset(d, method: .distanceField)
    #expect(poly.loops.count == 1 && field.loops.count == 1)
    #expect(hausdorff(poly.loops, field.loops) <= 0.05)
    for p in poly.loops.flatMap({ $0 }) where p.y > 0.01 && p.y < 36 {
      #expect(abs(Shapes.islandModel.distance(to: p) - d) < 0.01, "\(p) at \(d)")
    }
    // clipped to the panel
    #expect(poly.loops.flatMap { $0 }.allSatisfy { $0.y >= 0 })
  }

  /// The inscribed radius is 18: an inward offset at or past it is refused, as it is for a hole inside the panel.
  @Test func anInwardOffsetPastTheRadiusIsRefused() throws {
    let c = try island()
    for d in [-18.0, -18.001, -30] { #expect(throws: NotchedError.self) { try c.offset(d) } }
    #expect(!(try c.offset(-17.5).loops.isEmpty))
  }

  @Test func inwardOffsetsShrinkTheStadiumOnEverySide() throws {
    let c = try island()
    for d in [-8.0, -4, -1] {
      let shape = try c.offset(d)
      #expect(!shape.loops.isEmpty && area(shape.loops) > 0, "\(d)")
      for p in shape.loops.flatMap({ $0 }) {
        #expect(abs(Shapes.islandModel.distance(to: p) - d) < 0.01, "\(p) at \(d)")
      }
    }
    let ring = try c.ring(inner: 4, outer: 12)
    #expect(abs(area(ring.loops) - (area(try c.offset(12).loops) - area(try c.offset(4).loops))) < 0.5)
  }

  @Test func freeRectanglesAreLeftRightAndBelow() throws {
    let rects = Dictionary(uniqueKeysWithValues: try island().freeRectangles(clearance: 4).map { ($0.side, $0.rect) })
    #expect(Set(rects.keys) == [.left, .right, .below])
    let left = try #require(rects[.left])
    let right = try #require(rects[.right])
    let below = try #require(rects[.below])
    // the stadium spans x 1444 to 1580 and y 0 to 36
    #expect(abs(left.maxX - 1440) < 0.01 && left.minY == 0 && abs(left.height - 36) < 0.01)
    #expect(abs(right.minX - 1584) < 0.01 && right.maxX == 3024)
    #expect(abs(below.minY - 40) < 0.01 && below.width == 3024)
  }

  @Test func fitsRecoverTheStadium() throws {
    let c = try island()
    let fit = try c.fitHole(.stadium)
    guard case .stadium(let centre, let l, let r, let angle) = fit.model else {
      Issue.record("not a stadium: \(fit.model)")
      return
    }
    #expect(abs(centre.x - 1512) < 0.01 && abs(centre.y - 18) < 0.01 && abs(l - 50) < 0.01 && abs(r - 18) < 0.01)
    #expect(abs(angle) < 0.001 && fit.maxDeviation < 0.01)
    // a circle cannot describe it, and says so
    #expect(try c.fitHole(.circle).maxDeviation > 10)
    #expect(try c.fitBezier().maxDeviation < 0.1)
  }

  @Test func theNotchModelsRefuseAHoleOnTheTopEdge() throws {
    let c = try island()
    for kind in ModelFit.Kind.allCases {
      #expect(throws: NotchedError.self) { try c.fitModel(kind) }
    }
  }

  @Test func aNotchStillRefusesTheHoleModels() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    for kind in HoleModelFit.Kind.allCases { #expect(throws: NotchedError.self) { try c.fitHole(kind) } }
  }
}
