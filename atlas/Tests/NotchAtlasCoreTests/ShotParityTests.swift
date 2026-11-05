// Shot's measurement and mask checks, each assertion kept, against the ported code.
import Foundation
import NotchAtlasCore
import Testing

@Suite struct ReportedNotchTests {
  let screen = Rect<GlobalPoints>(x: 0, y: 0, width: 1512, height: 982)
  let leftArea = Rect<GlobalPoints>(x: 0, y: 950, width: 660, height: 32)
  let rightArea = Rect<GlobalPoints>(x: 852, y: 950, width: 660, height: 32)

  @Test func notchSitsBetweenTheMenuBarAreas() {
    let notch = reportedNotchRect(screenFrame: screen, safeTop: 32, leftArea: leftArea, rightArea: rightArea)
    #expect(notch == Rect(x: 660, y: 950, width: 192, height: 32))
  }

  @Test func noNotchWithoutInsetAreasOrRoom() {
    #expect(reportedNotchRect(screenFrame: screen, safeTop: 0, leftArea: leftArea, rightArea: rightArea) == nil)
    #expect(reportedNotchRect(screenFrame: screen, safeTop: 32, leftArea: nil, rightArea: rightArea) == nil)
    #expect(
      reportedNotchRect(
        screenFrame: screen, safeTop: 32, leftArea: Rect(x: 0, y: 950, width: 800, height: 32),
        rightArea: Rect(x: 712, y: 950, width: 800, height: 32)) == nil)
  }

  @Test func notchOnADisplayLeftOfTheMain() {
    let r = reportedNotchRect(
      screenFrame: Rect(x: -1512, y: 300, width: 1512, height: 982), safeTop: 32,
      leftArea: Rect(x: 0, y: 0, width: 660, height: 32), rightArea: Rect(x: 0, y: 0, width: 660, height: 32))
    #expect(r == Rect(x: -852, y: 1250, width: 192, height: 32))
  }

  @Test func notchInDisplayPixelsTopLeftOrigin() throws {
    let notch = try #require(
      reportedNotchRect(screenFrame: screen, safeTop: 32, leftArea: leftArea, rightArea: rightArea))
    #expect(localPixelRect(notch, screenFrame: screen, scale: 2) == rect(1320, 0, 384, 64))
  }

  @Test func rectangleOnASecondDisplayFlippedToItsOwnTopLeft() {
    let second = Rect<GlobalPoints>(x: 1512, y: -200, width: 1920, height: 1080)
    #expect(
      localPixelRect(Rect(x: 1612, y: 780, width: 100, height: 100), screenFrame: second, scale: 1)
        == rect(100, 0, 100, 100))
  }
}

@Suite struct PointsAndPixelsTests {
  @Test(arguments: [
    (1512.0, 982.0, 2.0, 3024, 1964), (1728, 1117, 2, 3456, 2234), (1800, 1169, 2, 3600, 2338),
    (1920, 1080, 1, 1920, 1080), (1280, 720, 1.5, 1920, 1080),
  ])
  func displayPixelSize(_ pw: Double, _ ph: Double, _ scale: Double, _ w: Int, _ h: Int) {
    let px = displayPixels(pointWidth: pw, pointHeight: ph, scale: scale)
    #expect(px.width == w && px.height == h)
  }

  @Test func oddPixelEdgesBecomeHalfPoints() {
    let g = DisplayGeometry(
      panelWidth: 3455, panelHeight: 2233, framebufferWidth: 3455, framebufferHeight: 2233, pointWidth: 1727.5,
      pointHeight: 1116.5)
    #expect(
      g.framebufferToPoints.apply(Rect<FramebufferPixels>(x: 1727, y: 0, width: 1728, height: 2233))
        == Rect(x: 863.5, y: 0, width: 864, height: 1116.5))
  }

  @Test func scaleOneMapsPixelsToPointsOneToOne() {
    let g = DisplayGeometry(
      panelWidth: 1920, panelHeight: 1080, framebufferWidth: 1920, framebufferHeight: 1080, pointWidth: 1920,
      pointHeight: 1080)
    #expect(
      g.framebufferToPoints.apply(Rect<FramebufferPixels>(x: 10, y: 20, width: 30, height: 40))
        == Rect(x: 10, y: 20, width: 30, height: 40))
  }
}

@Suite struct RowMaskTests {
  @Test func coverageOfWholeHalfQuarterAndPartialRows() {
    #expect(coverage([10, 20], x: 9) == 0)
    #expect(coverage([10, 20], x: 10) == 1)
    #expect(coverage([10.5, 20], x: 10) == 0.5)
    #expect(coverage([10, 19.25], x: 19) == 0.25)
    #expect(coverage([10, 20, 0.5], x: 15) == 0.5)
  }

  @Test func bounds() { #expect(maskBounds(tinyMask) == rect(10, 0, 20, 3)) }

  @Test func alphaFullHalfEdgesAndHalfHeightLastRow() {
    let a = maskAlpha(tinyMask, bounds: rect(10, 0, 20, 3))
    #expect(a[0] == 255 && a[19] == 255 && a[20] == 128 && a[21] == 255 && a[39] == 128 && a[40] == 0 && a[42] == 128)
  }

  @Test func atThePanelsOwnSizeTheMaskIsExact() {
    let same = pointSampledMask(tinyMask, width: 40, height: 30)
    #expect(same.exact && same.mask == tinyMask)
  }

  @Test func atAnotherSizeItIsScaledAndMarkedApproximate() {
    let wider = pointSampledMask(tinyMask, width: 80, height: 60)
    #expect(
      !wider.exact && wider.mask.rows.count == 6 && wider.mask.rows[0] == [20, 60]
        && wider.mask.rows[5] == [24, 56, 0.5])
  }

  @Test func circleCornerFixtureIsFullWidthAtTopAndSymmetricAtBottom() {
    let approx = circleCornerMask(
      model: "Test1,1", panelWidth: 3024, panelHeight: 1964, rect: rect(1320, 0, 384, 64), radius: 16)
    let top = approx.rows[0]
    let bottom = approx.rows[63]
    #expect(approx.rows.count == 64 && top == [1320, 1704] && bottom[0] > 1320)
    #expect(abs((bottom[0] - 1320) - (1704 - bottom[1])) < 1e-9)
  }

  @Test func survivesSavingAndLoading() throws {
    #expect(RowMask.decodeShot(try tinyMask.shotJSON()) == tinyMask)
  }
}

@Suite struct MaskCheckTests {
  @Test func matchingMaskPasses() {
    #expect(checkMask(straightMask(), reported: reportedNotchOnMac17, panelWidth: 3024, panelHeight: 1964).ok)
  }

  @Test func maskForAnotherPanelFails() {
    let r = checkMask(straightMask(), reported: reportedNotchOnMac17, panelWidth: 3456, panelHeight: 2234)
    #expect(!r.ok && r.reasons.contains { $0.contains("panel") })
  }

  @Test func twoRowsTallerFails() {
    let r = checkMask(straightMask(height: 66), reported: reportedNotchOnMac17, panelWidth: 3024, panelHeight: 1964)
    #expect(!r.ok && r.reasons.contains { $0.contains("rows") })
  }

  @Test func centreSevenPixelsOffFailsOnCentreNotWidth() {
    let r = checkMask(
      straightMask(left: 1338, right: 1706), reported: reportedNotchOnMac17, panelWidth: 3024, panelHeight: 1964)
    #expect(!r.ok && r.reasons.contains { $0.contains("centre") } && !r.reasons.contains { $0.contains("wide") })
  }

  @Test func sixPixelsWiderFails() {
    let r = checkMask(
      straightMask(left: 1328, right: 1704), reported: reportedNotchOnMac17, panelWidth: 3024, panelHeight: 1964)
    #expect(!r.ok && r.reasons.contains { $0.contains("wide") })
  }

  @Test func fourPixelsOutPassesFiveFails() {
    #expect(
      checkMask(
        straightMask(left: 1326, right: 1696), reported: reportedNotchOnMac17, panelWidth: 3024, panelHeight: 1964
      ).ok)
    #expect(
      !checkMask(
        straightMask(left: 1325, right: 1696), reported: reportedNotchOnMac17, panelWidth: 3024, panelHeight: 1964
      ).ok)
  }

  @Test func spanPastThePanelFails() {
    var m = straightMask()
    m.rows[10] = [1328, 3025]
    let r = checkMask(m, reported: reportedNotchOnMac17, panelWidth: 3024, panelHeight: 1964)
    #expect(!r.ok && r.reasons.contains { $0.contains("outside") })
  }

  @Test func invertedSpanFails() {
    var m = straightMask()
    m.rows[10] = [1696, 1328]
    let r = checkMask(m, reported: reportedNotchOnMac17, panelWidth: 3024, panelHeight: 1964)
    #expect(!r.ok && r.reasons.contains { $0.contains("right edge") })
  }

  @Test func rowsReachingAQuarterFail() {
    let r = checkMask(straightMask(height: 500), reported: rect(1328, 0, 368, 500), panelWidth: 3024, panelHeight: 1964)
    #expect(!r.ok && r.reasons.contains { $0.contains("quarter") })
  }

  @Test(.enabled(if: savedShotMask != nil, "set NOTCHATLAS_SHOT_MASK to a Shot mask file"))
  func savedMac17_2MaskPasses() throws {
    let saved = try #require(savedShotMask)
    let r = checkMask(saved, reported: reportedNotchOnMac17, panelWidth: 3024, panelHeight: 1964)
    #expect(r.ok, "\(r.reasons)")
    #expect(seedProblems(saved).isEmpty, "\(seedProblems(saved))")
  }
}

@Suite struct ProbeTests {
  let superTruth = cornerTruth(exponent: 4, radius: 18, height: 64, shiftRight: 0.3)
  let circleTruth = cornerTruth(exponent: 2, radius: 20, height: 64)
  var superStart: RowMask { shiftedMask(superTruth, left: 2, right: -1) }

  @Test func defaultRowsAreSpotChecksThenEveryCornerRow() {
    let rows = defaultProbeRows(superStart)
    #expect(rows.contains(0) && rows.contains(16) && rows.contains(32) && rows.contains(47))
    #expect(Array(44...63).allSatisfy(rows.contains) && !rows.contains(10))
  }

  @Test func straightMaskProbesOnlyItsSpotChecks() {
    #expect(defaultProbeRows(straightMask()) == [0, 16, 32, 47])
  }

  @Test func superellipseCorner() {
    let rows = defaultProbeRows(superStart)
    var probe = Probe(start: superStart, rows: rows)
    let questions = runProbe(&probe, truth: superTruth)
    let got = probe.result(updated: "test")
    let err = worstEdgeError(got, superTruth, rows: rows)
    #expect(err <= 0.5 && probe.unresolved.isEmpty, "worst \(err), unresolved \(probe.unresolved)")
    #expect(questions.values.allSatisfy { $0 <= 6 }, "most \(questions.values.max() ?? 0)")
    #expect(got.confidence == "probe" && got.source == "probe on the panel")
    let asym = (got.rows[16][1] - got.rows[16][0]) - (superTruth.rows[16][1] - superTruth.rows[16][0])
    #expect(abs(asym) <= 1, "width off \(asym)")
    #expect(
      (got.rows.count == superTruth.rows.count + 1 && got.rows.last?[2] == 0.5)
        || got.rows.count == superTruth.rows.count)
  }

  @Test func circleOfRadius20() {
    var probe = Probe(start: shiftedMask(circleTruth, left: -2, right: 2), rows: defaultProbeRows(circleTruth))
    _ = runProbe(&probe, truth: circleTruth)
    let err = worstEdgeError(probe.result(updated: "test"), circleTruth, rows: defaultProbeRows(circleTruth))
    #expect(err <= 0.5, "worst \(err)")
  }

  @Test func halfCoveredBottomRow() {
    let truth = RowMask(
      model: "Test1,1", panelWidth: 3024, panelHeight: 1964,
      rows: Array(repeating: [100, 468], count: 40) + [[100, 468, 0.5]], source: "truth", updated: "")
    var start = straightMask(height: 42)
    start.rows = Array(repeating: [100, 468], count: 42)
    var probe = Probe(start: start, rows: [0, 20])
    _ = runProbe(&probe, truth: truth)
    let got = probe.result(updated: "test")
    #expect(got.rows.count == 41 && got.rows[40].count == 3 && got.rows[40][2] == 0.5)
  }

  @Test func undoRestoresEarlierQuestions() {
    var probe = Probe(start: superStart, rows: defaultProbeRows(superStart))
    let first = probe.question
    probe.answer(visible: true)
    let second = probe.question
    probe.answer(visible: false)
    probe.undo()
    #expect(probe.question == second)
    probe.undo()
    #expect(probe.question == first)
  }

  @Test func answersAreKeptAndTakenBack() throws {
    var probe = Probe(start: superStart, rows: defaultProbeRows(superStart))
    let q = try #require(probe.question)
    probe.answer(visible: true)
    probe.answer(visible: false)
    #expect(probe.answers.count == 2 && probe.answers[0] == ProbeAnswer(question: q, visible: true))
    probe.undo()
    #expect(probe.answers.count == 1)
    let record = probe.record(date: "2026-11-04")
    #expect(record["answers"]?.arrayValue?.count == 1 && record["edges"] == .integer(probe.edgeCount))
    #expect(record["answers"]?[0]?["visible"] == .bool(true))
  }

  @Test func aFinishedProbeWithItsEdgesPlacedMaySeed() {
    var probe = Probe(start: superStart, rows: defaultProbeRows(superStart))
    #expect(probe.refusal?.contains("not finished") == true)
    _ = runProbe(&probe, truth: superTruth)
    #expect(probe.isFinished && probe.placed == probe.edgeCount && probe.refusal == nil)
    #expect(probe.seedProblems(updated: "test").isEmpty, "\(probe.seedProblems(updated: "test"))")
  }

  /// A start several pixels off leaves steps where the probe's spot checks corrected the straight sides; those are
  /// the start's error, so the probe's own check passes them.
  @Test(arguments: [2.0, 3.0, 4.5, 6.0])
  func aStartPixelsOffStillSeeds(off: Double) {
    let start = shiftedMask(superTruth, left: off, right: -off)
    var probe = Probe(start: start, rows: defaultProbeRows(start))
    _ = runProbe(&probe, truth: superTruth)
    #expect(probe.refusal == nil)
    #expect(probe.seedProblems(updated: "test").isEmpty, "off \(off): \(probe.seedProblems(updated: "test"))")
  }

  /// A wrong answer among probed corner rows, placing an edge 9 px in as in a real session, is still caught; a
  /// slip of a pixel or so is within the tolerance.
  @Test func aWrongAnswerInTheCornerIsCaught() {
    var probe = Probe(start: superStart, rows: defaultProbeRows(superStart))
    _ = runProbe(&probe, truth: superTruth)
    #expect(probe.placedRight.isSuperset(of: [58, 59, 60]))
    var dented = probe.result(updated: "test")
    dented.rows[59][1] -= 9
    let problems = seedProblems(dented, placed: (probe.placedLeft, probe.placedRight))
    #expect(problems.contains { $0.hasPrefix("row 60 right edge is 9") }, "\(problems)")
  }

  @Test func aProbeThatPlacedFewEdgesIsRefused() {
    var probe = Probe(start: superStart, rows: defaultProbeRows(superStart))
    var n = 0
    while probe.question != nil && n < 5000 {
      probe.answer(visible: false)
      n += 1
    }
    #expect(probe.isFinished && probe.placed == 0)
    #expect(probe.refusal?.contains("only 0 of \(probe.edgeCount) edges were placed") == true)
  }

  /// The reported rectangle with rounded corners, as the probe starts, can seed a session; one row's right edge 9 px in
  /// (a wrong answer) is named, and bends the corner so the session's plan finds none.
  @Test func aSeedWithARowOutOfLineIsNamed() {
    let start = probeStart(
      reported: reportedNotchOnMac17, model: "Mac17,2", panelWidth: 3024, panelHeight: 1964, radius: 16)
    #expect(seedOutliers(start).isEmpty)
    #expect(seedProblems(start).isEmpty, "\(seedProblems(start))")
    #expect(seedOutliers(superTruth).isEmpty && seedOutliers(circleTruth).isEmpty)
    var dented = start
    dented.rows[48][1] = 1690.5
    #expect(seedOutliers(dented) == ["row 49 right edge is 9.5 px in from its neighbours"])
    var out = start
    out.rows[20][0] = 1320
    #expect(seedOutliers(out) == ["row 21 left edge is 10.0 px out from its neighbours"])
  }

  @Test func startTwelvePixelsOffConvergesThroughWidenedWindow() {
    var probe = Probe(start: shiftedMask(superTruth, left: 12, right: -12), rows: [10, 30])
    _ = runProbe(&probe, truth: superTruth)
    let err = worstEdgeError(probe.result(updated: "test"), superTruth, rows: [10, 30])
    #expect(err <= 0.5 && probe.unresolved.isEmpty, "worst \(err)")
  }

  @Test func startFortyPixelsOffIsFoundByExtendingTheWindow() {
    var probe = Probe(start: shiftedMask(superTruth, left: 40, right: -40), rows: [10])
    let questions = runProbe(&probe, truth: superTruth)
    let err = worstEdgeError(probe.result(updated: "test"), superTruth, rows: [10])
    #expect(err <= 0.5 && probe.unresolved.isEmpty, "worst \(err)")
    // one-sided extension keeps what the first window showed: a few more questions, not a fresh search
    #expect(questions["10 left", default: 0] <= 12, "\(questions)")
  }

  @Test func anEdgeBeyondTheReachIsLeftUnresolvedNotGuessed() {
    var probe = Probe(start: shiftedMask(superTruth, left: 40, right: -40), rows: [10], reach: 24)
    _ = runProbe(&probe, truth: superTruth)
    #expect(probe.unresolved.contains(ProbeUnresolved(row: 10, side: .left)))
    #expect(probe.result(updated: "t").rows[10] == [140, 428.3])
  }

  @Test func theWindowStopsAtThePanelsEdge() {
    // a right edge near the panel's last column, and an observer who sees nothing there
    var start = straightMask(height: 4)
    start.rows = Array(repeating: [2900, 3020], count: 4)
    var probe = Probe(start: start, rows: [0])
    var n = 0
    while let q = probe.question, n < 500 {
      #expect(q.column >= 0 && q.column < 3024, "asked column \(q.column)")
      probe.answer(visible: false)
      n += 1
    }
    #expect(probe.isFinished && probe.unresolved.contains(ProbeUnresolved(row: 0, side: .right)))
  }

  /// As on a real panel (2026-11-04): a deep lower corner whose bottom row is about 28 px in, probed from the
  /// reported rectangle with a 16 px corner. One widening to twice the window left that row's right edge unresolved
  /// and the seed refused; extending the window places it.
  @Test func aDeepCornerFromTheReportedRectangleSeeds() {
    let truth = cornerTruth(exponent: 2, radius: 36, height: 64, left: 1330, right: 1700)
    let start = probeStart(
      reported: reportedNotchOnMac17, model: "Mac17,2", panelWidth: 3024, panelHeight: 1964, radius: 16)
    let rows = defaultProbeRows(start)
    var probe = Probe(start: start, rows: rows)
    _ = runProbe(&probe, truth: truth)
    #expect(probe.unresolved.isEmpty, "\(probe.unresolved)")
    #expect(probe.seedProblems(updated: "test").isEmpty, "\(probe.seedProblems(updated: "test"))")
    let err = worstEdgeError(probe.result(updated: "test"), truth, rows: rows)
    #expect(err <= 0.5, "worst \(err)")
    var short = Probe(start: start, rows: rows, reach: 16)
    _ = runProbe(&short, truth: truth)
    #expect(!short.unresolved.isEmpty, "the old reach of 16 px can't place the bottom row")
  }

  /// The start radius follows the notch's height, and on the real panel's corner (rows 50 to 62 from its probe)
  /// starts each corner row closer than a quarter of the height did.
  @Test func theStartRadiusMatchesARealCorner() {
    #expect(probeStartRadius(height: 64) == 20)
    // probe answers on a MacBook Pro panel (2026-11-04): left edge inset from the straight side, by row
    let measured: [(row: Int, inset: Double)] = [(50, 1), (56, 4), (60, 8), (62, 13)]
    func worst(_ radius: Double) -> Double {
      let start = probeStart(
        reported: reportedNotchOnMac17, model: "Mac17,2", panelWidth: 3024, panelHeight: 1964, radius: radius)
      return measured.map { abs(start.rows[$0.row][0] - 1330 - $0.inset) }.max()!
    }
    #expect(worst(probeStartRadius(height: 64)) < worst(16), "\(worst(probeStartRadius(height: 64))) vs \(worst(16))")
    #expect(worst(probeStartRadius(height: 64)) <= 2)
  }
}

@Suite struct AreaResamplingTests {
  @Test func atThePanelsOwnSizeTheAreaMaskIsTheAlpha() {
    let fm = framebufferMask(tinyMask, width: 40, height: 30)
    #expect(
      fm?.exact == true && fm?.bounds == maskBounds(tinyMask)
        && fm?.alpha == maskAlpha(tinyMask, bounds: rect(10, 0, 20, 3)))
  }

  @Test func handMadeMaskDownscaledTwoToOne() throws {
    let handMade = RowMask(
      model: "Test1,1", panelWidth: 40, panelHeight: 30,
      rows: Array(repeating: [10.5, 30], count: 10) + [[10.5, 30, 0.5]], source: "test", updated: "")
    let half = try #require(framebufferMask(handMade, width: 20, height: 15))
    #expect(alphaAt(half, 8, 3) == 255)
    #expect(alphaAt(half, 0, 0) == 0 && alphaAt(half, 4, 0) == 0)
    #expect(alphaAt(half, 5, 3) == 191)
    #expect(alphaAt(half, 5, 5) == 48)
  }

  @Test func symmetricMaskStaysSymmetricWhenScaled() throws {
    let symmetric = RowMask(
      model: "Test1,1", panelWidth: 40, panelHeight: 30,
      rows: Array(repeating: [10.5, 29.5], count: 10) + [[10.5, 29.5, 0.5]], source: "test", updated: "")
    let sym = try #require(framebufferMask(symmetric, width: 20, height: 15))
    let mirrored = (sym.bounds.x..<sym.bounds.maxX).allSatisfy { x in
      (0..<sym.bounds.height).allSatisfy { y in alphaAt(sym, x, y) == alphaAt(sym, 19 - x, y) }
    }
    #expect(mirrored)
  }

  @Test(.enabled(if: savedShotMask != nil, "set NOTCHATLAS_SHOT_MASK to a Shot mask file"))
  func savedMaskMatchesAlphaAndConservesArea() throws {
    let saved = try #require(savedShotMask)
    let native = framebufferMask(saved, width: saved.panelWidth, height: saved.panelHeight)
    #expect(native?.alpha == maskAlpha(saved, bounds: maskBounds(saved)!) && native?.exact == true)
    for (w, h) in [(3456, 2234), (2560, 1664), (1800, 1169), (6048, 3928)] {
      let fm = try #require(framebufferMask(saved, width: w, height: h))
      let want = panelArea(saved) * Double(w) / Double(saved.panelWidth) * Double(h) / Double(saved.panelHeight)
      let got = fm.alpha.reduce(0) { $0 + Double($1) } / 255
      #expect(abs(got - want) / want < 0.005, "\(w)×\(h): got \(got), want \(want)")
    }
  }
}

@Suite struct ConfidenceTests {
  func decodedWithoutConfidence(_ source: String) -> RowMask? {
    RowMask.decodeShot(
      Array(
        #"{"model": "Test1,1", "panelWidth": 40, "panelHeight": 30, "rows": [[10, 30]], "source": "\#(source)", "updated": "", "version": 1}"#
          .utf8))
  }

  @Test func inferredFromSource() {
    #expect(decodedWithoutConfidence("artwork MacBookPro.png").map(maskConfidence) == "artwork")
    #expect(decodedWithoutConfidence("calibrated by eye on the panel").map(maskConfidence) == "eye")
    #expect(
      decodedWithoutConfidence("the notch macOS reports, corners approximate").map(maskConfidence) == "approximate")
    #expect(decodedWithoutConfidence("probe on the panel").map(maskConfidence) == "probe")
  }

  @Test func recordedConfidenceSurvivesAndWins() throws {
    var recorded = tinyMask
    recorded.confidence = "camera"
    #expect(maskConfidence(recorded) == "camera")
    #expect(RowMask.decodeShot(try recorded.shotJSON())?.confidence == "camera")
  }

  @Test func noConfidenceWritesNoField() throws {
    #expect(maskConfidence(tinyMask) == "approximate")
    #expect(!String(decoding: try tinyMask.shotJSON(), as: UTF8.self).contains("confidence"))
  }

  @Test(.enabled(if: savedShotMask != nil, "set NOTCHATLAS_SHOT_MASK to a Shot mask file"))
  func savedMaskIsEye() throws {
    #expect(maskConfidence(try #require(savedShotMask)) == "eye")
  }
}

@Suite struct DiagnosticsTests {
  let circleMask = circleCornerMask(
    model: "Test1,1", panelWidth: 3024, panelHeight: 1964, rect: rect(1320, 0, 384, 64), radius: 20)

  @Test func circleFits() throws {
    let d = try #require(notchDiagnostics(circleMask))
    #expect(abs(d.left.radius - 20) <= 0.1 && abs(d.right.radius - 20) <= 0.1, "\(d.left.radius) \(d.right.radius)")
    #expect(d.left.rms < 0.05 && d.right.rms < 0.05)
    #expect(d.asymmetryMax < 1e-9 && d.monotonic)
    // a circle sampled per row already has second differences near 1.07 px at the tangent: the baseline
    #expect(abs(d.maxSecondDifference - 1.07) < 0.05, "\(d.maxSecondDifference)")
    var jog = circleMask
    jog.rows[50][0] += 1
    #expect((notchDiagnostics(jog)?.maxSecondDifference ?? 0) > d.maxSecondDifference + 0.5)
  }

  @Test func cornerCutDeeperOnOneSideShowsAsAsymmetry() throws {
    var cut = circleMask
    for y in 40..<64 { cut.rows[y][1] -= 0.5 }
    let d = try #require(notchDiagnostics(cut))
    #expect(abs(d.asymmetryMax - 0.5) < 1e-9 && d.asymmetryRMS > 0)
  }

  @Test func straightMaskHasNoCorner() { #expect(notchDiagnostics(straightMask()) == nil) }

  @Test(.enabled(if: savedShotMask != nil, "set NOTCHATLAS_SHOT_MASK to a Shot mask file"))
  func savedMaskCorners() throws {
    let saved = try #require(savedShotMask)
    let d = try #require(notchDiagnostics(saved))
    #expect(d.monotonic)
    #expect(d.left.radius > 0 && d.right.radius > 0)
  }
}

@Suite struct RowCameraTests {
  let camStart = shiftedMask(camTruth, left: 2, right: -2)

  func worst(_ mask: RowMask, rows: ClosedRange<Int>) -> Double {
    rows.reduce(0.0) {
      max($0, abs(mask.rows[$1][0] - camTruth.rows[$1][0]), abs(mask.rows[$1][1] - camTruth.rows[$1][1]))
    }
  }

  @Test func homographyReprojectsFiducials() throws {
    let found = try findRowFiducials(camPhoto(seed: 1))
    let h = try #require(Homography<PanelPixels, PhotoPixels>.fit(from: camLayout.fiducials, to: found))
    let rms = h.reprojectionRMS(from: camLayout.fiducials, to: found)
    #expect(rms < 0.05, "RMS \(rms)")
  }

  @Test func measurementOnSyntheticPhotos() throws {
    let photos = [camPhoto(seed: 11), camPhoto(seed: 12), camPhoto(seed: 13)]
    let one = try measureRows(
      photos: [photos[0]], start: camStart, bounds: camBounds, rows: 64, panelWidth: 500, panelHeight: 1964,
      model: "Test1,1", updated: "")
    let worstOne = worst(one.mask, rows: 0...61)
    let cornerOne = worst(one.mask, rows: 62...63)
    #expect(worstOne <= 0.15, "rows 0 to 61 worst \(worstOne)")
    #expect(cornerOne <= 0.75, "bottom corner rows worst \(cornerOne)")
    #expect(abs(one.bottom - 64) <= 0.2, "bottom \(one.bottom)")
    let widthError = (one.mask.rows[10][1] - one.mask.rows[10][0]) - (camTruth.rows[10][1] - camTruth.rows[10][0])
    #expect(abs(widthError) <= 0.1, "width off \(widthError)")
    let three = try measureRows(
      photos: photos, start: camStart, bounds: camBounds, rows: 64, panelWidth: 500, panelHeight: 1964,
      model: "Test1,1", updated: "")
    let worstThree = worst(three.mask, rows: 0...61)
    #expect(abs(worstThree - worstOne) <= 0.001, "\(worstThree) against \(worstOne)")
    #expect(three.mask.source == "camera, 3 photos" && three.mask.confidence == "camera")
    #expect(three.homographyRMS.allSatisfy { $0 < 0.05 })
  }

  @Test func coveredFiducialReturnsCountError() {
    #expect(throws: MeasureError.fiducials(found: 9, expected: 10)) {
      try measureRows(
        photos: [camPhoto(seed: 21, hide: 3)], start: camStart, bounds: camBounds, rows: 64, panelWidth: 500,
        panelHeight: 1964, model: "Test1,1", updated: "")
    }
  }
}
