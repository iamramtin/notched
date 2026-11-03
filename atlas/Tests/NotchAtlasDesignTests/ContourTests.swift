import Foundation
import NotchAtlasCore
import NotchAtlasDesign
import Testing

@Suite struct ContourTests {
  static let fullNames = [
    "right-shoulder", "right-side", "right-corner", "bottom", "left-corner", "left-side", "left-shoulder",
  ]

  @Test(arguments: ["shouldered", "asymmetric", "noisy"])
  func segmentsFoundFromCurvature(_ name: String) throws {
    let c = try Shapes.contour(Shapes.all.first { $0.0 == name }!.1)
    #expect(c.segments.map(\.name) == Self.fullNames)
  }

  @Test func rowTracedSeedHasNoShoulders() throws {
    let c = try Shapes.contour(Shapes.rows)
    #expect(c.segments.map(\.name) == ["right-side", "right-corner", "bottom", "left-corner", "left-side"])
  }

  @Test func curvatureMatchesTheRadii() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    let byName = Dictionary(uniqueKeysWithValues: c.segments.map { ($0.name, $0) })
    for name in ["left-corner", "right-corner"] {
      let s = byName[name]!
      let mid = c.curvature(at: (s.range.lowerBound + s.range.upperBound) / 2)
      #expect(abs(mid - 1.0 / 20) < 0.002, "\(name) \(mid)")
    }
    for name in ["left-shoulder", "right-shoulder"] {
      let s = byName[name]!
      let mid = c.curvature(at: (s.range.lowerBound + s.range.upperBound) / 2)
      #expect(abs(mid + 1.0 / 8) < 0.01, "\(name) \(mid)")
    }
    for name in ["left-side", "right-side", "bottom"] {
      let s = byName[name]!
      #expect(abs(c.curvature(at: (s.range.lowerBound + s.range.upperBound) / 2)) < 1e-3, "\(name)")
    }
  }

  @Test func arcLengthTangentAndNormal() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    // two shoulder quarter circles of radius 8, two sides of 36, two corner quarter circles of radius 20, bottom 328
    let exact = 2 * (Double.pi * 8 / 2 + 36 + Double.pi * 20 / 2) + 328
    let measured = c.arcLength(from: 0, to: c.length)
    #expect(abs(measured - exact) < 0.1)
    let byName = Dictionary(uniqueKeysWithValues: c.segments.map { ($0.name, $0) })
    func mid(_ n: String) -> Double { (byName[n]!.range.lowerBound + byName[n]!.range.upperBound) / 2 }
    #expect(abs(c.normal(at: mid("right-side")).dx - 1) < 1e-6)
    #expect(abs(c.normal(at: mid("left-side")).dx + 1) < 1e-6)
    #expect(abs(c.normal(at: mid("bottom")).dy - 1) < 1e-6)
    #expect(abs(c.tangent(at: mid("bottom")).dx + 1) < 1e-6)
    #expect(abs(c.point(at: mid("bottom")).y - 64) < 1e-3)
  }

  @Test func residualIsReported() throws {
    let clean = try Shapes.contour(Shapes.shouldered)
    let noisy = try Shapes.contour(Shapes.noisy)
    // the largest residual sits where curvature jumps, at a radius's ends
    #expect(clean.residual.rms < 0.01 && clean.residual.max < 0.15)
    #expect(noisy.residual.rms > 0.03 && noisy.residual.rms < 0.07)
  }

  @Test func unsealedProfileIsRefused() throws {
    var p = try Shapes.profile(Shapes.shouldered)
    p.contour[10].x += 0.5
    #expect(throws: AtlasError.self) { try NotchContour(profile: p) }
  }
}
