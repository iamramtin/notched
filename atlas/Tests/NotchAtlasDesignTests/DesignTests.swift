import Foundation
import NotchAtlasCore
import NotchAtlasDesign
import Testing

@Suite struct ClearanceTests {
  @Test func distanceMatchesBruteForce() throws {
    let c = try Shapes.contour(Shapes.asymmetric)
    var rng = SplitMix64(seed: 3)
    for _ in 0..<500 {
      let p = Point<PanelPixels>(
        x: 1280 + 460 * Double(rng.next() % 10_000) / 10_000, y: 120 * Double(rng.next() % 10_000) / 10_000)
      var best = Double.infinity
      let r = c.region
      for i in r.indices {
        let a = r[i]
        let b = r[(i + 1) % r.count]
        let dx = b.x - a.x
        let dy = b.y - a.y
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy)))
        best = min(best, hypot(a.x + t * dx - p.x, a.y + t * dy - p.y))
      }
      let inside = winding(p, [r]) != 0
      let got = c.distance(to: p)
      #expect(abs(abs(got.distance) - best) < 1e-9)
      #expect((got.distance < 0) == inside || best < 1e-9)
    }
  }

  @Test func freeRectanglesBesideAndBelow() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    let rects = try c.freeRectangles(clearance: 4)
    let bySide = Dictionary(uniqueKeysWithValues: rects.map { ($0.side, $0.rect) })
    // the shoulders reach 8 px past the sides at the top edge, where the contour's top run ends
    let top = try #require(c.topEdge)
    #expect(abs(top.lowerBound - (1328 - 8)) < 0.02 && abs(top.upperBound - (1696 + 8)) < 0.02)
    #expect(abs(bySide[.left]!.maxX - (top.lowerBound - 4)) < 1e-9)
    #expect(abs(bySide[.right]!.minX - (top.upperBound + 4)) < 1e-9)
    #expect(abs(bySide[.below]!.minY - 68) < 1e-9)
    #expect(bySide[.left]!.height == 64)
    // the rectangle's edge facing the cut-out keeps the clearance and touches it
    for side in [ClearanceSide.left, .right] {
      let r = bySide[side]!
      let x = side == .left ? r.maxX : r.minX
      let gaps = stride(from: 0.0, through: r.maxY, by: 0.05).map { c.distance(to: Point(x: x, y: $0)).distance }
      #expect(gaps.min()! > 4 - 1e-9 && gaps.min()! < 4 + 1e-3, "\(side)")
    }
  }

  @Test func freeRectangleBesideTheCornersOnly() throws {
    // a band below the shoulders: the corners' curve sets the limit, not the sides
    let c = try Shapes.contour(Shapes.shouldered)
    let r = try #require(try c.freeRectangle(.left, clearance: 2, bandHeight: 64))
    let gaps = stride(from: 0.0, through: 64, by: 0.01).map { c.distance(to: Point(x: r.rect.maxX, y: $0)).distance }
    #expect(abs(gaps.min()! - 2) < 1e-4)
  }
}

@Suite struct ShapeTests {
  @Test func ringAreaIsTheDifferenceOfItsOffsets() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    let ring = try c.ring(inner: 2, outer: 6)
    let a = try c.offset(6)
    let b = try c.offset(2)
    #expect(abs(area(ring.loops) - (area(a.loops) - area(b.loops))) < 1e-6)
    #expect(ring.loops.count == 2)
  }

  @Test func offsetAreaFollowsSteinerAlongTheSides() throws {
    // growing by r adds about r times the outline below the top edge, plus the corners' share of a disc
    let c = try Shapes.contour(Shapes.rows)
    let base = area(try c.offset(0).loops)
    let grown = area(try c.offset(1).loops)
    let perimeter = c.arcLength(from: 0, to: c.length)
    #expect(abs((grown - base) - perimeter) < 0.02 * perimeter)
  }

  @Test func smoothUnionBridgesOnlyWhenBlended() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    let disc = Disc(centre: Point(x: 1512, y: 78), radius: 10)
    let plain = try c.smoothUnion(with: disc, radius: 0)
    let blended = try c.smoothUnion(with: disc, radius: 12)
    #expect(plain.loops.count == 2)
    #expect(blended.loops.count == 1)
    #expect(area(blended.loops) > area(plain.loops))
    #expect(plain.maxDeviation < 0.01 && blended.maxDeviation < 0.01)
    let notchArea = area(try c.offset(0).loops)
    #expect(abs(area(plain.loops) - notchArea - Double.pi * 100) < 0.5)
  }

  @Test func smoothUnionEqualsUnionAwayFromTheSeam() throws {
    let blob = RoundedRectangle(rect: Rect(x: 1450, y: 50, width: 124, height: 40), radius: 12)
    let c = try Shapes.contour(Shapes.shouldered)
    let u = SmoothUnion(c.field, blob, radius: 8)
    for p in [Point<PanelPixels>(x: 1340, y: 30), Point(x: 1512, y: 120), Point(x: 1300, y: 10)] {
      #expect(abs(u.value(at: p) - min(c.field.value(at: p), blob.value(at: p))) < 1e-12)
    }
  }

  @Test func morphFamilyAlignsAnchors() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    let loops = try [0.0, 8, 32].map { try c.offset($0).loops[0] }
    let family = try MorphFamily(loops, count: 2000)
    #expect(family.shapes.allSatisfy { $0.count == 2000 })
    // straight up and straight down: the middles of the top edge and of the bottom
    for s in family.shapes {
      #expect(abs(s[family.anchorIndices[0]].x - 1512) < 0.01)
      #expect(abs(s[family.anchorIndices[4]].x - 1512) < 0.01)
    }
    #expect(family.shape(at: 0) == family.shapes[0])
    #expect(family.shape(at: 2) == family.shapes[2])
    let half = family.shape(at: 0.5)
    #expect(abs(half[family.anchorIndices[4]].y - 68) < 1e-9)
    #expect(family.maxDeviation < 0.5)
    let finer = try MorphFamily(loops, count: 8000)
    #expect(finer.maxDeviation < family.maxDeviation)
  }

  @Test func everyResultCarriesItsProfile() throws {
    for status in [ProfileStatus.seed, .measured] {
      let p = try Shapes.profile(Shapes.shouldered, status: status)
      let c = try NotchContour(profile: p)
      let d: [Derivation] = [
        try c.offset(4).derivation, try c.offset(4, method: .distanceField).derivation,
        try c.ring(inner: 1, outer: 3).derivation,
        try c.smoothUnion(with: Disc(centre: Point(x: 1512, y: 70), radius: 5), radius: 4).derivation,
        try c.freeRectangle(.left, clearance: 2)!.derivation, try c.fitModel(.twoRadius).derivation,
        try c.fitBezier().derivation,
      ]
      #expect(d.allSatisfy { $0.matches(p) })
      #expect(try c.offset(4).status == status)
      #expect(try c.fitBezier().status == status)
    }
  }
}

@Suite struct FitTests {
  @Test func superellipseRecoversItsModel() throws {
    let truth = NotchModel(left: 1328, right: 1696, depth: 64, cornerRadius: 22, exponent: 3, shoulderRadius: 6)
    let c = try Shapes.contour(truth.outline)
    let fit = try c.fitModel(.superellipse)
    #expect(abs(fit.model.left - 1328) < 0.02 && abs(fit.model.right - 1696) < 0.02)
    #expect(abs(fit.model.depth - 64) < 0.02)
    #expect(abs(fit.model.cornerRadius - 22) < 0.1)
    #expect(abs(fit.model.exponent - 3) < 0.05)
    #expect(abs(fit.model.shoulderRadius - 6) < 0.1)
    #expect(fit.maxDeviation < 0.02)
  }

  @Test func twoRadiusFitsCircularCornersAndReportsItsMisfit() throws {
    let good = try Shapes.contour(Shapes.shouldered).fitModel(.twoRadius)
    #expect(abs(good.model.cornerRadius - 20) < 0.1 && abs(good.model.shoulderRadius - 8) < 0.1)
    #expect(good.maxDeviation < 0.02)
    // a superellipse corner is not two circles: the fit says how far off it is
    let poor = try Shapes.contour(Shapes.asymmetric).fitModel(.twoRadius)
    #expect(poor.maxDeviation > 0.3)
  }

  @Test(arguments: ["shouldered", "asymmetric", "rows", "noisy"])
  func bezierStaysWithinTolerance(_ name: String) throws {
    let c = try Shapes.contour(Shapes.all.first { $0.0 == name }!.1)
    let fit = try c.fitBezier(tolerance: 0.05)
    #expect(fit.maxDeviation <= 0.06)
    // the curves join end to end
    for (a, b) in zip(fit.curves, fit.curves.dropFirst()) { #expect(a.p3 == b.p0) }
  }
}
