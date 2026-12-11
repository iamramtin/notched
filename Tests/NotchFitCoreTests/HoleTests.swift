import Foundation
import NotchFitCore
import NotchedCore
import NotchedDesign
import Testing

private func point(_ x: Double, _ y: Double) -> Point<PanelPixels> { Point(x: x, y: y) }

private func hole(_ left: Double, _ top: Double, _ width: Double, _ height: Double) -> HoleFit {
  HoleFit(panelWidth: 3024, panelHeight: 1964, left: left, top: top, width: width, height: height)
}

private func holeProfile(_ f: HoleFit) throws -> Profile {
  try f.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "iamramtin")
}

struct HoleBoxSize: CustomTestStringConvertible {
  var width: Double
  var height: Double
  var testDescription: String { "\(Int(width)) x \(Int(height))" }
}

@Suite struct HoleBoxTests {
  @Test(arguments: [
    HoleBoxSize(width: 2, height: 2), HoleBoxSize(width: 24, height: 24), HoleBoxSize(width: 80, height: 80),
  ])
  func aSquareBoxIsACircle(_ box: HoleBoxSize) {
    let f = hole(1400, 20, box.width, box.height)
    #expect(f.model == .circle(centre: point(1400 + box.width / 2, 20 + box.height / 2), radius: box.width / 2))
  }

  @Test func aWideBoxIsAHorizontalStadium() {
    let f = hole(1400, 20, 60, 20)
    #expect(f.model == .stadium(centre: point(1430, 30), halfLength: 20, radius: 10, angle: 0))
    let odd = hole(1400, 20, 21, 20)
    #expect(odd.model == .stadium(centre: point(1410.5, 30), halfLength: 0.5, radius: 10, angle: 0))
  }

  @Test func aTallBoxIsAVerticalStadium() {
    let f = hole(1400, 20, 20, 60)
    #expect(f.model == .stadium(centre: point(1410, 50), halfLength: 20, radius: 10, angle: .pi / 2))
  }

  @Test(arguments: [
    HoleBoxSize(width: 24, height: 24), HoleBoxSize(width: 60, height: 20), HoleBoxSize(width: 20, height: 60),
  ])
  func theBoxEdgesAreTheOutlinesExtremes(_ box: HoleBoxSize) {
    let f = hole(1400, 20, box.width, box.height)
    let outline = f.outline()
    #expect(abs(outline.map(\.x).min()! - 1400) < 0.05 && abs(outline.map(\.x).max()! - (1400 + box.width)) < 0.05)
    #expect(abs(outline.map(\.y).min()! - 20) < 0.05 && abs(outline.map(\.y).max()! - (20 + box.height)) < 0.05)
    let bounds = f.model.bounds
    #expect(abs(bounds.x - 1400) < 1e-9 && abs(bounds.y - 20) < 1e-9)
    #expect(abs(bounds.width - box.width) < 1e-9 && abs(bounds.height - box.height) < 1e-9)
  }

  @Test func theProfileContourIsTheModelsOutlineToThousandths() throws {
    for (w, h) in [(24.0, 24.0), (60, 20), (20, 60), (21, 20)] {
      let f = hole(1400, 20, w, h)
      let p = try holeProfile(f)
      let expected = try f.model.outline().map {
        Point<PanelPixels>(x: ($0.x * 1000).rounded() / 1000, y: ($0.y * 1000).rounded() / 1000)
      }
      #expect(p.polygon == expected, "\(w) x \(h)")
      // within the stated outline accuracy of the shape the box describes
      for (i, a) in p.polygon.enumerated() {
        let b = p.polygon[(i + 1) % p.polygon.count]
        #expect(abs(f.model.distance(to: point((a.x + b.x) / 2, (a.y + b.y) / 2))) <= 0.002)
      }
    }
  }
}

@Suite struct HoleProfileTests {
  @Test func validatesAsASchema04InteriorHole() throws {
    let f = hole(1500, 28, 24, 24)
    let p = try holeProfile(f)
    let bytes = try p.fileBytes()
    let report = try validateProfile(bytes: bytes)
    #expect(report.ok, "\(report.problems)")
    #expect(p.schema == "0.4" && p.cutout == .hole(.interior) && p.panel == nil)
    #expect(p.status == .seed && p.scope == .device)
    #expect(p.contour.allSatisfy { $0.y > 0 && $0.sigma == nil })
    #expect(
      p.measurements == [Measurement(method: .handFit, version: "0.2.0", date: "2026-11-07", contributor: "iamramtin")])
    #expect(try p.computedDigest() == p.digest)
    #expect(report.profile?.digest == p.digest && report.profile?.cutout == .hole(.interior))
    let text = String(decoding: bytes, as: UTF8.self)
    #expect(text.contains("\"kind\": \"hole\"") && text.contains("\"attachment\": \"interior\""))
  }

  /// A notch fit and a hole fit made on one day never share an id; the notch fit's id is the one the first release
  /// wrote.
  @Test func theHoleIdDiffersFromTheNotchIdOfTheSameDay() throws {
    let hole = try holeProfile(hole(1500, 28, 24, 24))
    let notch = try fit(corner: 20).profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "iamramtin")
    #expect(hole.id == "Mac17,2-3024x1964-hand-fit-2026-11-07-hole")
    #expect(notch.id == "Mac17,2-3024x1964-hand-fit-2026-11-07")
  }

  @Test func aHoleStatedInSchema03IsRefused() throws {
    var old = try holeProfile(hole(1500, 28, 24, 24))
    old.schema = "0.3"
    #expect(try !validateProfile(bytes: try old.sealed().fileBytes()).ok)
  }

  @Test func aStadiumValidatesToo() throws {
    for f in [hole(1480, 30, 60, 20), hole(1500, 20, 20, 60), hole(1500, 20, 21, 20)] {
      let report = try validateProfile(bytes: try holeProfile(f).fileBytes())
      #expect(report.ok, "\(f.width) x \(f.height): \(report.problems)")
    }
  }

  @Test func aFitForAnotherPanelIsRefused() {
    let other = ProfileKey(
      modelIdentifier: "Mac15,6", panelWidth: 3456, panelHeight: 2234, displayVendor: 1552, displayProduct: 1)
    #expect(throws: NotchedError.self) {
      try hole(1500, 28, 24, 24).profile(key: other, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x")
    }
  }
}

@Suite struct HoleStartTests {
  private func vector() throws -> Profile {
    let url = packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-hole.json")
    return try #require(try validateProfile(bytes: [UInt8](try Data(contentsOf: url))).profile)
  }

  @Test func theSyntheticHoleSeedStartsAtItsBox() throws {
    let f = try #require(HoleFit.start(from: try vector()))
    #expect(f.left == 1500 && f.top == 28 && f.width == 24 && f.height == 24 && f.circle)
  }

  @Test(arguments: [0.0, 0.3, -0.3]) func aShiftedStadiumSeedIsWithinAHalfPixel(_ shift: Double) throws {
    var seed = try vector()
    let truth = hole(1480, 30, 60, 20)
    seed.contour = truth.outline().map { ContourVertex(x: $0.x + shift, y: $0.y, sigma: nil) }
    let f = try #require(HoleFit.start(from: seed))
    #expect(abs(f.left - (1480 + shift)) <= 0.5 && abs(f.right - (1540 + shift)) <= 0.5)
    #expect(f.top == 30 && f.bottom == 50 && !f.circle)
    var tall = try vector()
    tall.contour = hole(1500, 20, 20, 60).outline().map { ContourVertex(x: $0.x, y: $0.y + shift, sigma: nil) }
    let g = try #require(HoleFit.start(from: tall))
    #expect(abs(g.top - (20 + shift)) <= 0.5 && abs(g.bottom - (80 + shift)) <= 0.5)
  }

  @Test func aSquareContourIsNotAHole() throws {
    var seed = try vector()
    var square: [ContourVertex] = []
    for k in 0..<100 { square.append(ContourVertex(x: 1500 + Double(k) * 0.2, y: 28, sigma: nil)) }
    for k in 0..<100 { square.append(ContourVertex(x: 1520, y: 28 + Double(k) * 0.2, sigma: nil)) }
    for k in 0..<100 { square.append(ContourVertex(x: 1520 - Double(k) * 0.2, y: 48, sigma: nil)) }
    for k in 0..<100 { square.append(ContourVertex(x: 1500, y: 48 - Double(k) * 0.2, sigma: nil)) }
    seed.contour = square
    #expect(HoleFit.start(from: seed) == nil)
  }

  @Test func aNotchSeedIsNotAHole() throws {
    #expect(HoleFit.start(from: try syntheticSeed()) == nil)
  }

  private func vector05(_ name: String) throws -> Profile {
    let url = packageRoot.appendingPathComponent("vectors/schema-0.5/profile-synthetic-\(name).json")
    return try #require(try validateProfile(bytes: [UInt8](try Data(contentsOf: url))).profile)
  }

  @Test func theHolePunchVectorStartsAtItsBox() throws {
    let f = try #require(HoleFit.start(from: try vector05("hole-punch")))
    #expect(f.left == 1466 && f.top == 22 && f.width == 28 && f.height == 28 && f.circle)
  }

  /// NotchFit places holes inside the panel only: its box keeps one pixel clear of every edge, so a hole on the top
  /// edge (the island vector) is no start, and a box moved to the edge stops one pixel short of it.
  @Test func aHoleOnTheTopEdgeIsNotAStartAndTheBoxStaysOffTheEdge() throws {
    let island = try vector05("island")
    #expect(island.resolvedCutout == .hole(.topEdge) && HoleFit.start(from: island) == nil)
    var f = hole(1450, 20, 100, 36)
    f.setTop(0)
    #expect(f.top == 1)
    #expect(try holeProfile(f).resolvedCutout == .hole(.interior))
  }

  @Test func aBoxOutsideTheLimitsIsNotAStart() throws {
    var seed = try vector()
    seed.contour = seed.contour.map { ContourVertex(x: $0.x - 1500, y: $0.y, sigma: nil) }  // touches the border
    #expect(HoleFit.start(from: seed) == nil)
  }

  @Test func theDefaultIsACircleUnderTheTopEdgeOnTheCentreLine() {
    let f = HoleFit.start(panelWidth: 3024, panelHeight: 1964, reportedDepth: 64)
    #expect(f.width == 48 && f.height == 48 && f.top == 8 && f.left == 1488 && f.circle)
    let tiny = HoleFit.start(panelWidth: 3024, panelHeight: 1964, reportedDepth: 10)
    #expect(tiny.width == 2 && tiny.height == 2)
  }
}

@Suite struct HoleLimitsTests {
  @Test func theBoxStaysInsideThePanelsBorder() {
    var f = hole(1500, 28, 24, 24)
    f.setLeft(-50)
    #expect(f.left == 1)
    f.setTop(-50)
    #expect(f.top == 1)
    f.setLeft(5000)
    #expect(f.right == 3023)
    f.setTop(5000)
    #expect(f.bottom == 1963)
    f.setWidth(10_000)
    #expect(f.left >= 1 && f.right <= 3023 && f.width == 1962, "a circle cannot exceed the shorter side")
    f.toggleCircle()
    f.setWidth(10_000)
    #expect(f.left == 1 && f.right == 3023 && f.width == 3022)
  }

  @Test func theBoxIsAtLeastTwoPixels() {
    var f = hole(1500, 28, 24, 24)
    f.toggleCircle()
    f.setWidth(0)
    f.setHeight(-4)
    #expect(f.width == 2 && f.height == 2)
    f.setEdge(.right, at: 1400)
    #expect(f.width == 2)
  }

  @Test func theCircleLinkKeepsWidthAndHeightEqual() {
    var f = hole(1500, 28, 60, 20)
    #expect(!f.circle)
    f.toggleCircle()
    #expect(f.circle && f.width == 60 && f.height == 60, "the larger of the two")
    f.setWidth(30)
    #expect(f.width == 30 && f.height == 30)
    f.setHeight(40)
    #expect(f.width == 40 && f.height == 40)
    f.toggleCircle()
    f.setWidth(50)
    #expect(f.width == 50 && f.height == 40)
  }

  @Test func theRegionLimitsWhatTheWindowCanReach() {
    let region = PixelRect(x: 1000, y: 10, width: 400, height: 100)
    var f = HoleFit(panelWidth: 3024, panelHeight: 1964, left: 1100, top: 20, width: 24, height: 24, within: region)
    f.setLeft(5000)
    #expect(f.right == 1400)
    f.setTop(5000)
    #expect(f.bottom == 110)
    f.setHeight(500)
    #expect(f.height == 100 && f.top == 10)
    f.toggleCircle()
    #expect(f.width == 100 && f.height == 100, "a circle cannot exceed the shorter side")
  }

  @Test func edgesMoveAgainstTheOppositeEdge() {
    var f = hole(1500, 28, 24, 24)
    f.toggleCircle()
    f.setEdge(.left, at: 1490)
    #expect(f.left == 1490 && f.right == 1524)
    f.setEdge(.top, at: 20)
    #expect(f.top == 20 && f.bottom == 52)
    f.setEdge(.right, at: 1530)
    #expect(f.right == 1530 && f.left == 1490)
    f.setEdge(.bottom, at: 60)
    #expect(f.bottom == 60 && f.top == 20)
  }

  @Test func aLinkedEdgeKeepsTheOtherAxisCentred() {
    var f = hole(1500, 28, 24, 24)
    f.setEdge(.right, at: 1534)  // diameter 34
    #expect(f.width == 34 && f.height == 34 && f.left == 1500)
    #expect(f.top + f.height / 2 == 40, "the middle row is kept")
  }
}

/// What a housing of the hole's own outline hides: exact coverage per pixel over a window of the panel.
private struct HoleHousing {
  let bounds: PixelRect
  let coverage: [Double]
  init(_ truth: HoleFit, bounds: PixelRect) {
    self.bounds = bounds
    coverage = rasterize(truth.outline(step: 0.05), bounds: bounds)
  }
  func covered(_ column: Int, _ row: Int) -> Double {
    guard column >= bounds.x, column < bounds.maxX, row >= bounds.y, row < bounds.maxY else { return 0 }
    return coverage[(row - bounds.y) * bounds.width + (column - bounds.x)]
  }
  func hidden(_ fit: HoleFit) -> [PanelPixel] { fit.dots.filter { covered($0.column, $0.row) >= 0.5 } }
  func slack(_ fit: HoleFit) -> Int {
    var n = 0
    for row in bounds.y..<bounds.maxY {
      for column in bounds.x..<bounds.maxX
      where fit.containsPixel(column: column, row: row) && covered(column, row) < 0.5 {
        n += 1
      }
    }
    return n
  }
}

@Suite struct HoleHousingTests {
  private static let shapes: [(name: String, fit: HoleFit)] = [
    ("circle", hole(1500, 28, 24, 24)), ("stadium", hole(1480, 30, 60, 20)), ("vertical", hole(1500, 20, 20, 60)),
  ]

  @Test(arguments: shapes.map(\.name)) func theTrueBoxIsSnugAndEachEdgeIsOnePixelWide(_ name: String) {
    var truth = Self.shapes.first { $0.name == name }!.fit
    if truth.circle { truth.toggleCircle() }  // unlinked: each edge moves alone
    let housing = HoleHousing(truth, bounds: PixelRect(x: 1440, y: 0, width: 160, height: 110))
    #expect(housing.hidden(truth).isEmpty)
    // slack is the curves' rounding: 4 px for each of the two curved ends, 4 for a circle's one
    #expect(housing.slack(truth) <= 8, "slack \(housing.slack(truth))")
    let base = housing.slack(truth)
    let cx = truth.centre.x
    let cy = truth.centre.y
    for edge in [HoleEdge.left, .right, .top, .bottom] {
      var inward = truth
      var outward = truth
      let value: Double
      switch edge {
      case .left: value = truth.left
      case .right: value = truth.right
      case .top: value = truth.top
      case .bottom: value = truth.bottom
      }
      let step: Double = (edge == .left || edge == .top) ? 1 : -1
      inward.setEdge(edge, at: value + step)
      outward.setEdge(edge, at: value - step)
      let hiddenIn = housing.hidden(inward)
      #expect(!hiddenIn.isEmpty, "\(name) \(edge) inward hides nothing")
      for d in hiddenIn {
        switch edge {
        case .left: #expect(Double(d.column) + 0.5 < cx, "\(name) \(edge) \(d)")
        case .right: #expect(Double(d.column) + 0.5 > cx, "\(name) \(edge) \(d)")
        case .top: #expect(Double(d.row) + 0.5 < cy, "\(name) \(edge) \(d)")
        case .bottom: #expect(Double(d.row) + 0.5 > cy, "\(name) \(edge) \(d)")
        }
      }
      // moving one edge also changes the curves' radius, so the far curve recedes by under 0.2 px: a few dots at most,
      // none along the edge
      #expect(housing.hidden(outward).count <= 4, "\(name) \(edge) outward hides dots")
      #expect(housing.slack(outward) >= base + 8, "\(name) \(edge) outward leaves no slack")
    }
  }

  @Test func aCircleOnAStadiumHousingIsNeverSnug() {
    let housing = HoleHousing(hole(1480, 30, 60, 20), bounds: PixelRect(x: 1440, y: 0, width: 160, height: 110))
    for diameter in stride(from: 16.0, through: 64, by: 1) {
      let f = hole(1510 - diameter / 2, 40 - diameter / 2, diameter, diameter)
      #expect(!housing.hidden(f).isEmpty || housing.slack(f) > 20, "diameter \(diameter)")
    }
  }
}

@Suite struct HoleRingTests {
  @Test(arguments: [(24.0, 24.0), (60, 20), (20, 60), (21, 20), (2, 2)]) func dotsFormOneRing(_ size: (Double, Double))
  {
    let f = hole(1500, 28, size.0, size.1)
    let dots = f.dots
    #expect(Set(dots).count == dots.count, "no pixel twice")
    #expect(Set(dots) == f.outerRing)
    for d in dots {
      #expect(!f.containsPixel(column: d.column, row: d.row), "\(d) is inside")
      let touches =
        f.containsPixel(column: d.column - 1, row: d.row) || f.containsPixel(column: d.column + 1, row: d.row)
        || f.containsPixel(column: d.column, row: d.row - 1) || f.containsPixel(column: d.column, row: d.row + 1)
      #expect(touches, "\(d) has no neighbour inside")
    }
    // a closed ring: every dot touches the next, the last the first
    for (a, b) in zip(dots, dots.dropFirst() + [dots[0]]) {
      #expect(abs(a.column - b.column) <= 1 && abs(a.row - b.row) <= 1, "\(a) then \(b)")
    }
  }

  @Test func theDotsSitOnePixelOutsideEachEdge() {
    let f = hole(1500, 28, 60, 20)
    let columns = Set(f.dots.map(\.column))
    let rows = Set(f.dots.map(\.row))
    #expect(columns.min() == 1499 && columns.max() == 1560)
    #expect(rows.min() == 27 && rows.max() == 48)
    #expect(f.dots.contains(PanelPixel(column: 1499, row: 38)) && f.dots.contains(PanelPixel(column: 1560, row: 38)))
  }

  @Test func theRasterIsGreyInsideBlackAroundAndClearBeyond() {
    let f = hole(1500, 28, 24, 24)
    let window = PixelRect(x: 1400, y: 0, width: 224, height: 120)
    let rgba = f.raster(window: window, apronDistance: 20)
    func pixel(_ c: Int, _ r: Int) -> [UInt8] {
      let i = ((r - window.y) * window.width + (c - window.x)) * 4
      return Array(rgba[i..<i + 4])
    }
    #expect(pixel(1512, 40) == FitColour.slack)
    #expect(pixel(1499, 40) == FitColour.dot)
    #expect(pixel(1490, 40) == FitColour.apron)
    #expect(pixel(1512, 100) == [0, 0, 0, 0])
    let off = f.raster(window: window, apronDistance: 20, dotsVisible: false)
    #expect(Array(off[((40 * window.width) + 99) * 4..<((40 * window.width) + 99) * 4 + 4]) == FitColour.apron)
    let gold = (0..<rgba.count / 4).filter { Array(rgba[$0 * 4..<$0 * 4 + 4]) == FitColour.dot }
    #expect(gold.count == f.dots.count)
  }
}

@Suite struct HolePointerTests {
  private let f = hole(1500, 28, 24, 24)

  @Test func placeIsLiveOnAndNearTheHole() {
    #expect(f.target(at: point(1512, 40), stage: .place) == .move)
    #expect(f.target(at: point(1512, 40 + 12 + 24), stage: .place) == .move)
    #expect(f.target(at: point(1512, 40 + 12 + 25), stage: .place) == nil)
    #expect(f.target(at: point(1512, 40), stage: .box) == nil)
  }

  @Test func sizeSelectsTheNearestEdge() {
    #expect(f.target(at: point(1499, 40), stage: .size) == .edge(.left))
    #expect(f.target(at: point(1525, 40), stage: .size) == .edge(.right))
    #expect(f.target(at: point(1512, 27), stage: .size) == .edge(.top))
    #expect(f.target(at: point(1512, 53), stage: .size) == .edge(.bottom))
    #expect(f.target(at: point(1512, 100), stage: .size) == nil)
    #expect(f.target(at: point(1512, 40), stage: .place) == .move)
  }

  @Test func aDragSnapsToThePixelUnderThePointer() {
    // the pixel under the pointer becomes the dot, so an edge is the pixel's inner side
    var g = f
    g.toggleCircle()
    #expect(g.settingTarget(.edge(.left), at: point(1489.4, 40)).left == 1490)
    #expect(g.settingTarget(.edge(.right), at: point(1529.9, 40)).right == 1529)
    #expect(g.settingTarget(.edge(.top), at: point(1512, 19.5)).top == 20)
    #expect(g.settingTarget(.edge(.bottom), at: point(1512, 60.2)).bottom == 60)
    let moved = f.settingTarget(.move, at: point(1600, 100))
    #expect(moved.centre == point(1600, 100) && moved.width == 24)
  }

  @Test func marksStandOnTheOutlineAndPointOut() {
    for g in [f, hole(1480, 30, 60, 20), hole(1500, 20, 20, 60)] {
      let outline = g.outline()
      for target in [HoleTarget.move, .edge(.left), .edge(.right), .edge(.top), .edge(.bottom)] {
        let marks = g.marks(for: target)
        #expect(marks.count == 1)
        for m in marks {
          let nearest = outline.map { $0.distance(to: m.point) }.min()!
          #expect(nearest < 0.3, "\(target) mark \(m.point) is \(nearest) from the outline")
          #expect(abs(m.outward.length - 1) < 1e-9)
          #expect(!g.model.contains(m.point + m.outward * 1.5), "\(target) \(m.point)")
          #expect(g.model.contains(m.point + m.outward * -1.5), "\(target) \(m.point)")
        }
      }
    }
  }
}

@Suite struct HoleSessionTests {
  private func session(replaces: Bool = false, replacesHole: Bool = false) -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    return FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: replaces,
      replacesHoleFile: replacesHole)
  }

  @Test func hSwitchesKindInTheFirstStageOnly() {
    var s = session()
    #expect(s.kind == .notch)
    _ = s.press(.mode)
    #expect(s.kind == .hole && s.stage == .place)
    _ = s.press(.mode)
    #expect(s.kind == .notch && s.stage == .box)
    _ = s.press(.lock)
    _ = s.press(.mode)
    #expect(s.kind == .notch && s.stage == .corners, "H does nothing past the first stage")
    var h = session()
    _ = h.press(.mode)
    _ = h.press(.lock)
    _ = h.press(.mode)
    #expect(h.kind == .hole && h.stage == .size)
  }

  @Test func switchingKeepsBothFits() {
    var s = session()
    _ = s.press(.left, shift: true)
    let notch = s.fit
    _ = s.press(.mode)
    _ = s.press(.right, shift: true)
    _ = s.press(.down)
    let hole = s.hole
    #expect(hole.left == s.holeStart.left + 4 && hole.top == s.holeStart.top + 1)
    _ = s.press(.mode)
    #expect(s.fit == notch && s.hole == hole)
    _ = s.press(.mode)
    #expect(s.hole == hole)
  }

  @Test func holeStagesArePlaceSizeReview() {
    var s = session()
    _ = s.press(.mode)
    #expect(s.hud.stages.map(\.title) == ["Place", "Size", "Review"])
    #expect(s.hud.stages.map(\.state) == [.current, .upcoming, .upcoming])
    _ = s.press(.lock)
    #expect(s.stage == .size && s.hud.stages.map(\.state) == [.done, .current, .upcoming])
    _ = s.press(.lock)
    #expect(s.stage == .review && s.hud.stages.map(\.state) == [.done, .done, .current])
    _ = s.press(.back)
    #expect(s.stage == .size)
    _ = s.press(.back)
    #expect(s.stage == .place)
  }

  @Test func placeMovesAndSizeResizes() {
    var s = session()
    _ = s.press(.mode)
    let start = s.hole
    _ = s.press(.right)
    _ = s.press(.up, shift: true)
    #expect(s.hole.left == start.left + 1 && s.hole.top == start.top - 4 && s.holeTarget == .move)
    _ = s.press(.lock)
    _ = s.press(.right, shift: true)  // linked: a circle grows both ways
    #expect(s.hole.width == start.width + 4 && s.hole.height == start.height + 4 && s.holeTarget == .edge(.right))
    _ = s.press(.toggleCorners)
    #expect(!s.hole.circle)
    _ = s.press(.down)
    #expect(s.hole.height == start.height + 5 && s.hole.width == start.width + 4 && s.holeTarget == .edge(.bottom))
    _ = s.press(.toggleCorners)
    #expect(s.hole.circle)
    _ = s.press(.left)
    #expect(s.hole.width == s.hole.height)
  }

  @Test func backspaceInPlaceResetsTheHole() {
    var s = session()
    _ = s.press(.mode)
    _ = s.press(.right, shift: true)
    _ = s.press(.back)
    #expect(s.hole == s.holeStart && s.stage == .place)
  }

  @Test func theNotchKeysDoNothingWhileFittingAHole() {
    var s = session()
    let notch = s.fit
    _ = s.press(.mode)
    _ = s.press(.sides)
    _ = s.press(.nextSide)
    _ = s.press(.refine)
    #expect(s.fit == notch && s.fit.sides == .mirrored && s.stage == .place && s.kind == .hole)
  }

  @Test func pointerDragsTheHole() {
    var s = session()
    _ = s.press(.mode)
    s.drag(to: point(1520, 70))
    #expect(s.hole.centre == point(1520, 70) && s.holeTarget == .move)
    s.drag(to: point(1700, 400))
    #expect(s.hole.centre == point(1520, 70), "outside the zone")
    _ = s.press(.lock)
    let before = s.hole
    s.hover(at: point(s.hole.left - 1, s.hole.centre.y))
    #expect(s.holeTarget == .edge(.left) && s.hole == before)
    s.drag(to: point(s.hole.left - 6.5, s.hole.centre.y))  // the pixel at column 1489 becomes the dot
    #expect(s.hole.left == 1490 && s.hole.right == before.right && s.hole.width == 54)
  }

  @Test func saveAsksOnlyWhenAHoleFileExistsNeverForTheSeed() {
    var s = session(replaces: true)
    _ = s.press(.mode)
    for _ in 0..<2 { _ = s.press(.lock) }
    #expect(s.stage == .review)
    #expect(s.press(.lock) == .save, "a notch seed does not make a hole save ask")
    var t = session(replacesHole: true)
    _ = t.press(.mode)
    for _ in 0..<2 { _ = t.press(.lock) }
    #expect(t.press(.lock) == .none && t.confirmingReplace)
    #expect(t.hud.notice?.contains("not the display's seed") == true && t.hud.notice?.contains("replaces it") == true)
    #expect(t.press(.lock) == .save)
    var n = session(replaces: true, replacesHole: true)
    for _ in 0..<3 { _ = n.press(.lock) }
    #expect(n.press(.lock) == .none, "the notch still asks about its own seed")
    #expect(n.hud.notice?.contains("A seed for this display") == true)
  }

  @Test func theReviewNamesWhereItSavesAndWhatItIsNot() {
    var s = session()
    _ = s.press(.mode)
    for _ in 0..<2 { _ = s.press(.lock) }
    #expect(s.reviewRows.map(\.label) == ["Centre", "Box", "Shape", "Reported"])
    let reported = s.reviewRows.first { $0.label == "Reported" }
    #expect(reported?.detail.contains("sizes only the default start") == true)
    #expect(s.reviewStatusLine == FitSession.holeReviewStatus)
    #expect(
      FitSession.holeReviewStatus.contains("schema 0.4")
        && FitSession.holeReviewStatus.contains("not checked on a real display"))
    #expect(FitSession.holeReviewStatus.contains("apart from the display's seed"))
    let hud = s.hud
    #expect(hud.caption == trustCaption && hud.target == "Review")
  }

  @Test func holeHUDTextsFollowTheFit() {
    var s = session()
    _ = s.press(.mode)
    #expect(s.hud.target == "Position" && s.hud.value == "x \(Int(s.hole.left)) · y 8")
    #expect(s.hud.detail.contains("circle, radius 24 px"))
    _ = s.press(.lock)
    _ = s.press(.toggleCorners)
    _ = s.press(.right, shift: true)
    #expect(
      s.hud.target == "Width" && s.hud.value == "52 × 48 px" && s.hud.detail == "stadium, radius 24 px, straight 4 px")
    _ = s.press(.down)
    #expect(s.hud.target == "Height")
  }

  @Test func theSessionDispatchesProfileRasterAndBottom() throws {
    var s = session()
    let notchProfile = try s.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x")
    #expect(notchProfile.schema == "0.3" && notchProfile.cutout == nil && s.shapeBottom == 64)
    _ = s.press(.mode)
    let holeProfile = try s.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x")
    #expect(holeProfile.schema == "0.4" && holeProfile.cutout == .hole(.interior) && s.shapeBottom == 56)
    let window = PixelRect(x: 1400, y: 0, width: 224, height: 120)
    #expect(s.raster(window: window, apronDistance: 20) == s.hole.raster(window: window, apronDistance: 20))
    #expect(s.marks == s.hole.marks(for: .move))
  }
}

@Suite struct NotchStageStripTests {
  @Test func theNotchStripIsUnchanged() {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    var s = FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false)
    #expect(
      s.hud.stages == [
        StageStep(number: 1, title: "Box", state: .current), StageStep(number: 2, title: "Corners", state: .upcoming),
        StageStep(number: 3, title: "Shoulders", state: .upcoming),
        StageStep(number: 4, title: "Review", state: .upcoming),
        StageStep(number: 5, title: "Detail", state: .upcoming),
      ])
    for _ in 0..<3 { _ = s.press(.lock) }
    _ = s.press(.refine)
    #expect(s.hud.stages.map(\.state) == [.done, .done, .done, .done, .current])
    #expect(Stage.sequence(for: .notch).map(\.rawValue) == [0, 1, 2, 3, 4])
  }
}

@Suite struct HoleSeedStoreTests {
  private func folder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(
      "notchfit-hole-\(UUID().uuidString)", isDirectory: true)
  }

  @Test func aHoleFitIsSavedApartFromTheDisplaysSeed() throws {
    let dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let seed = try fit(corner: 20, shoulder: 8).profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x")
    try saveSeed(seed, in: dir)
    let before = try Data(contentsOf: seedURL(testKey, in: dir))
    let p = try holeProfile(hole(1500, 28, 24, 24))
    let url = try saveHoleSeed(p, in: dir)
    #expect(url.lastPathComponent == "Mac17,2-3024x1964.hole.json" && url != seedURL(testKey, in: dir))
    #expect(try Data(contentsOf: seedURL(testKey, in: dir)) == before, "the notch seed is untouched")
    #expect(existingSeed(testKey, in: dir)?.resolvedCutout.kind == .notch)
    #expect(existingHoleSeed(testKey, in: dir)?.cutout == .hole(.interior))
    #expect(holeSeedFileExists(testKey, in: dir) && seedFileExists(testKey, in: dir))
  }

  @Test func aHoleSaveWithoutASeedMakesNoSeed() throws {
    let dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    try saveHoleSeed(try holeProfile(hole(1500, 28, 24, 24)), in: dir)
    #expect(!seedFileExists(testKey, in: dir) && existingSeed(testKey, in: dir) == nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["Mac17,2-3024x1964.hole.json"])
  }

  @Test func theSecondHoleSaveKeepsOnePreviousGeneration() throws {
    let dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    try saveHoleSeed(try holeProfile(hole(1500, 28, 24, 24)), in: dir)
    let first = try Data(contentsOf: holeSeedURL(testKey, in: dir))
    try saveHoleSeed(try holeProfile(hole(1500, 28, 30, 30)), in: dir)
    let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
    #expect(names == ["Mac17,2-3024x1964.hole.json", "Mac17,2-3024x1964.hole.previous.json"])
    #expect(try Data(contentsOf: dir.appendingPathComponent("Mac17,2-3024x1964.hole.previous.json")) == first)
  }

  @Test func anExistingHoleFileStartsTheNextHoleFit() throws {
    let dir = folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    try saveHoleSeed(try holeProfile(hole(1480, 30, 60, 20)), in: dir)
    let start = try #require(existingHoleSeed(testKey, in: dir).flatMap { HoleFit.start(from: $0) })
    #expect(start.left == 1480 && start.width == 60 && start.height == 20)
  }
}
