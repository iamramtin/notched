import Foundation
import NotchFitCore
import NotchedCore
import Testing

@Suite struct PanelCornerFitTests {
  private func corners(_ radii: [PanelCornerName: Double] = [:]) -> PanelCornerFit {
    PanelCornerFit(panelWidth: 3024, panelHeight: 1964, radii: radii)
  }

  @Test func aCornerIsSetInWholePixelsAndSkippedBelowOne() {
    var c = corners()
    #expect(!c.anySet && c.radius(of: .topLeft) == nil && c.corners == nil)
    c.setRadius(23.6, of: .topLeft)
    #expect(c.radius(of: .topLeft) == 24 && c.anySet)
    c.setRadius(0.4, of: .topLeft)
    #expect(c.radius(of: .topLeft) == nil && !c.anySet)
    c.setRadius(10_000, of: .topRight)
    #expect(c.radius(of: .topRight) == PanelCornerFit.maximumRadius)
  }

  @Test func aSkippedCornerStartsOnItsFirstGrowKeyAndStaysSkippedWhenShrunk() {
    var c = corners()
    c.adjust(.bottomLeft, by: -1)
    #expect(c.radius(of: .bottomLeft) == nil)
    c.adjust(.bottomLeft, by: 1)
    #expect(c.radius(of: .bottomLeft) == PanelCornerFit.startRadius)
    c.adjust(.bottomLeft, by: 4)
    #expect(c.radius(of: .bottomLeft) == PanelCornerFit.startRadius + 4)
    c.adjust(.bottomLeft, by: -1000)
    #expect(c.radius(of: .bottomLeft) == nil)
  }

  @Test(arguments: PanelCornerName.allCases, [1.0, 7.0, 24.0, 61.0, 200.0])
  func theOutlineRunsEdgeToEdgeAtMostAQuarterPixelApart(_ name: PanelCornerName, _ radius: Double) throws {
    let outline = try #require(corners([name: radius]).outline(of: name))
    let w = 3024.0
    let h = 1964.0
    let first = try #require(outline.first)
    let last = try #require(outline.last)
    // the arc leaves one panel edge and meets the other, `radius` px from the square corner
    switch name {
    case .topLeft:
      #expect(first == Point(x: 0, y: radius) && abs(last.x - radius) < 1e-9 && abs(last.y) < 1e-9)
    case .topRight:
      #expect(abs(first.x - (w - radius)) < 1e-9 && abs(first.y) < 1e-9 && last == Point(x: w, y: radius))
    case .bottomRight:
      #expect(first == Point(x: w, y: h - radius) && abs(last.x - (w - radius)) < 1e-9 && abs(last.y - h) < 1e-9)
    case .bottomLeft:
      #expect(abs(first.x - radius) < 1e-9 && abs(first.y - h) < 1e-9 && last == Point(x: 0, y: h - radius))
    }
    for (a, b) in zip(outline, outline.dropFirst()) { #expect(a.distance(to: b) <= 0.2 + 1e-9) }
    // every vertex lies on the circle about the arc's centre
    let centre = Point<PanelPixels>(
      x: name == .topLeft || name == .bottomLeft ? radius : w - radius,
      y: name == .topLeft || name == .topRight ? radius : h - radius)
    for p in outline { #expect(abs(p.distance(to: centre) - radius) < 1e-9) }
  }

  @Test func theProfileStatesHandFitSeedCornersWithAtMostQuarterPixelSpacing() throws {
    let c = corners([.topLeft: 24, .bottomRight: 30])
    let stated = try #require(c.corners)
    let tl = try #require(stated.topLeft.measuredCorner)
    #expect(tl.method == .handFit && tl.status == .seed && tl.max95 == nil)
    #expect(stated.topRight == .notMeasured && stated.bottomLeft == .notMeasured)
    for name in [PanelCornerName.topLeft, .bottomRight] {
      let outline = try #require(stated[name].measuredCorner).outline
      #expect(outline.allSatisfy { $0.sigma == nil })
      for (a, b) in zip(outline, outline.dropFirst()) { #expect(a.point.distance(to: b.point) <= 0.25) }
    }
  }

  @Test func theDotsTouchTheArcFromTheVisibleSide() throws {
    let c = corners([.topLeft: 20])
    let dots = c.dots(of: .topLeft)
    #expect(!dots.isEmpty && c.dots(of: .topRight).isEmpty)
    for d in dots {
      let x = Double(d.column) + 0.5
      let y = Double(d.row) + 0.5
      // visible: the pixel's centre is inside the circle; and the dot is within one pixel of the arc
      let distance = Point<PanelPixels>(x: x, y: y).distance(to: Point(x: 20, y: 20))
      #expect(distance <= 20 && distance > 20 - 1.5, "\(d)")
    }
    // the dots are a continuous ring: no gap of more than one pixel between neighbours along the arc
    let set = Set(dots)
    for d in dots {
      let near = (-1...1).flatMap { dx in (-1...1).map { dy in PanelPixel(column: d.column + dx, row: d.row + dy) } }
      #expect(near.filter { $0 != d && set.contains($0) }.count >= 1, "\(d)")
    }
  }

  @Test func theDotsOfTheOtherCornersAreMirrorImages() {
    let c = corners([.topLeft: 31, .topRight: 31, .bottomRight: 31, .bottomLeft: 31])
    let tl = c.dots(of: .topLeft)
    #expect(Set(c.dots(of: .topRight)) == Set(tl.map { PanelPixel(column: 3023 - $0.column, row: $0.row) }))
    #expect(Set(c.dots(of: .bottomLeft)) == Set(tl.map { PanelPixel(column: $0.column, row: 1963 - $0.row) }))
    #expect(Set(c.dots(of: .bottomRight)) == Set(tl.map { PanelPixel(column: 3023 - $0.column, row: 1963 - $0.row) }))
    #expect(Set(c.allDots.keys) == Set(PanelCornerName.allCases))
  }

  @Test func aSeedsCornersComeBackAsTheyWereSet() throws {
    let c = corners([.topLeft: 24, .bottomLeft: 24])
    let profile = try fit(corner: 20, shoulder: 8).profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-12-10", contributor: "iamramtin", corners: c)
    #expect(PanelCornerFit.start(from: profile) == c)
    #expect(PanelCornerFit.start(from: try syntheticSeed()) == corners())
    // the synthetic corners are a seed's of another model: not this model's arcs, so they start skipped
    let url = packageRoot.appendingPathComponent("vectors/schema-0.5/profile-synthetic-corners.json")
    let other = try #require(try validateProfile(bytes: [UInt8](try Data(contentsOf: url))).profile)
    let read = PanelCornerFit.start(from: other)
    #expect(read.panelWidth == other.key.panelWidth)
  }

  @Test func theNamesStepInOrder() {
    #expect(PanelCornerName.topLeft.next == .topRight && PanelCornerName.bottomLeft.next == nil)
    #expect(PanelCornerName.topLeft.previous == nil && PanelCornerName.bottomLeft.previous == .bottomRight)
    #expect(PanelCornerName.bottomRight.spoken == "bottom right")
  }
}

@Suite struct HandFitCornerProfileTests {
  private func make(_ corners: PanelCornerFit?) throws -> Profile {
    try fit(corner: 20, shoulder: 8).profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-12-10", contributor: "iamramtin", corners: corners)
  }

  @Test func noCornerSetLeavesTheProfileAsItWas() throws {
    let before = try fit(corner: 20, shoulder: 8).profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-12-10", contributor: "iamramtin")
    let none = try make(PanelCornerFit(panelWidth: 3024, panelHeight: 1964))
    #expect(none == before && none.schema == "0.3" && none.corners == nil && none.digest == before.digest)
    #expect(try make(nil) == before)
  }

  @Test func aSetCornerMakesASchema05SeedThatValidates() throws {
    let p = try make(PanelCornerFit(panelWidth: 3024, panelHeight: 1964, radii: [.topLeft: 24, .topRight: 24]))
    #expect(p.schema == "0.5" && p.status == .seed)
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.ok, "\(report.problems)")
    let corners = try #require(p.corners)
    #expect(corners.topLeft.measuredCorner != nil && corners.bottomRight == .notMeasured)
    #expect(try p.computedDigest() == p.digest)
    // the cut-out and the one measurement are what they were
    let plain = try make(nil)
    #expect(p.contour == plain.contour && p.measurements == plain.measurements && p.id == plain.id)
  }

  @Test func aHoleFitStatesCornersToo() throws {
    let hole = HoleFit.start(panelWidth: 3024, panelHeight: 1964, reportedDepth: 64)
    let corners = PanelCornerFit(panelWidth: 3024, panelHeight: 1964, radii: [.bottomLeft: 40])
    let p = try hole.profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-12-10", contributor: "iamramtin", corners: corners)
    #expect(p.schema == "0.5" && p.cutout == .hole(.interior) && p.corners?.bottomLeft.measuredCorner != nil)
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.ok, "\(report.problems)")
    let plain = try hole.profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-12-10", contributor: "iamramtin")
    #expect(plain.schema == "0.4" && plain.corners == nil)
  }

  @Test func theEdgeLineFollowsTheFittedCornersAndDashesTheSkippedOnes() throws {
    let p = try make(PanelCornerFit(panelWidth: 3024, panelHeight: 1964, radii: [.topLeft: 24]))
    let image = try edgeLine(p, mode: DisplayMode(width: 3024, height: 1964))
    #expect(image.unmeasuredCorners == [.topRight, .bottomRight, .bottomLeft])
    #expect(image.value(x: 0, y: 0) == 0, "the fitted corner is rounded off")
    #expect(image.value(x: 3023, y: 0) == 255, "a skipped corner stays square")
  }
}

@Suite struct PanelCornerStageTests {
  private func session(kind hole: Bool = false) -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    var s = FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false)
    if hole { _ = s.press(.mode) }
    return s
  }

  private func toCorners(_ s: inout FitSession) {
    while s.stage != .panelCorner { _ = s.press(.lock) }
  }

  @Test func theStageFollowsTheShouldersAndGoesThroughTheFourCornersInOrder() {
    var s = session()
    toCorners(&s)
    #expect(s.activeCorner == .topLeft && s.stage == .panelCorner)
    var seen: [PanelCornerName] = []
    while s.stage == .panelCorner {
      seen.append(s.activeCorner)
      _ = s.press(.lock)
    }
    #expect(seen == PanelCornerName.allCases && s.stage == .review)
  }

  @Test func aHoleReachesTheCornersAfterItsSize() {
    var s = session(kind: true)
    _ = s.press(.lock)
    #expect(s.stage == .size)
    _ = s.press(.lock)
    #expect(s.stage == .panelCorner && s.activeCorner == .topLeft)
    _ = s.press(.back)
    #expect(s.stage == .size, "back from the first corner is the stage before")
  }

  @Test func aCornerIsSetWithTheKeysAndSkippedByLeavingItAlone() {
    var s = session()
    toCorners(&s)
    _ = s.press(.right)
    #expect(s.panelCorners.radius(of: .topLeft) == PanelCornerFit.startRadius)
    _ = s.press(.right, shift: true)
    #expect(s.panelCorners.radius(of: .topLeft) == PanelCornerFit.startRadius + 4)
    _ = s.press(.up)
    #expect(s.panelCorners.radius(of: .topLeft) == PanelCornerFit.startRadius + 3)
    _ = s.press(.lock)
    #expect(s.activeCorner == .topRight)
    _ = s.press(.left)
    #expect(s.panelCorners.radius(of: .topRight) == nil, "a corner that shrinks first stays skipped")
    _ = s.press(.lock)
    #expect(s.activeCorner == .bottomRight && s.panelCorners.radius(of: .topRight) == nil)
  }

  @Test func theNotchIsLeftAloneByTheCornerKeys() {
    var s = session()
    toCorners(&s)
    let before = s.fit
    for key in [FitKey.left, .right, .up, .down] { _ = s.press(key, shift: true) }
    #expect(s.fit == before && s.marks.isEmpty)
    s.hover(at: Point(x: 1330, y: 30))
    s.drag(to: Point(x: 1330, y: 30))
    #expect(s.fit == before)
  }

  @Test func theHUDNamesTheCornerAndItsRadiusOrThatItIsSkipped() {
    var s = session()
    toCorners(&s)
    var hud = s.hud
    #expect(hud.target == "Panel corner, top left (1 of 4)" && hud.value == "skipped")
    #expect(hud.stages.map(\.title).contains("Panel") && hud.stages.filter { $0.state == .current }.count == 1)
    _ = s.press(.right)
    hud = s.hud
    #expect(hud.value == "16 px" && hud.chips.map(\.selected) == [true, false, false, false])
    #expect(hud.chips.map(\.title) == ["TL 16 px", "TR skip", "BR skip", "BL skip"])
    _ = s.press(.lock)
    _ = s.press(.lock)
    _ = s.press(.lock)
    #expect(s.hud.keys.contains(KeyHint(keys: "⏎", action: "review")))
    _ = s.press(.escape)
    #expect(s.hud.notice?.contains("esc again closes") == true)
  }

  @Test func theReviewListsTheCornersAndSaysSchema05OnlyWhenOneIsSet() throws {
    var s = session()
    toCorners(&s)
    for _ in 0..<4 { _ = s.press(.lock) }
    var row = try #require(s.reviewRows.last)
    #expect(row.label == "Panel corners" && row.value == "none set")
    #expect(s.reviewStatusLine == FitSession.reviewStatus)
    for _ in 0..<4 { _ = s.press(.back) }
    #expect(s.activeCorner == .topLeft)
    _ = s.press(.right)
    for _ in 0..<4 { _ = s.press(.lock) }
    row = try #require(s.reviewRows.last)
    #expect(row.value == "1 of 4 set" && row.detail.hasPrefix("top left 16 px, top right skipped"))
    #expect(s.reviewStatusLine.contains("schema 0.5") && !s.reviewStatusLine.contains("schema 0.3"))
  }

  @Test func theSavedProfileCarriesTheCorners() throws {
    var s = session()
    toCorners(&s)
    _ = s.press(.right, shift: true)
    let p = try s.profile(key: testKey, fingerprint: testFingerprint, date: "2026-12-10", contributor: "x")
    #expect(p.schema == "0.5" && p.corners?.topLeft.measuredCorner != nil && p.corners?.topRight == .notMeasured)
    #expect(try validateProfile(bytes: try p.fileBytes()).ok)
  }

  @Test func theSessionStartsFromTheCornersItIsGiven() {
    let c = PanelCornerFit(panelWidth: 3024, panelHeight: 1964, radii: [.bottomRight: 30])
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    let s = FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false, panelCorners: c)
    #expect(s.panelCorners == c)
  }
}
