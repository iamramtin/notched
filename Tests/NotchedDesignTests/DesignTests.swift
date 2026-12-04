import Foundation
import NotchedCore
import NotchedDesign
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

@Suite struct HoleClearanceTests {
  private func sides(_ c: NotchContour, clearance: Double) throws -> [ClearanceSide: FreeRectangle] {
    Dictionary(uniqueKeysWithValues: try c.freeRectangles(clearance: clearance).map { ($0.side, $0) })
  }

  @Test func freeRegionsRingAHole() throws {
    let c = try Shapes.holeContour(Shapes.circleHole)
    #expect(c.isClosed && c.verticalExtent.lowerBound > 39.99 && c.verticalExtent.upperBound < 80.01)
    let by = try sides(c, clearance: 4)
    #expect(Set(by.keys) == Set(ClearanceSide.allCases))
    let xs = c.curve.map(\.x)
    let (x0, x1) = (xs.min()!, xs.max()!)
    let (y0, y1) = (c.verticalExtent.lowerBound, c.verticalExtent.upperBound)
    func expect(_ r: Rect<PanelPixels>, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ name: String) {
      #expect(
        abs(r.x - x) < 1e-9 && abs(r.y - y) < 1e-9 && abs(r.width - w) < 1e-9 && abs(r.height - h) < 1e-9,
        "\(name) \(r)")
    }
    expect(by[.above]!.rect, 0, 0, 3024, y0 - 4, "above")
    expect(by[.left]!.rect, 0, y0 - 4, x0 - 4, y1 - y0 + 8, "left")
    expect(by[.right]!.rect, x1 + 4, y0 - 4, 3024 - x1 - 4, y1 - y0 + 8, "right")
    expect(by[.below]!.rect, 0, y1 + 4, 3024, 1964 - y1 - 4, "below")
    // the circle of radius 20 at (1512, 60): the numbers the construction states, within the outline's chords
    #expect(abs(by[.above]!.rect.height - 36) < 5e-4 && abs(by[.left]!.rect.width - 1488) < 5e-4)
    #expect(abs(by[.right]!.rect.minX - 1536) < 5e-4 && abs(by[.below]!.rect.minY - 84) < 5e-4)
    // the rectangles meet along their seams
    #expect(abs(by[.above]!.rect.maxY - by[.left]!.rect.minY) < 1e-9)
    #expect(abs(by[.left]!.rect.maxY - by[.below]!.rect.minY) < 1e-9)
    #expect(abs(by[.right]!.rect.maxY - by[.below]!.rect.minY) < 1e-9)
    // each rectangle's edge facing the hole keeps the clearance and touches it
    func gap(_ points: [Point<PanelPixels>]) -> Double { points.map { c.distance(to: $0).distance }.min()! }
    let line = stride(from: 1000.0, through: 2000, by: 0.05)
    let band = stride(from: y0 - 4, through: y1 + 4, by: 0.05)
    let facing: [(String, [Point<PanelPixels>])] = [
      ("above", line.map { Point(x: $0, y: by[.above]!.rect.maxY) }),
      ("below", line.map { Point(x: $0, y: by[.below]!.rect.minY) }),
      ("left", band.map { Point(x: by[.left]!.rect.maxX, y: $0) }),
      ("right", band.map { Point(x: by[.right]!.rect.minX, y: $0) }),
    ]
    for (name, points) in facing { #expect(gap(points) > 4 - 1e-9 && gap(points) < 4 + 1e-3, "\(name)") }
  }

  @Test func aboveOnlyWhenRoom() throws {
    let high = try Shapes.holeContour(Shapes.highHole)
    let by = try sides(high, clearance: 4)
    #expect(by[.above] == nil)
    let left = try #require(by[.left])
    #expect(left.rect.minY == 0 && left.derivation.parameters["bandTop"] == nil)
    let near = try #require(try sides(high, clearance: 1)[.above])
    #expect(abs(near.rect.height - (high.verticalExtent.lowerBound - 1)) < 1e-9)
  }

  @Test func noAboveOnTopEdge() throws {
    for (name, points) in Shapes.all {
      let rects = try Shapes.contour(points).freeRectangles(clearance: 4)
      #expect(rects.map(\.side) == [.left, .right, .below], "\(name)")
    }
  }

  @Test func holeDerivationNamesBand() throws {
    let hole = try sides(try Shapes.holeContour(Shapes.circleHole), clearance: 4)
    let left = try #require(hole[.left])
    guard case .number(let top)? = left.derivation.parameters["bandTop"],
      case .number(let height)? = left.derivation.parameters["bandBottom"]
    else {
      Issue.record("no band in \(left.derivation.parameters)")
      return
    }
    #expect(abs(top - left.rect.minY) < 1e-9 && abs(height - left.rect.maxY) < 1e-9)
    #expect(
      hole[.below]!.derivation.parameters["bandTop"] == nil && hole[.above]!.derivation.parameters["bandBottom"] == nil)
    #expect(left.derivation.parameters["bandHeight"] == nil)
    let notch = try Shapes.contour(Shapes.shouldered).freeRectangle(.left, clearance: 4)!
    #expect(notch.derivation.parameters["bandTop"] == nil)
  }

  @Test func aHoleDerivationReplaysThroughItsBand() throws {
    let hole = try Shapes.holeContour(Shapes.circleHole)
    for side in [ClearanceSide.left, .right] {
      for band in [nil, 55.0...65.0, 0.0...70.0] {
        let found =
          if let band { try hole.freeRectangle(side, clearance: 4, band: band) } else {
            try hole.freeRectangle(side, clearance: 4)
          }
        let first = try #require(found)
        let p = first.derivation.parameters
        guard case .number(let bottom)? = p["bandBottom"] else {
          Issue.record("no bandBottom in \(p)")
          continue
        }
        var top = 0.0
        if case .number(let t)? = p["bandTop"] { top = t }
        let replay = try #require(try hole.freeRectangle(side, clearance: 4, band: top...bottom))
        #expect(replay.rect == first.rect && p["bandHeight"] == nil, "\(side) \(String(describing: band))")
      }
    }
    // a notch's default record keeps bandHeight and has no bottom key
    let notch = try #require(try Shapes.contour(Shapes.shouldered).freeRectangle(.right, clearance: 4))
    #expect(notch.derivation.parameters["bandHeight"] != nil && notch.derivation.parameters["bandBottom"] == nil)
  }

  @Test func sidesThatTheBandMissesAreNil() throws {
    let hole = try Shapes.holeContour(Shapes.circleHole)
    // the hole spans y 40 to 80; grown by 4 it spans 36 to 84
    for band in [100.0...120.0, 0.0...30.0, 90.0...200.0, 0.0...35.9] {
      for side in [ClearanceSide.left, .right] {
        #expect(try hole.freeRectangle(side, clearance: 4, band: band) == nil, "\(side) \(band)")
      }
    }
    #expect(try hole.freeRectangle(.left, clearance: 4, bandHeight: 30) == nil)
    #expect(try hole.freeRectangle(.right, clearance: 4, bandHeight: 30) == nil)
    // a band that reaches the grown hole still has room, and never overlaps the other side
    for band in [0.0...37.0, 83.0...200.0, 55.0...65.0] {
      let left = try #require(try hole.freeRectangle(.left, clearance: 4, band: band))
      let right = try #require(try hole.freeRectangle(.right, clearance: 4, band: band))
      #expect(left.rect.maxX <= right.rect.minX, "\(band)")
    }
    // the rectangles that remain when a band misses are the ones the other sides report
    let rects = try hole.freeRectangles(clearance: 4, bandHeight: 30)
    #expect(rects.map(\.side) == [.below, .above])
  }

  @Test func aBandStatesTheSameRectangleAsItsHeight() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    let a = try #require(try c.freeRectangle(.left, clearance: 2, bandHeight: 48))
    let b = try #require(try c.freeRectangle(.left, clearance: 2, band: 0...48))
    #expect(a.rect == b.rect)
    let hole = try Shapes.holeContour(Shapes.circleHole)
    let narrow = try #require(try hole.freeRectangle(.left, clearance: 4, band: 55...65))
    let wide = try #require(try hole.freeRectangle(.left, clearance: 4))
    #expect(narrow.rect.height == 10 && narrow.rect.width >= wide.rect.width - 1e-9)
  }

  @Test func aBadBandIsAUsageErrorNotATrap() throws {
    let c = try Shapes.holeContour(Shapes.circleHole)
    for height in [-5.0, 0, 5000, .nan] {
      #expect(throws: NotchedError.self) { try c.freeRectangle(.left, clearance: 4, bandHeight: height) }
    }
    #expect(throws: NotchedError.self) { try c.freeRectangle(.left, clearance: 4, band: 10...5000) }
    #expect(throws: NotchedError.self) { try c.freeRectangle(.left, clearance: 4, band: 30...30) }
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

@Suite struct HoleFitTests {
  private func stadium(_ fit: HoleModelFit) throws -> (c: Point<PanelPixels>, l: Double, r: Double, angle: Double) {
    guard case .stadium(let c, let l, let r, let angle) = fit.model else {
      Issue.record("not a stadium: \(fit.model)")
      throw NotchedError(.profile, "not a stadium")
    }
    return (c, l, r, angle)
  }

  @Test func circleRecovered() throws {
    let fit = try Shapes.holeContour(Shapes.circleHole).fitHole(.circle)
    guard case .circle(let c, let r) = fit.model else {
      Issue.record("not a circle: \(fit.model)")
      return
    }
    #expect(abs(c.x - 1512) < 0.01 && abs(c.y - 60) < 0.01 && abs(r - 20) < 0.01, "\(fit.model)")
    #expect(fit.maxDeviation <= 0.01 && fit.rms <= 0.01, "\(fit.maxDeviation) \(fit.rms)")
    #expect(fit.kind == .circle && fit.status == .seed && fit.derivation.operation == "fit-circle/1")
  }

  @Test func stadiumRecovered() throws {
    let fit = try Shapes.holeContour(Shapes.stadiumHole).fitHole(.stadium)
    let m = try stadium(fit)
    #expect(abs(m.c.x - 1512) < 0.01 && abs(m.c.y - 70) < 0.01, "\(fit.model)")
    #expect(abs(m.l - 50) < 0.01 && abs(m.r - 18) < 0.01 && abs(m.angle) < 1e-4, "\(fit.model)")
    #expect(fit.maxDeviation <= 0.01 && fit.derivation.operation == "fit-stadium/1")
  }

  @Test func tiltedStadiumRecovered() throws {
    let fit = try Shapes.holeContour(Shapes.tiltedStadium).fitHole(.stadium)
    let m = try stadium(fit)
    #expect(abs(m.c.x - 1512) < 0.01 && abs(m.c.y - 70) < 0.01, "\(fit.model)")
    #expect(abs(m.l - 50) < 0.01 && abs(m.r - 18) < 0.01 && abs(m.angle - 0.3) < 1e-4, "\(fit.model)")
    #expect(fit.maxDeviation <= 0.01)
  }

  @Test(arguments: [Double.pi / 2, -Double.pi / 2, 2.0, -2.5])
  func aTurnedStadiumReportsTheAngleInAHalfTurn(_ angle: Double) throws {
    let model = HoleModel.stadium(centre: Point(x: 1512, y: 90), halfLength: 40, radius: 15, angle: angle)
    let fit = try Shapes.holeContour(try model.outline(step: 0.2)).fitHole(.stadium)
    let m = try stadium(fit)
    #expect(m.angle > -Double.pi / 2 && m.angle <= Double.pi / 2, "\(fit.model)")
    // the same shape: the angle differs from the one built by a whole number of half turns
    let turns = (m.angle - angle) / Double.pi
    #expect(abs(turns - turns.rounded()) < 1e-4, "\(fit.model)")
  }

  @Test func noisyCircleWithinNoise() throws {
    let fit = try Shapes.holeContour(Shapes.noisyCircle).fitHole(.circle)
    guard case .circle(let c, let r) = fit.model else {
      Issue.record("not a circle: \(fit.model)")
      return
    }
    #expect(abs(c.x - 1512) < 0.05 && abs(c.y - 60) < 0.05 && abs(r - 20) < 0.05, "\(fit.model)")
    #expect(fit.maxDeviation <= 0.2 && fit.rms > 0.01 && fit.rms < 0.1, "\(fit.maxDeviation) \(fit.rms)")
  }

  @Test func noisyStadiumWithinNoise() throws {
    let fit = try Shapes.holeContour(Shapes.noisyStadium).fitHole(.stadium)
    let m = try stadium(fit)
    #expect(abs(m.c.x - 1512) < 0.05 && abs(m.c.y - 70) < 0.05, "\(fit.model)")
    #expect(abs(m.l - 50) < 0.05 && abs(m.r - 18) < 0.05 && abs(m.angle - 0.3) < 1e-3, "\(fit.model)")
    #expect(fit.maxDeviation <= 0.2)
  }

  @Test func aCircleFitsAsAStadiumWithNoStraightPart() throws {
    let fit = try Shapes.holeContour(Shapes.circleHole).fitHole(.stadium)
    guard case .circle(let c, let r) = fit.model else {
      Issue.record("not a circle: \(fit.model)")
      return
    }
    #expect(fit.kind == .stadium && abs(c.x - 1512) < 0.01 && abs(c.y - 60) < 0.01 && abs(r - 20) < 0.01)
  }

  @Test func theKindsDiffer() throws {
    let c = try Shapes.holeContour(Shapes.stadiumHole)
    #expect(try c.fitHole(.circle).maxDeviation > 10)
    #expect(try c.fitHole(.stadium).maxDeviation < 0.01)
  }

  @Test func holeFitNeedsClosedContour() throws {
    let c = try Shapes.contour(Shapes.shouldered)
    for kind in HoleModelFit.Kind.allCases {
      do {
        _ = try c.fitHole(kind)
        Issue.record("fitHole(\(kind)) did not throw on a top-edge contour")
      } catch let e as NotchedError {
        #expect(
          e == NotchedError(.profile, "a hole model needs a closed contour that does not meet the top edge"), "\(e)")
      }
    }
  }

  @Test func notchModelNeedsTopEdge() throws {
    let c = try Shapes.holeContour(Shapes.circleHole)
    for kind in ModelFit.Kind.allCases {
      do {
        _ = try c.fitModel(kind)
        Issue.record("fitModel(\(kind)) did not throw on a hole")
      } catch let e as NotchedError {
        #expect(e == NotchedError(.profile, "the model needs a contour that meets the top edge"), "\(e)")
      }
    }
  }

  @Test func aFittedRadiusStaysAtHalfAPixelOrMore() throws {
    // a circle of radius 0.4 is not a hole: the search keeps the radius at 0.5 or more, and the misfit shows
    let tiny = try HoleModel.circle(centre: Point(x: 1512, y: 60), radius: 0.4).outline(step: 0.2)
    let c = try Shapes.holeContour(tiny)
    for kind in HoleModelFit.Kind.allCases {
      let fit = try c.fitHole(kind)
      #expect(fit.model.radius >= 0.5 && fit.rms > 0.05, "\(kind): \(fit.model) rms \(fit.rms)")
    }
  }

  @Test func holeFitsRepeatToTheSameBits() throws {
    let c = try Shapes.holeContour(Shapes.noisyStadium)
    #expect(try c.fitHole(.stadium).model == c.fitHole(.stadium).model)
  }
}
