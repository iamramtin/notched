import Foundation
import NotchAtlasCore
import NotchAtlasDesign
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
}
