import Foundation
import NotchFitCore
import NotchedCore
import NotchedDesign
import Testing

private func point(_ x: Double, _ y: Double) -> Point<PanelPixels> { Point(x: x, y: y) }

@Suite struct PointerZoneTests {
  private let box = fit(halfWidth: 184, depth: 64, corner: 20, shoulder: 8)

  @Test func theBoxStageHasSidesAndTheBottom() {
    #expect(box.target(at: point(1328, 30), stage: .box) == .width)
    #expect(box.target(at: point(1330, 30), stage: .box) == .width)
    #expect(box.target(at: point(1696 + 20, 30), stage: .box) == .width)
    #expect(box.target(at: point(1512, 64), stage: .box) == .depth)
    #expect(box.target(at: point(1512, 64 + 24), stage: .box) == .depth)
    // beyond 24 px of the outline nothing is live, in the middle of the notch included
    #expect(box.target(at: point(1512, 20), stage: .box) == nil)
    #expect(box.target(at: point(1328 - 25, 30), stage: .box) == nil)
    #expect(box.target(at: point(1512, 64 + 25), stage: .box) == nil)
  }

  @Test func theCornersStageIsInsideEitherLowerCorner() {
    #expect(box.target(at: point(1340, 55), stage: .corners) == .cornerRadius)
    #expect(box.target(at: point(1512 + 172, 55), stage: .corners) == .cornerRadius)
    #expect(box.target(at: point(1512, 30), stage: .corners) == nil)
    #expect(box.target(at: point(1340, 10), stage: .corners) == nil)
    var elliptical = box
    elliptical.toggleCircular()
    #expect(elliptical.target(at: point(1330, 40), stage: .corners) == .cornerY)  // nearer the side: tall and thin
    #expect(elliptical.target(at: point(1340, 62), stage: .corners) == .cornerX)
  }

  @Test func aCornerOfZeroStillHasAZone() {
    let f = fit(halfWidth: 184, depth: 64, corner: 0)
    #expect(f.target(at: point(1335, 60), stage: .corners) == .cornerRadius)
  }

  @Test func theShouldersStageIsBesideTheTopOfASide() {
    #expect(box.target(at: point(1328 - 4, 4), stage: .shoulders) == .shoulder)
    #expect(box.target(at: point(1696 + 10, 10), stage: .shoulders) == .shoulder)
    #expect(box.target(at: point(1328 - 4, 40), stage: .shoulders) == nil)
    #expect(box.target(at: point(1512, 4), stage: .shoulders) == nil)
  }

  @Test func otherStagesZonesAreInert() {
    #expect(box.target(at: point(1328, 30), stage: .corners) == nil)
    #expect(box.target(at: point(1328, 30), stage: .shoulders) == nil)
    #expect(box.target(at: point(1340, 55), stage: .shoulders) == nil)
    #expect(box.target(at: point(1328 - 4, 4), stage: .box) == .width)  // the side's own zone, not the shoulder's
    for p in [point(1328, 30), point(1512, 64), point(1340, 55), point(1324, 4)] {
      #expect(box.target(at: p, stage: .review) == nil)
    }
  }

  @Test func aDragSnapsToThePixelUnderThePointerMirrored() {
    let f = fit(halfWidth: 185, depth: 64)
    // the pixel under the pointer becomes the dot: column 1327 puts the edge at 1328
    #expect(f.settingTarget(.width, at: point(1327.4, 30)).width == 368)
    #expect(f.settingTarget(.width, at: point(1696.9, 30)).width == 368)  // its mirror, column 1696
    #expect(f.settingTarget(.width, at: point(1300, 30)).width == 422)  // dot column 1300: edge 1301
    #expect(f.settingTarget(.depth, at: point(1512, 70.8)).depth == 70)
    #expect(f.settingTarget(.depth, at: point(1512, 70.8)).left == f.left)
  }

  @Test func aCornerDragSetsTheRadiiFromThePixel() {
    let f = fit(halfWidth: 184, depth: 64)
    // 20 px in from the side and 20 px up from the bottom
    let p = f.settingTarget(.cornerRadius, at: point(1347.5, 44.5))
    #expect(p.cornerX == 20 && p.cornerY == 20)
    var elliptical = f
    elliptical.toggleCircular()
    let e = elliptical.settingTarget(.cornerX, at: point(1337.5, 60))
    #expect(e.cornerX == 10 && e.cornerY == 0)
    #expect(elliptical.settingTarget(.cornerY, at: point(1337.5, 50)).cornerY == 14)
  }

  @Test func aShoulderDragSetsTheRadiusFromTheDistanceToTheSide() {
    let f = fit(halfWidth: 184, depth: 64, corner: 20)
    #expect(f.settingTarget(.shoulder, at: point(1327.5, 3)).shoulder == 1)
    #expect(f.settingTarget(.shoulder, at: point(1320.5, 3)).shoulder == 8)
    #expect(f.settingTarget(.shoulder, at: point(1696 + 7.5, 3)).shoulder == 8)
    #expect(f.settingTarget(.shoulder, at: point(1400, 3)).shoulder == 0)  // inside the notch: the minimum
  }
}

@Suite struct SessionFlowTests {
  private func session(replaces: Bool = false) -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    return FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: replaces)
  }

  @Test func theReportedRectangleTheStartAndTheResultStayApart() {
    var s = session()
    #expect(s.reported.x == 1330 && s.start.left == 1327)
    _ = s.press(.left)
    #expect(s.fit.left == 1328 && s.fit.right == 1696)
    #expect(s.start.left == 1327 && s.reported == Rect(x: 1330, y: 0, width: 370, height: 64))
  }

  @Test func oneLeftArrowGivesSnugFromTheStart() {
    var s = session()
    #expect(s.stage == .box && s.target == .width && s.fit.width == 370)
    _ = s.press(.left)
    #expect(s.fit.width == 368)
    _ = s.press(.left, shift: true)
    #expect(s.fit.width == 360)
    _ = s.press(.right)
    #expect(s.fit.width == 362)
  }

  @Test func boxKeys() {
    var s = session()
    _ = s.press(.down)
    #expect(s.fit.depth == 65 && s.target == .depth)
    _ = s.press(.up, shift: true)
    #expect(s.fit.depth == 61)
    _ = s.press(.right)
    #expect(s.target == .width)
  }

  @Test func returnLocksAndBackspaceGoesBackKeepingValues() {
    var s = session()
    _ = s.press(.left)
    #expect(s.press(.lock) == .none && s.stage == .corners)
    _ = s.press(.right, shift: true)  // circular: the linked radius
    #expect(s.fit.cornerX == 4 && s.fit.cornerY == 4)
    _ = s.press(.lock)
    #expect(s.stage == .shoulders && s.target == .shoulder)
    _ = s.press(.right)
    #expect(s.fit.shoulder == 1)
    _ = s.press(.lock)
    #expect(s.stage == .review)
    _ = s.press(.back)
    #expect(s.stage == .shoulders && s.fit.shoulder == 1)
    _ = s.press(.back)
    _ = s.press(.back)
    #expect(s.stage == .box && s.fit.width == 368 && s.fit.cornerX == 4)
  }

  @Test func backspaceInBoxResetsToTheStart() {
    var s = session()
    _ = s.press(.left, shift: true)
    _ = s.press(.down)
    _ = s.press(.back)
    #expect(s.stage == .box && s.fit.width == 370 && s.fit.depth == 64)
  }

  @Test func cornersCircularOrElliptical() {
    var s = session()
    _ = s.press(.lock)
    _ = s.press(.down, shift: true)  // circular: any arrow moves the linked radius
    #expect(s.fit.cornerX == 4 && s.fit.cornerY == 4 && s.target == .cornerRadius)
    _ = s.press(.toggleCorners)
    #expect(!s.fit.circular && s.target == .cornerX)
    _ = s.press(.right)
    _ = s.press(.down, shift: true)
    #expect(s.fit.cornerX == 5 && s.fit.cornerY == 8 && s.target == .cornerY)
    _ = s.press(.toggleCorners)
    #expect(s.fit.circular && s.fit.cornerX == 8 && s.fit.cornerY == 8)
  }

  @Test func shouldersStopAtZero() {
    var s = session()
    _ = s.press(.lock)
    _ = s.press(.lock)
    _ = s.press(.left)
    #expect(s.fit.shoulder == 0)
    #expect(s.press(.up) == .none && s.fit.shoulder == 0)  // no vertical key in this stage
  }

  @Test func escapeOpensTheCardAndASecondEscapeQuits() {
    var s = session()
    #expect(s.press(.escape) == .none && s.confirmingCancel)
    #expect(s.press(.escape) == .close)
  }

  @Test func theCardIgnoresEveryKeyButItsThree() {
    var s = session()
    _ = s.press(.escape)
    for key in [FitKey.left, .right, .up, .down, .back, .blink, .mode, .sides, .other] {
      #expect(s.press(key) == .none && s.confirmingCancel, "\(key)")
    }
    #expect(s.fit.width == 370 && !s.blinking, "nothing moved behind the card")
  }

  @Test func returnOnTheCardKeepsFitting() {
    var s = session()
    _ = s.press(.lock)
    _ = s.press(.left)
    _ = s.press(.escape)
    #expect(s.press(.lock) == .none && !s.confirmingCancel)
    #expect(s.stage == .corners, "Return closed the card and did not lock the stage")
    #expect(s.press(.escape) == .none && s.confirmingCancel, "Esc asks again")
  }

  @Test func rOnTheCardStartsOver() {
    var s = session()
    _ = s.press(.left)
    _ = s.press(.lock)
    _ = s.press(.blink)
    _ = s.press(.escape)
    #expect(s.press(.startOver) == .none)
    #expect(!s.confirmingCancel && s.stage == .box && s.fit == s.start && !s.blinking)
    #expect(s.press(.escape) == .none && s.confirmingCancel, "Esc asks again after starting over")
  }

  @Test func escapeThenEachKeyFromEveryStage() {
    for (name, make) in stagedSessions() {
      var s = make()
      #expect(s.press(.escape) == .none && s.confirmingCancel, "\(name)")
      #expect(s.press(.escape) == .close, "\(name): Esc Esc quits")
      s = make()
      _ = s.press(.escape)
      _ = s.press(.lock)
      #expect(!s.confirmingCancel && s.stage == make().stage, "\(name): Esc Return keeps the stage")
      _ = s.press(.escape)
      #expect(s.press(.startOver) == .none && s.stage == .box && s.kind == .notch && !s.confirmingCancel, "\(name)")
    }
  }

  @Test func startOverKeepsWhatTheSessionWasMadeFromAndDiscardsTheFit() {
    var s = session(replaces: true)
    _ = s.press(.left)
    _ = s.press(.lock)
    _ = s.press(.right, shift: true)
    _ = s.press(.mode)
    _ = s.press(.startOver)
    #expect(s.fit == s.start && s.stage == .box && s.kind == .notch && s.hole == s.holeStart)
    #expect(s.replacesSeed && s.reported == session(replaces: true).reported, "the seed facts stay")
    #expect(s.press(.left) == .none && s.fit.width == 370 - 2, "the fit is live again")
  }

  @Test func startOverWithoutTheCardIsImmediateAndNeverSaves() {
    for (name, make) in stagedSessions() {
      var s = make()
      #expect(s.press(.startOver) == .none && s.stage == .box && s.kind == .notch, "\(name)")
    }
  }

  @Test func returnInReviewSaves() {
    var s = session()
    for _ in 0..<3 { _ = s.press(.lock) }
    #expect(s.stage == .review)
    #expect(s.press(.left) == .none && s.fit.width == 370, "Review is read only")
    #expect(s.press(.lock) == .save)
  }

  @Test func aSecondReturnConfirmsReplacingASeed() {
    var s = session(replaces: true)
    for _ in 0..<3 { _ = s.press(.lock) }
    #expect(s.press(.lock) == .none && s.confirmingReplace)
    #expect(s.press(.back) == .none && !s.confirmingReplace && s.stage == .shoulders)
    _ = s.press(.lock)
    _ = s.press(.lock)
    #expect(s.press(.lock) == .save)
  }

  @Test func blinkToggles() {
    var s = session()
    _ = s.press(.blink)
    #expect(s.blinking)
    _ = s.press(.blink)
    #expect(!s.blinking)
  }

  @Test func hoveringChangesTheTargetNotTheValue() {
    var s = session()
    let before = s.fit
    s.hover(at: point(1512, 64))
    #expect(s.target == .depth && s.fit == before)
    s.hover(at: point(1512, 20))  // no zone there: the target stays
    #expect(s.target == .depth)
  }

  @Test func draggingSetsTheValueUnderThePointer() {
    var s = session()
    s.drag(to: point(1327.5, 30))
    #expect(s.fit.width == 368 && s.target == .width)
    s.drag(to: point(1512, 70))
    #expect(s.fit.depth == 70 && s.target == .depth)
    s.drag(to: point(1512, 20))  // outside every zone: inert
    #expect(s.fit.depth == 70)
    _ = s.press(.lock)
    s.drag(to: point(1328, 30))  // a Box zone in the Corners stage: inert
    #expect(s.fit.width == 368)
  }
}

@Suite struct TargetMarkTests {
  private let f = fit(halfWidth: 184, depth: 64, corner: 20, shoulder: 8)

  @Test(arguments: [Target.width, .depth, .cornerRadius, .cornerX, .cornerY, .shoulder])
  func marksAreOnTheOutlineAndMirrored(_ target: Target) {
    let marks = f.marks(for: target)
    #expect(marks.count == 2)
    #expect(marks[0].point.x + marks[1].point.x == 3024)
    #expect(marks[0].point.y == marks[1].point.y)
    #expect(marks[0].outward.dx == -marks[1].outward.dx && marks[0].outward.dy == marks[1].outward.dy)
    let contour = f.shape.contour()
    for m in marks {
      let nearest = contour.map { $0.distance(to: m.point) }.min()!
      #expect(nearest < 0.3, "\(target) mark \(m.point) is \(nearest) from the outline")
      #expect(abs(m.outward.length - 1) < 1e-9)
      // a step outward leaves the cut-out; a step inward does not
      let out = m.point + m.outward * 1.5
      let into = m.point + m.outward * -1.5
      #expect(!f.shape.contains(x: out.x, y: out.y), "\(target) \(m.point)")
      #expect(f.shape.contains(x: into.x, y: into.y), "\(target) \(m.point)")
    }
  }

  @Test func sharpCornersAndNoShoulderStillGetMarks() {
    let sharp = fit(halfWidth: 184, depth: 64)
    #expect(sharp.marks(for: .cornerRadius)[0].point == Point(x: 1696, y: 64))
    #expect(sharp.marks(for: .shoulder)[0].point == Point(x: 1696, y: 0))
  }
}

@Suite struct DetailStageTests {
  private func review() -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    var s = FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false)
    for _ in 0..<3 { _ = s.press(.lock) }
    return s
  }

  @Test func detailIsReachedFromReviewOnly() {
    var s = review()
    #expect(s.press(.refine) == .none && s.stage == .detail && s.target == .squareness)
    _ = s.press(.back)
    #expect(s.stage == .review)
    var early = FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: s.start, replacesSeed: false)
    _ = early.press(.refine)
    #expect(early.stage == .box)
  }

  @Test func arrowsSetTheSquarenessInTenthsWithinItsRange() {
    var s = review()
    _ = s.press(.refine)
    _ = s.press(.right)
    #expect(s.fit.exponent == 2.1)
    _ = s.press(.right, shift: true)
    #expect(s.fit.exponent == 2.6)
    _ = s.press(.left, shift: true)
    _ = s.press(.left, shift: true)
    #expect(s.fit.exponent == 2.0, "round is the minimum")
    for _ in 0..<100 { _ = s.press(.right, shift: true) }
    #expect(s.fit.exponent == 6.0)
    #expect(s.hud.value == "6.0" && s.hud.stages.last?.state == .current)
  }

  @Test func returnGoesBackToReviewAndThenSaves() {
    var s = review()
    _ = s.press(.refine)
    #expect(s.press(.lock) == .none && s.stage == .review)
    #expect(s.press(.lock) == .save)
  }

  @Test func pointerZonesAreInertInDetail() {
    let f = fit(corner: 20)
    #expect(f.target(at: Point(x: 1340, y: 55), stage: .detail) == nil)
  }
}

@Suite struct SquareCornerShapeTests {
  @Test func squarerCornersEnclosePixelsRoundOnesLeaveOut() {
    var round = fit(corner: 20)
    var square = round
    square.setExponent(4)
    #expect(abs(signedArea(square.shape.contour())) > abs(signedArea(round.shape.contour())) + 20)
    #expect(square.shape.contains(x: 1332, y: 60) && !round.shape.contains(x: 1332, y: 60))
    round.setExponent(2)
  }

  @Test func theContourStaysValidAndMirrored() throws {
    var f = fit(corner: 20, shoulder: 6)
    f.setExponent(3.4)
    let contour = f.shape.contour()
    for (i, a) in contour.enumerated() {
      let gap = a.distance(to: contour[(i + 1) % contour.count])
      #expect(gap <= 0.25 && gap > 0)
    }
    #expect(signedArea(contour) > 0)
    let profile = try f.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x")
    let report = try validateProfile(bytes: try profile.fileBytes())
    #expect(report.ok, "\(report.problems)")
    let dots = Set(f.dots)
    for d in dots { #expect(dots.contains(PanelPixel(column: 3023 - d.column, row: d.row))) }
  }

  @Test func exponentTwoIsTheCircle() {
    let f = fit(corner: 20, shoulder: 8)
    let model = NotchModel(left: 1328, right: 1696, depth: 64, cornerRadius: 20, exponent: 2, shoulderRadius: 8)
    #expect(abs(signedArea(f.shape.contour()) - signedArea(Array(model.outline))) < 0.5)
    var square = f
    square.setExponent(3)
    let theirs = NotchModel(left: 1328, right: 1696, depth: 64, cornerRadius: 20, exponent: 3, shoulderRadius: 8)
    #expect(abs(signedArea(square.shape.contour()) - signedArea(Array(theirs.outline))) < 0.5)
  }
}

/// A session in each stage of a notch fit and a hole fit, made afresh by each closure.
private func stagedSessions() -> [(String, () -> FitSession)] {
  func after(_ keys: [FitKey]) -> () -> FitSession {
    {
      let start = HandFit.start(
        panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
      var s = FitSession(
        reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true)
      for k in keys { _ = s.press(k) }
      return s
    }
  }
  return [
    ("box", after([])), ("corners", after([.lock])), ("shoulders", after([.lock, .lock])),
    ("review", after([.lock, .lock, .lock])), ("detail", after([.lock, .lock, .lock, .refine])),
    ("place", after([.mode])), ("size", after([.mode, .lock])), ("hole review", after([.mode, .lock, .lock])),
  ]
}
