import Foundation
import NotchedCore
import NotchedDesign
import Testing

private func point(_ x: Double, _ y: Double) -> Point<PanelPixels> { Point(x: x, y: y) }

private let holes: [HoleModel] = [
  .circle(centre: point(1512, 40), radius: 1),
  .circle(centre: point(1512, 40), radius: 12),
  .circle(centre: point(300.5, 90), radius: 40),
  .stadium(centre: point(1512, 40), halfLength: 5, radius: 1, angle: 0),
  .stadium(centre: point(1512, 40), halfLength: 10, radius: 4, angle: 0),
  .stadium(centre: point(1512, 40), halfLength: 30, radius: 12, angle: .pi / 2),
  .stadium(centre: point(700, 200), halfLength: 25, radius: 6, angle: .pi / 6),
  .stadium(centre: point(900, 120), halfLength: 7.37, radius: 3, angle: 0),
]

/// Whether `p` is inside the closed polygon, by the even-odd rule.
private func inside(_ p: Point<PanelPixels>, _ polygon: [Point<PanelPixels>]) -> Bool {
  var crossings = 0
  for i in polygon.indices {
    let a = polygon[i]
    let b = polygon[(i + 1) % polygon.count]
    guard (a.y > p.y) != (b.y > p.y) else { continue }
    if p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) { crossings += 1 }
  }
  return crossings % 2 == 1
}

private func perimeter(_ polygon: [Point<PanelPixels>]) -> Double {
  polygon.indices.reduce(0) { $0 + polygon[$1].distance(to: polygon[($1 + 1) % polygon.count]) }
}

@Suite struct HoleModelTests {
  @Test(arguments: holes) func everyVertexAndEveryChordLiesOnTheShape(_ hole: HoleModel) throws {
    let outline = try hole.outline()
    for (i, a) in outline.enumerated() {
      let b = outline[(i + 1) % outline.count]
      #expect(abs(hole.distance(to: a)) < 1e-9, "vertex \(i)")
      // a chord is farthest from the shape at its middle
      let middle = point((a.x + b.x) / 2, (a.y + b.y) / 2)
      #expect(abs(hole.distance(to: middle)) <= 0.002, "chord \(i) is \(abs(hole.distance(to: middle))) off")
    }
  }

  @Test(arguments: holes) func closedClockwiseAndFinelySpaced(_ hole: HoleModel) throws {
    let outline = try hole.outline()
    for (i, a) in outline.enumerated() {
      let gap = a.distance(to: outline[(i + 1) % outline.count])
      #expect(gap > 0 && gap <= 0.2 + 1e-9, "vertices \(i) and \(i + 1) are \(gap) apart")
    }
    #expect(Set(outline).count == outline.count, "no vertex twice")
    #expect(signedArea(outline) > 0)
    let error = abs(signedArea(outline) - hole.area)
    #expect(error <= 0.05 + 0.002 * perimeter(outline), "area \(signedArea(outline)) against \(hole.area)")
  }

  @Test func theStartsAreTheDocumentedOnes() throws {
    let circle = try HoleModel.circle(centre: point(100, 50), radius: 10).outline()
    #expect(abs(circle[0].x - 100) < 1e-9 && abs(circle[0].y - 40) < 1e-9)
    // one step clockwise from the top moves right and down
    #expect(circle[1].x > circle[0].x && circle[1].y > circle[0].y)
    let wide = try HoleModel.stadium(centre: point(100, 50), halfLength: 20, radius: 6, angle: 0).outline()
    #expect(abs(wide[0].x - 80) < 1e-9 && abs(wide[0].y - 44) < 1e-9)
    #expect(wide[1].x > wide[0].x && abs(wide[1].y - 44) < 1e-9, "the upper side runs left to right")
    let tall = try HoleModel.stadium(centre: point(100, 50), halfLength: 20, radius: 6, angle: .pi / 2).outline()
    #expect(abs(tall[0].x - 106) < 1e-9 && abs(tall[0].y - 30) < 1e-9)
    #expect(tall[1].y > tall[0].y, "the right side runs downwards")
  }

  @Test(arguments: holes) func containsAgreesWithThePolygon(_ hole: HoleModel) throws {
    let outline = try hole.outline(step: 0.1)
    let box = hole.bounds
    var checked = 0
    for x in stride(from: box.minX - 2, through: box.maxX + 2, by: 0.25) {
      for y in stride(from: box.minY - 2, through: box.maxY + 2, by: 0.25) {
        let p = point(x, y)
        if abs(hole.distance(to: p)) < 0.01 { continue }
        checked += 1
        #expect(hole.contains(p) == inside(p, outline), "(\(x), \(y))")
      }
    }
    #expect(checked > 100)
  }

  @Test(arguments: holes) func boundsHoldTheOutline(_ hole: HoleModel) throws {
    let outline = try hole.outline()
    let box = hole.bounds
    #expect(outline.allSatisfy { $0.x >= box.minX - 1e-9 && $0.x <= box.maxX + 1e-9 })
    #expect(outline.allSatisfy { $0.y >= box.minY - 1e-9 && $0.y <= box.maxY + 1e-9 })
    // and touch it, to within the chord
    #expect(abs(outline.map(\.x).min()! - box.minX) < 0.05 && abs(outline.map(\.x).max()! - box.maxX) < 0.05)
    #expect(abs(outline.map(\.y).min()! - box.minY) < 0.05 && abs(outline.map(\.y).max()! - box.maxY) < 0.05)
  }

  @Test(arguments: [0.1, 0.2, 0.5]) func theStepBoundsTheSpacing(_ step: Double) throws {
    for hole in holes {
      let outline = try hole.outline(step: step)
      for (i, a) in outline.enumerated() {
        #expect(a.distance(to: outline[(i + 1) % outline.count]) <= step + 1e-9, "\(hole) at \(step)")
      }
    }
  }

  @Test func areaAndDistanceAreExact() {
    let circle = HoleModel.circle(centre: point(10, 10), radius: 3)
    #expect(abs(circle.area - 9 * Double.pi) < 1e-12)
    #expect(circle.distance(to: point(10, 10)) == -3 && abs(circle.distance(to: point(16, 10)) - 3) < 1e-12)
    let stadium = HoleModel.stadium(centre: point(0, 0), halfLength: 10, radius: 3, angle: 0)
    #expect(abs(stadium.area - (9 * Double.pi + 4 * 10 * 3)) < 1e-12)
    // beside the straight: the radius off; past the end: the distance to the end's centre
    #expect(abs(stadium.distance(to: point(4, 7)) - 4) < 1e-12)
    #expect(abs(stadium.distance(to: point(13, 4)) - 2) < 1e-12)
    #expect(stadium.contains(point(12.9, 0)) && !stadium.contains(point(13.1, 0)))
    let vertical = HoleModel.stadium(centre: point(0, 0), halfLength: 10, radius: 3, angle: .pi / 2)
    #expect(vertical.contains(point(0, 12.9)) && !vertical.contains(point(12.9, 0)))
  }

  @Test func invalidModelsAreRefusedByName() {
    let bad: [HoleModel] = [
      .circle(centre: point(0, 0), radius: 0), .circle(centre: point(0, 0), radius: -2),
      .circle(centre: point(.nan, 0), radius: 2), .circle(centre: point(0, 0), radius: .infinity),
      .stadium(centre: point(0, 0), halfLength: 0, radius: 2, angle: 0),
      .stadium(centre: point(0, 0), halfLength: 5, radius: 0, angle: 0),
      .stadium(centre: point(0, 0), halfLength: 5, radius: 2, angle: .nan),
    ]
    for hole in bad {
      #expect(throws: NotchedError.self) { try hole.outline() }
      #expect(throws: NotchedError.self) { try hole.validated() }
    }
    for step in [0.0, -0.1, .nan] {
      #expect(throws: NotchedError.self) { try HoleModel.circle(centre: point(0, 0), radius: 2).outline(step: step) }
    }
  }
}
