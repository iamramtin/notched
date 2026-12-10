import Foundation
import NotchFitCore
import NotchedCore
import Testing

private func point(_ x: Double, _ y: Double) -> Point<PanelPixels> { Point(x: x, y: y) }

/// A notch whose sides differ: edges 1300 and 1700 on a 3024 px panel (centre 1512), depth 64, a 12 × 12 corner and a
/// 4 px shoulder on the left, a 24 × 18 corner and a 9 px shoulder on the right.
private func lopsided(exponent: Double = 2) -> HandFit {
  var f = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: 188, depth: 64)
  f.split()
  f.setEdge(.left, x: 1300)
  f.toggleCircular()
  f.setCornerX(12, side: .left)
  f.setCornerY(12, side: .left)
  f.setCornerX(24, side: .right)
  f.setCornerY(18, side: .right)
  f.setShoulder(4, side: .left)
  f.setShoulder(9, side: .right)
  f.setExponent(exponent)
  return f
}

/// The area a notch with these corner and shoulder sizes encloses: the box, plus the flared shoulders, minus the lower
/// corners. A corner of squareness `e` leaves out `k(e)` of its box: 1 - pi/4 for a quarter ellipse.
private func analyticArea(_ f: HandFit) -> Double {
  let k = 1 - pow(tgamma(1 + 1 / f.exponent), 2) / tgamma(1 + 2 / f.exponent)
  var area = f.width * f.depth
  for side in [Side.left, .right] {
    let v = f.values(of: side)
    area += v.shoulder * v.shoulder * (1 - Double.pi / 4) - v.cornerX * v.cornerY * k
  }
  return area
}

/// What a housing of the notch's own outline hides: exact coverage per pixel over a window of the panel.
private struct LopsidedHousing {
  let bounds = PixelRect(x: 1280, y: 0, width: 460, height: 90)
  let coverage: [Double]
  init(_ truth: HandFit) {
    coverage = rasterize(truth.shape.contour(step: 0.05), bounds: bounds)
  }
  func covered(_ column: Int, _ row: Int) -> Double {
    guard column >= bounds.x, column < bounds.x + bounds.width, row >= 0, row < bounds.height else { return 0 }
    return coverage[row * bounds.width + (column - bounds.x)]
  }
  /// Dots the housing hides at least half of, within `columns`.
  func hiddenDots(_ fit: HandFit, columns: Range<Int> = 0..<3024) -> [PanelPixel] {
    fit.dots.filter { columns.contains($0.column) && covered($0.column, $0.row) >= 0.5 }
  }
  /// Pixels inside the fit that the housing mostly leaves lit, within `columns`.
  func slack(_ fit: HandFit, columns: Range<Int> = 1280..<1740) -> Int {
    var n = 0
    for row in 0..<90 {
      for column in columns where fit.shape.containsPixel(column: column, row: row) && covered(column, row) < 0.5 {
        n += 1
      }
    }
    return n
  }
}

@Suite struct SidesApartTests {
  @Test func equalSidesApartWriteMirroredBytes() throws {
    let mirrored = fit(corner: 20, shoulder: 8)
    var apart = mirrored
    apart.split()
    #expect(apart.sides == .apart && mirrored.sides == .mirrored)
    #expect(apart.shape.isMirrored)
    func bytes(_ f: HandFit) throws -> [UInt8] {
      try f.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x").fileBytes()
    }
    #expect(try bytes(apart) == bytes(mirrored))
    #expect(apart.dots == mirrored.dots)
    let window = PixelRect(x: 1300, y: 0, width: 424, height: 90)
    #expect(apart.raster(window: window, apronDistance: 48) == mirrored.raster(window: window, apronDistance: 48))
    let p = try apart.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x")
    #expect(p.measurements.first?.version == "0.1.0")
  }

  private func saved(_ f: HandFit) throws -> Profile {
    let bytes = try f.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x")
      .fileBytes()
    return try #require(try validateProfile(bytes: bytes).profile)
  }

  /// Saved apart, read back from the file's bytes, reopened: both sides, the depth, and the squareness are the saved
  /// ones, so a second save writes the same bytes.
  @Test(arguments: [2.0, 3.5, 6.0]) func anApartSeedReopensWithBothSidesAsSaved(_ exponent: Double) throws {
    let original = lopsided(exponent: exponent)
    let seed = try saved(original)
    let reopened = try #require(HandFit.start(from: seed))
    #expect(reopened.sides == .apart)
    #expect(reopened.values(of: .left) == original.values(of: .left))
    #expect(reopened.values(of: .right) == original.values(of: .right))
    #expect(reopened.depth == original.depth && reopened.exponent == original.exponent)
    #expect(reopened == original)
    #expect(try saved(reopened).fileBytes() == seed.fileBytes())
  }

  @Test func anApartSeedWithCircularCornersAndNoShoulderReopensAsSaved() throws {
    var f = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: 190, depth: 60)
    f.split()
    f.setEdge(.left, x: 1330)
    f.setCircularCorner(14, side: .left)
    f.setCircularCorner(22, side: .right)
    f.setShoulder(0, side: .left)
    f.setShoulder(0, side: .right)
    let reopened = try #require(HandFit.start(from: try saved(f)))
    #expect(reopened == f)
    #expect(reopened.circular)
  }

  /// A corner whose arc rounds onto the flat bottom and the straight side reads short of its radius: the true radius
  /// is still found, at 1 px and at 20 px on either axis, at the largest squareness.
  @Test(arguments: [(20.0, 1.0), (1.0, 20.0), (20.0, 2.0), (1.0, 12.0), (8.0, 1.0), (3.0, 1.0)])
  func anApartSeedWithASlimCornerReopensAsSaved(_ radii: (Double, Double)) throws {
    for side in [Side.right, .left] {
      var f = lopsided(exponent: 6)
      f.setCornerX(radii.0, side: side)
      f.setCornerY(radii.1, side: side)
      f.setExponent(6)
      let seed = try saved(f)
      let reopened = try #require(HandFit.start(from: seed), "\(radii) \(side)")
      #expect(reopened.values(of: .left) == f.values(of: .left), "\(radii) \(side)")
      #expect(reopened.values(of: .right) == f.values(of: .right), "\(radii) \(side)")
      #expect(reopened.exponent == 6)
      #expect(!HandFit.isUnreadableApart(seed))
    }
  }

  @Test func onlyASeedSavedApartThatCannotBeRebuiltIsUnreadable() throws {
    var seed = try syntheticSeed()
    #expect(!HandFit.isUnreadableApart(seed), "a mirrored seed is read as before")
    seed.measurements = [Measurement(method: .handFit, version: "0.2.0", date: "2026-11-07", contributor: "x")]
    #expect(HandFit.isUnreadableApart(seed))
    #expect(!HandFit.isUnreadableApart(try saved(lopsided())))
  }

  /// One reading of a seed gives the same fit and verdict as `start(from:)` and `isUnreadableApart` do apart.
  @Test func readingASeedOnceGivesItsFitAndWhetherItIsUnreadable() throws {
    let apartSeed = try saved(lopsided())
    let apart = HandFit.start(reading: apartSeed)
    #expect(apart.fit == HandFit.start(from: apartSeed) && apart.fit?.sides == .apart && !apart.unreadableApart)
    var unreadSeed = try syntheticSeed()
    unreadSeed.measurements = [Measurement(method: .handFit, version: "0.2.0", date: "2026-11-07", contributor: "x")]
    let unread = HandFit.start(reading: unreadSeed)
    #expect(unread.unreadableApart && HandFit.isUnreadableApart(unreadSeed))
    #expect(unread.fit == HandFit.start(from: unreadSeed))
    let plain0 = try syntheticSeed()
    let plain = HandFit.start(reading: plain0)
    #expect(plain.fit != nil && plain.fit == HandFit.start(from: plain0) && !plain.unreadableApart)
  }

  @Test func anApartSeedWithOneSquareCornerReopensAsSaved() throws {
    var f = lopsided()
    f.setCornerX(0, side: .left)
    f.setCornerY(0, side: .left)
    let reopened = try #require(HandFit.start(from: try saved(f)))
    #expect(reopened.values(of: .left) == f.values(of: .left) && reopened.values(of: .right) == f.values(of: .right))
    #expect(try saved(reopened).fileBytes() == saved(f).fileBytes())
  }

  /// A contour NotchFit did not draw is not rebuilt apart: the mirrored fit of the seed's model is what starts.
  @Test func aSeedNotchFitDidNotDrawStartsMirrored() throws {
    let f = try #require(HandFit.start(from: try syntheticSeed()))
    #expect(f.sides == .mirrored)
  }

  @Test(arguments: [2.0, 3.5]) func lopsidedContourIsValidAndExact(_ exponent: Double) {
    let f = lopsided(exponent: exponent)
    let contour = f.shape.contour()
    for (i, a) in contour.enumerated() {
      let gap = a.distance(to: contour[(i + 1) % contour.count])
      #expect(gap <= 0.25 && gap > 0, "vertices \(i) and \(i + 1) are \(gap) apart")
    }
    #expect(signedArea(contour) > 0)
    #expect(contour.first == Point(x: 1296, y: 0))
    #expect(contour.map(\.x).max() == 1709)
    #expect(contour.allSatisfy { $0.y >= 0 && $0.y <= 64 })
    #expect(abs(signedArea(contour) - analyticArea(f)) < 0.2, "\(signedArea(contour)) against \(analyticArea(f))")
    #expect(f.left == 1300 && f.right == 1700 && f.width == 400)
  }

  @Test func theTwoSidesMeetAtTheMiddleOfTheFlatBottom() {
    let f = lopsided()
    // the flat bottom runs from 1300 + 12 to 1700 - 24
    #expect(f.shape.split == (1312 + 1676) / 2)
    let contour = f.shape.contour()
    #expect(contour.contains(Point(x: 1494, y: 0)) && contour.contains(Point(x: 1494, y: 64)))
  }

  @Test func lopsidedHousingIsRecoveredToOnePixel() {
    let truth = lopsided()
    let housing = LopsidedHousing(truth)
    // at the true values nothing is hidden, and the slack is the curves' rounding: 4 px for each of four curves
    #expect(housing.hiddenDots(truth).isEmpty)
    #expect(housing.slack(truth) <= 16, "slack \(housing.slack(truth))")
    let xs = Int(truth.shape.split)

    // the right edge one pixel in hides dots on the right side only
    var narrower = truth
    narrower.setEdge(.right, x: 1699)
    let hidden = housing.hiddenDots(narrower)
    #expect(!hidden.isEmpty && hidden.allSatisfy { $0.column >= xs })
    #expect(housing.hiddenDots(narrower, columns: 0..<xs).isEmpty)

    // the left edge one pixel in hides dots on the left side only
    var narrowerLeft = truth
    narrowerLeft.setEdge(.left, x: 1301)
    let hiddenLeft = housing.hiddenDots(narrowerLeft)
    #expect(!hiddenLeft.isEmpty && hiddenLeft.allSatisfy { $0.column < xs })

    // the left shoulder one pixel larger adds slack on the left side only
    var larger = truth
    larger.setShoulder(5, side: .left)
    #expect(housing.slack(larger, columns: 1280..<xs) > housing.slack(truth, columns: 1280..<xs))
    #expect(housing.slack(larger, columns: xs..<1740) == housing.slack(truth, columns: xs..<1740))

    // the right edge one pixel out leaves a column of slack on the right side only
    var wider = truth
    wider.setEdge(.right, x: 1701)
    #expect(housing.hiddenDots(wider).isEmpty)
    #expect(housing.slack(wider, columns: xs..<1740) >= housing.slack(truth, columns: xs..<1740) + 40)
    #expect(housing.slack(wider, columns: 1280..<xs) == housing.slack(truth, columns: 1280..<xs))
  }

  @Test func noMirroredFitIsSnugOnALopsidedHousing() {
    let housing = LopsidedHousing(lopsided())
    var closest = Int.max
    for halfWidth in stride(from: 195.0, through: 205, by: 1) {
      for corner in stride(from: 12.0, through: 24, by: 6) {
        for shoulder in [0.0, 4, 9] {
          var f = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: halfWidth, depth: 64)
          f.setCircularCorner(corner)
          f.setShoulder(shoulder)
          closest = min(closest, housing.hiddenDots(f).count * 100 + housing.slack(f))
          #expect(
            !housing.hiddenDots(f).isEmpty || housing.slack(f) > 40, "half-width \(halfWidth), corner \(corner)")
        }
      }
    }
    #expect(closest > 0)
  }

  @Test func apartDotsFormOneRing() {
    let f = lopsided()
    let dots = f.dots
    #expect(Set(dots).count == dots.count, "no pixel twice")
    #expect(Set(dots) == f.outerRing)
    for d in dots {
      #expect(!f.shape.containsPixel(column: d.column, row: d.row), "\(d) is inside")
      let touches =
        f.shape.containsPixel(column: d.column - 1, row: d.row)
        || f.shape.containsPixel(column: d.column + 1, row: d.row)
        || f.shape.containsPixel(column: d.column, row: d.row - 1)
        || f.shape.containsPixel(column: d.column, row: d.row + 1)
      #expect(touches, "\(d) has no neighbour inside")
    }
    for (a, b) in zip(dots, dots.dropFirst()) {
      #expect(abs(a.column - b.column) <= 1 && abs(a.row - b.row) <= 1, "\(a) then \(b)")
    }
    // straight stretch of each side, between its shoulder and its corner
    let right = dots.filter { $0.row >= 10 && $0.row < 46 && $0.column > 1512 }
    let left = dots.filter { $0.row >= 10 && $0.row < 46 && $0.column < 1512 }
    #expect(Set(right.map(\.column)) == [1700] && Set(left.map(\.column)) == [1299])
    // clockwise from the top of the right side: the first dot is the right side's, the last is the left side's
    #expect(dots.first.map { $0.column > 1512 && $0.row <= 1 } == true)
    #expect(dots.last.map { $0.column < 1512 && $0.row <= 1 } == true)
  }

  @Test func theApronFollowsEachSide() {
    let f = lopsided()
    let apron = f.apron(distance: 48)
    #expect(apron.left == 1252 && apron.right == 1748)
    #expect(apron.leftSide.shoulder == 4 + 24 && apron.rightSide.shoulder == 9 + 24)
    let window = PixelRect(x: 1200, y: 0, width: 600, height: 200)
    let rgba = f.raster(window: window, apronDistance: 48)
    func pixel(_ column: Int, _ row: Int) -> [UInt8] {
      let i = (row * window.width + (column - window.x)) * 4
      return Array(rgba[i..<i + 4])
    }
    #expect(pixel(1299, 30) == FitColour.dot && pixel(1700, 30) == FitColour.dot)
    #expect(pixel(1300, 30) == FitColour.slack && pixel(1699, 30) == FitColour.slack)
    #expect(pixel(1270, 30) == FitColour.apron && pixel(1720, 30) == FitColour.apron)
    #expect(pixel(1240, 30) == [0, 0, 0, 0] && pixel(1760, 30) == [0, 0, 0, 0])
  }

  @Test func apartProfileIsSchema03() throws {
    let f = lopsided()
    let p = try f.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "iamramtin")
    let bytes = try p.fileBytes()
    let report = try validateProfile(bytes: bytes)
    #expect(report.ok, "\(report.problems)")
    #expect(p.schema == "0.3" && p.cutout == nil)
    #expect(!String(decoding: bytes, as: UTF8.self).contains("\"cutout\""))
    #expect(
      p.measurements == [Measurement(method: .handFit, version: "0.2.0", date: "2026-11-07", contributor: "iamramtin")])
    #expect(!f.shape.isMirrored)
    #expect(try p.computedDigest() == p.digest)
  }

  @Test func apartLimits() {
    var f = lopsided()
    // the sides stay at least 1 px apart: the side being set gives way
    f.setEdge(.left, x: 1900)
    #expect(f.left == f.right - 1)
    f.setEdge(.right, x: 100)
    #expect(f.right == f.left + 1)
    var g = lopsided()
    // the corners do not overlap along the bottom: the side being set gives way
    g.setCornerX(500, side: .left)
    #expect(g.values(of: .left).cornerX == 400 - 24 && g.values(of: .right).cornerX == 24)
    g.setCornerX(500, side: .right)
    #expect(g.values(of: .right).cornerX == 400 - (400 - 24))
    // a shoulder keeps its side on the panel
    var h = lopsided()
    h.setShoulder(8, side: .left)
    h.setEdge(.left, x: 2)
    #expect(h.left - h.values(of: .left).shoulder >= 0)
    h.setEdge(.right, x: 3024)
    #expect(h.right + h.values(of: .right).shoulder <= 3024)
    // a corner stays below its own shoulder
    var k = lopsided()
    k.setCornerY(500, side: .right)
    #expect(k.values(of: .right).cornerY == 64 - 9)
    k.setShoulder(500, side: .left)
    #expect(k.values(of: .left).shoulder == 32)
  }

  @Test func mirroringTakesTheChosenSidesValues() {
    var f = lopsided()
    f.mirror(from: .left)
    #expect(f.sides == .mirrored && f.left == 1300 && f.right == 1724)
    #expect(f.values(of: .left) == f.values(of: .right))
    var g = lopsided()
    g.mirror(from: .right)
    #expect(g.left == 1324 && g.right == 1700)
  }

  @Test func theNoSideSettersStillSetBothSides() {
    var f = lopsided()
    f.setHalfWidth(150)
    #expect(f.left == 1362 && f.right == 1662 && f.sides == .apart)
    var g = lopsided()
    g.setDepth(40)
    #expect(g.depth == 40 && g.sides == .apart)
  }
}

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

@Suite struct ApartContainsTests {
  /// A notch that lies left of the panel's centre line, so the split and the centre line are far apart.
  private func offCentre() -> HandFit {
    var f = lopsided()
    f.setEdge(.right, x: 1420)
    return f
  }

  @Test(arguments: [0, 1]) func theTestAgreesWithTheOutline(_ which: Int) {
    let f = which == 0 ? lopsided() : offCentre()
    let outline = f.shape.contour(step: 0.1)
    #expect(which == 0 || f.shape.split < 1450)
    var checked = 0
    for x in stride(from: 1285.0, through: 1735, by: 0.37) {
      for y in stride(from: 0.2, through: 66, by: 0.31) {
        let p = Point<PanelPixels>(x: x, y: y)
        if outline.contains(where: { $0.distance(to: p) < 0.05 }) { continue }
        checked += 1
        #expect(f.shape.contains(x: x, y: y) == inside(p, outline), "(\(x), \(y))")
      }
    }
    #expect(checked > 20000)
  }
}

@Suite struct SidesSessionTests {
  private func session() -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    return FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false)
  }

  @Test func sTogglesAndMirrorsTheFocusedSide() {
    var s = session()
    #expect(s.fit.sides == .mirrored && s.side == .right)
    _ = s.press(.sides)
    #expect(s.fit.sides == .apart)
    _ = s.press(.nextSide)
    _ = s.press(.left)  // the left edge moves out
    #expect(s.fit.left == 1326 && s.fit.right == 1697)
    _ = s.press(.sides)  // mirrored from the focused (left) side
    #expect(s.fit.sides == .mirrored && s.fit.left == 1326 && s.fit.right == 1698)
  }

  @Test func sOnlyActsInTheThreeFittingStages() {
    var s = session()
    for _ in 0..<7 { _ = s.press(.lock) }
    #expect(s.stage == .review)
    _ = s.press(.sides)
    #expect(s.fit.sides == .mirrored)
    _ = s.press(.refine)
    _ = s.press(.sides)
    _ = s.press(.nextSide)
    #expect(s.fit.sides == .mirrored && s.side == .right)
  }

  @Test func tabSwitchesSideOnlyWhileApart() {
    var s = session()
    _ = s.press(.nextSide)
    #expect(s.side == .right)
    _ = s.press(.sides)
    _ = s.press(.nextSide)
    #expect(s.side == .left)
    _ = s.press(.nextSide)
    #expect(s.side == .right)
  }

  @Test func apartKeysMoveTheFocusedEdge() {
    var s = session()
    _ = s.press(.sides)
    // the right side: the arrows move the edge where they point
    _ = s.press(.left)
    #expect(s.fit.right == 1696 && s.fit.left == 1327 && s.target == .width)
    _ = s.press(.right, shift: true)
    #expect(s.fit.right == 1700)
    _ = s.press(.nextSide)
    _ = s.press(.right)
    #expect(s.fit.left == 1328 && s.fit.right == 1700)
    _ = s.press(.left, shift: true)
    #expect(s.fit.left == 1324)
    // depth is shared
    _ = s.press(.down)
    #expect(s.fit.depth == 65 && s.target == .depth)
  }

  @Test func apartCornersAndShouldersBelongToTheFocusedSide() {
    var s = session()
    _ = s.press(.sides)
    _ = s.press(.lock)
    _ = s.press(.right, shift: true)  // circular: the right side's radius
    #expect(s.fit.values(of: .right).cornerX == 4 && s.fit.values(of: .left).cornerX == 0)
    _ = s.press(.nextSide)
    _ = s.press(.down)
    #expect(s.fit.values(of: .left).cornerX == 1 && s.fit.values(of: .left).cornerY == 1)
    _ = s.press(.toggleCorners)
    _ = s.press(.right)
    _ = s.press(.down, shift: true)
    #expect(s.fit.values(of: .left).cornerX == 2 && s.fit.values(of: .left).cornerY == 5)
    #expect(s.fit.values(of: .right).cornerX == 4 && s.fit.values(of: .right).cornerY == 4)
    _ = s.press(.lock)
    _ = s.press(.right, shift: true)
    #expect(s.fit.values(of: .left).shoulder == 4 && s.fit.values(of: .right).shoulder == 0)
  }

  @Test func apartPointerSetsOneSide() {
    var s = session()
    _ = s.press(.sides)
    s.drag(to: point(1696.5, 30))  // the pixel at column 1696 becomes the right dot: the edge is 1696
    #expect(s.fit.right == 1696 && s.fit.left == 1327 && s.side == .right && s.target == .width)
    s.drag(to: point(1320.5, 30))  // column 1320: the left edge is 1321
    #expect(s.fit.left == 1321 && s.fit.right == 1696 && s.side == .left)
    s.hover(at: point(1700, 30))
    #expect(s.side == .right && s.fit.left == 1321)
    _ = s.press(.lock)
    s.drag(to: point(1330, 55))  // a lower corner on the left
    #expect(s.side == .left && s.fit.values(of: .left).cornerX > 0 && s.fit.values(of: .right).cornerX == 0)
    _ = s.press(.lock)
    s.drag(to: point(1318, 4))  // beside the top of the left side
    #expect(s.fit.values(of: .left).shoulder > 0 && s.fit.values(of: .right).shoulder == 0)
  }

  @Test func apartZonesFollowEachSidesOwnValues() {
    let f = lopsided()
    #expect(f.target(at: point(1300, 30), stage: .box) == .width)
    #expect(f.target(at: point(1700, 30), stage: .box) == .width)
    #expect(f.target(at: point(1493, 64), stage: .box) == .depth)
    #expect(f.target(at: point(1700 + 24, 30), stage: .box) == .width)
    #expect(f.target(at: point(1300 - 25, 30), stage: .box) == nil)
    // the right corner is 24 px wide, the left 12: a point 20 px in from each side lies in only the right's zone
    #expect(f.target(at: point(1700 - 20, 60), stage: .corners) != nil)
    #expect(
      f.target(at: point(1300 + 20, 60), stage: .corners) == .cornerX
        || f.target(at: point(1300 + 20, 60), stage: .corners) == .cornerY)
    #expect(f.side(at: point(1400, 30)) == .left && f.side(at: point(1600, 30)) == .right)
    // the sides meet at the split, 1494, not at the centre line, 1512
    #expect(f.side(at: point(1500, 30)) == .right && f.side(at: point(1490, 30)) == .left)
    #expect(f.shape.contains(x: 1500, y: 30) && f.shape.contains(x: 1490, y: 30))
  }

  @Test func hudNamesTheSideOnlyWhenApart() {
    var s = session()
    _ = s.press(.sides)
    var h = s.hud
    #expect(h.target == "Width, right side" && h.keys.contains(KeyHint(keys: "S", action: "mirror")))
    #expect(h.keys.contains(KeyHint(keys: "⇥", action: "other side")))
    #expect(h.chips.contains(HUDChip(title: "Right side", selected: true)))
    _ = s.press(.nextSide)
    h = s.hud
    #expect(h.target == "Width, left side" && h.chips.contains(HUDChip(title: "Left side", selected: true)))
    _ = s.press(.lock)
    #expect(s.hud.target == "Lower corner, left side")
    _ = s.press(.lock)
    #expect(s.hud.target == "Shoulder, left side")
    _ = s.press(.lock)
    let labels = s.reviewRows.map(\.label)
    #expect(labels.contains("Left corner") && labels.contains("Right shoulder") && !labels.contains("Shoulders"))
    // mirrored, no stage names a side
    var m = session()
    #expect(m.hud.keys.contains(KeyHint(keys: "S", action: "sides apart")))
    for _ in 0..<3 {
      #expect(!m.hud.target.contains("side,"))
      _ = m.press(.lock)
    }
  }

  @Test func marksStandOnTheFocusedSidesOutline() {
    var s = session()
    #expect(s.marks.count == 2)
    _ = s.press(.sides)
    #expect(s.marks.count == 1 && s.marks[0].point.x > 1512)
    _ = s.press(.nextSide)
    #expect(s.marks.count == 1 && s.marks[0].point.x < 1512)
    let f = lopsided()
    for target in [Target.width, .depth, .cornerRadius, .shoulder] {
      for side in [Side.left, .right] {
        let marks = f.marks(for: target, side: side)
        #expect(marks.count == 1)
        let contour = f.shape.contour()
        for m in marks {
          let nearest = contour.map { $0.distance(to: m.point) }.min()!
          #expect(nearest < 0.3, "\(target) \(side) mark \(m.point) is \(nearest) from the outline")
          let out = m.point + m.outward * 1.5
          let into = m.point + m.outward * -1.5
          #expect(!f.shape.contains(x: out.x, y: out.y), "\(target) \(side)")
          #expect(f.shape.contains(x: into.x, y: into.y), "\(target) \(side)")
        }
      }
    }
  }

  private func apartSession(unread: Bool = false, replaces: Bool = false) -> FitSession {
    FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: lopsided(), replacesSeed: replaces,
      seedUnread: unread)
  }

  @Test func backInBoxRestoresBothSidesOfAnApartStart() {
    var s = apartSession()
    _ = s.press(.left)  // right edge side focused: moves
    _ = s.press(.nextSide)
    _ = s.press(.left)
    _ = s.press(.up)
    #expect(s.fit.left != s.start.left && s.fit.right != s.start.right)
    _ = s.press(.back)
    #expect(s.fit.left == s.start.left && s.fit.right == s.start.right)
    #expect(s.fit.sides == .apart && s.fit.depth == s.start.depth)
    #expect(s.fit.left == 1300 && s.fit.right == 1700)
  }

  @Test func theHUDSaysAnUnreadSeedStartedMirroredAndSavingStillAsksToReplace() {
    var s = apartSession(unread: true, replaces: true)
    #expect(s.hud.detail.contains("could not be rebuilt"))
    #expect(!apartSession().hud.detail.contains("could not be rebuilt"))
    for _ in 0..<7 { _ = s.press(.lock) }
    #expect(s.press(.lock) == .none && s.confirmingReplace)
  }

  /// The mirrored start of an unread seed is the seed's own fit, so the HUD never calls it the reported width.
  @Test func theHUDDoesNotCallAnUnreadSeedsStartTheReportedWidth() {
    let reported = Rect<PanelPixels>(x: 1330, y: 0, width: 370, height: 64)
    let mirrored = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: 185, depth: 64)
    let unread = FitSession(reported: reported, start: mirrored, replacesSeed: true, seedUnread: true)
    #expect(unread.hud.detail.contains("started at") && unread.hud.detail.contains("could not be rebuilt"))
    #expect(!unread.hud.detail.contains("reported width"), "\(unread.hud.detail)")
    let plain = FitSession(reported: reported, start: mirrored, replacesSeed: true, seedUnread: false)
    #expect(plain.hud.detail.hasPrefix("start: reported width, recentred"), "\(plain.hud.detail)")
    let seeded = FitSession(reported: reported, start: mirrored, replacesSeed: true, startedFromSeed: true)
    #expect(seeded.hud.detail.hasPrefix("start: the saved seed · edges"), "\(seeded.hud.detail)")
    #expect(!seeded.hud.detail.contains("reported width"), "\(seeded.hud.detail)")
  }
}
