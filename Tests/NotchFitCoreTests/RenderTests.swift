import Foundation
import NotchFitCore
import NotchedCore
import Testing

@Suite struct RasterTests {
  private let window = PixelRect(x: 1100, y: 0, width: 824, height: 200)

  private func pixel(_ rgba: [UInt8], _ column: Int, _ row: Int) -> [UInt8] {
    let i = ((row - window.y) * window.width + (column - window.x)) * 4
    return Array(rgba[i..<i + 4])
  }

  @Test func theGridIsOneFramebufferPixelPerPanelPixel() {
    let f = fit(corner: 20)
    let rgba = f.raster(window: window, apronDistance: 48)
    #expect(rgba.count == 824 * 200 * 4)
    // dots are exactly the dot pixels, in gold, in columns 1327 and 1696 beside the sides
    #expect(pixel(rgba, 1327, 10) == FitColour.dot && pixel(rgba, 1696, 10) == FitColour.dot)
    let gold = (0..<rgba.count / 4).filter { Array(rgba[$0 * 4..<$0 * 4 + 4]) == FitColour.dot }
    #expect(gold.count == f.dots.count)
  }

  @Test func greyInsideBlackAroundClearBeyond() {
    let f = fit(corner: 20)
    let rgba = f.raster(window: window, apronDistance: 48)
    #expect(pixel(rgba, 1512, 30) == FitColour.slack)
    #expect(pixel(rgba, 1328, 30) == FitColour.slack)
    #expect(pixel(rgba, 1320, 30) == FitColour.apron)
    #expect(pixel(rgba, 1700, 30) == FitColour.apron)
    #expect(pixel(rgba, 1512, 64 + 20) == FitColour.apron)
    #expect(pixel(rgba, 1512, 64 + 60) == [0, 0, 0, 0])
    #expect(pixel(rgba, 1328 - 60, 30) == [0, 0, 0, 0])
  }

  @Test func theApronMeetsTheTopEdgeWithASmallShoulder() {
    let f = fit(corner: 20)
    let apron = f.apron(distance: 48)
    #expect(apron.shoulder == 24)
    #expect(apron.contains(x: 1328 - 48 - 10, y: 1))  // the flare gives more room at the top edge
    #expect(!apron.contains(x: 1328 - 48 - 30, y: 1))
    #expect(!apron.contains(x: 1328 - 49, y: 40))
  }

  @Test func blinkingHidesTheDotsAndNothingElse() {
    let f = fit(corner: 20)
    let on = f.raster(window: window, apronDistance: 48)
    let off = f.raster(window: window, apronDistance: 48, dotsVisible: false)
    #expect(on != off)
    #expect(pixel(off, 1327, 10) == FitColour.apron)
    #expect(pixel(off, 1512, 30) == FitColour.slack)
  }

  @Test func theRasterMirrorsAboutTheCentre() {
    let f = fit(corner: 12, shoulder: 5)
    let rgba = f.raster(window: window, apronDistance: 48)
    for row in 0..<110 {
      for column in 1100..<1512 {
        #expect(pixel(rgba, column, row) == pixel(rgba, 3023 - column, row), "\(column),\(row)")
      }
    }
  }
}

@Suite struct HUDTests {
  private func session() -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    return FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true)
  }

  @Test func boxStartsOnWidthWithTheStartNamed() {
    let h = session().hud
    #expect(h.target == "Width, both sides" && h.value == "370 px" && h.step == "1 px a side")
    #expect(h.detail == "start: reported width, recentred · edges 1327 and 1697")
    #expect(h.stages.map(\.state) == [.current, .upcoming, .upcoming, .upcoming, .upcoming])
    #expect(h.caption.isEmpty)
    #expect(h.keys.first == KeyHint(keys: "← →", action: "narrow / widen"))
  }

  /// A session at each stage of both fits: Box to Detail, then Place, Size, and Review of a hole.
  private func everyStage() -> [FitSession] {
    var out: [FitSession] = []
    var s = session()
    for _ in 0..<4 {
      out.append(s)
      _ = s.press(.lock)
    }
    _ = s.press(.refine)
    out.append(s)
    var hole = session()
    _ = hole.press(.mode)
    for _ in 0..<3 {
      out.append(hole)
      _ = hole.press(.lock)
    }
    return out
  }

  @Test func theTrustCaptionIsOnReviewOnly() {
    for s in everyStage() {
      #expect(s.hud.caption == (s.stage == .review ? "hand fit, saves as a seed, below measured" : ""), "\(s.stage)")
    }
  }

  @Test func everyStageHasAGoalAndAFixPerMisfit() {
    let stages = everyStage()
    #expect(Set(stages.map(\.stage)) == Set(Stage.allCases))
    for s in stages {
      let h = s.hud
      #expect(h.goal.hasPrefix("Goal: ") && h.goal.hasSuffix("."), "\(s.stage): \(h.goal)")
      #expect(h.misfits.isEmpty == (s.stage == .review), "\(s.stage)")
      for line in h.misfits { #expect(line.contains("("), "\(s.stage): \(line)") }
    }
  }

  @Test func theHUDShowsTheEdgeNotTheDotColumn() {
    var s = session()
    _ = s.press(.left)
    let h = s.hud
    #expect(h.value == "368 px" && h.detail == "edges 1328 and 1696 · started at 370 px, 1327 to 1697")
  }

  @Test func depthIsTargetedByTheUpDownKeys() {
    var s = session()
    _ = s.press(.down)
    let h = s.hud
    #expect(h.target == "Depth" && h.value == "65 px" && h.detail == "reported 64 px · width 370 px")
    #expect(h.pointerHint.contains("bottom"))
  }

  @Test func cornersSayCircularOrElliptical() {
    var s = session()
    _ = s.press(.lock)
    _ = s.press(.right, shift: true)
    var h = s.hud
    #expect(h.target == "Lower corners, both" && h.value == "4 × 4 px" && h.chips.map(\.selected) == [true, false])
    #expect(h.stages.map(\.state) == [.done, .current, .upcoming, .upcoming, .upcoming])
    _ = s.press(.toggleCorners)
    h = s.hud
    #expect(h.chips.map(\.selected) == [false, true] && h.keys.contains(KeyHint(keys: "E", action: "circular")))
  }

  @Test func shouldersSayWhenAtTheMinimum() {
    var s = session()
    _ = s.press(.lock)
    _ = s.press(.lock)
    #expect(s.hud.value == "0 px" && s.hud.detail.hasPrefix("minimum, 0 px"))
    _ = s.press(.right)
    #expect(s.hud.value == "1 px" && !s.hud.detail.hasPrefix("minimum"))
  }

  @Test func noticesAskTheirQuestions() {
    var s = session()
    _ = s.press(.escape)
    #expect(s.hud.notice?.contains("esc again closes") == true)
    _ = s.press(.other)
    #expect(s.hud.notice == nil)
    for _ in 0..<4 { _ = s.press(.lock) }
    #expect(s.hud.notice?.contains("replaces it") == true)
  }

  @Test func neitherTheHUDNorTheReviewMentionASide() {
    var s = session()
    var texts: [String] = []
    for _ in 0..<4 {
      let h = s.hud
      texts += [h.target, h.value, h.detail, h.pointerHint, h.caption] + h.keys.map(\.action) + h.chips.map(\.title)
      texts += s.reviewRows.flatMap { [$0.label, $0.value, $0.detail] }
      _ = s.press(.lock)
    }
    for t in texts { #expect(!t.lowercased().contains("left") && !t.lowercased().contains("right"), "\(t)") }
  }

  @Test func reviewListsTheFitAndWhatItStartedFrom() {
    var s = session()
    _ = s.press(.left)
    _ = s.press(.lock)
    _ = s.press(.right, shift: true)
    _ = s.press(.lock)
    _ = s.press(.right, shift: true)
    let rows = Dictionary(uniqueKeysWithValues: s.reviewRows.map { ($0.label, $0) })
    #expect(rows["Width"]?.value == "368 px")
    #expect(rows["Width"]?.detail == "edges 1328 and 1696 · started at 370 px, 1327 to 1697")
    #expect(rows["Depth"]?.detail == "as reported")
    #expect(rows["Lower corners"]?.value == "4 × 4 px" && rows["Shoulders"]?.value == "4 px")
    #expect(rows["Reported"]?.detail == "1330 to 1700, centre 1515, as macOS gives it")
    #expect(rows["Centre"]?.value == "1512 px")
  }
}

@Suite struct SeedStoreTests {
  private func folder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("notchfit-\(UUID().uuidString)")
      .appendingPathComponent("Notched/seeds")
  }

  private func profile(_ f: HandFit, date: String = "2026-11-07") throws -> Profile {
    try f.profile(key: testKey, fingerprint: testFingerprint, date: date, contributor: "iamramtin")
  }

  @Test func theFileIsNotchedMeasuresSeedFile() throws {
    let seeds = folder()
    defer { try? FileManager.default.removeItem(at: seeds.deletingLastPathComponent().deletingLastPathComponent()) }
    #expect(seedFileName(testKey) == "Mac17,2-3024x1964.json")
    let support = URL(fileURLWithPath: "/Users/x/Library/Application Support")
    #expect(
      seedsDirectory(applicationSupport: support).path
        == "/Users/x/Library/Application Support/Notched/seeds")
    let url = try saveSeed(try profile(fit(corner: 20)), in: seeds)
    #expect(url == seedURL(testKey, in: seeds))
    #expect(existingSeed(testKey, in: seeds)?.measurements.first?.method == .handFit)
  }

  @Test func theSecondSaveKeepsOnePreviousGeneration() throws {
    let seeds = folder()
    defer { try? FileManager.default.removeItem(at: seeds.deletingLastPathComponent().deletingLastPathComponent()) }
    let a = try profile(fit(corner: 10), date: "2026-11-05")
    let b = try profile(fit(corner: 20), date: "2026-11-06")
    let c = try profile(fit(corner: 30), date: "2026-11-07")
    #expect(!seedFileExists(testKey, in: seeds))
    try saveSeed(a, in: seeds)
    #expect(seedFileExists(testKey, in: seeds))
    let previous = previousURL(of: seedURL(testKey, in: seeds))
    #expect(previous.lastPathComponent == "Mac17,2-3024x1964.previous.json")
    #expect(!FileManager.default.fileExists(atPath: previous.path))
    try saveSeed(b, in: seeds)
    #expect(try loadProfile(atPath: previous.path) == a)
    try saveSeed(c, in: seeds)
    #expect(try loadProfile(atPath: previous.path) == b)
    #expect(existingSeed(testKey, in: seeds) == c)
  }

  @Test func anExistingSeedStartsTheNextFit() throws {
    let seeds = folder()
    defer { try? FileManager.default.removeItem(at: seeds.deletingLastPathComponent().deletingLastPathComponent()) }
    var f = fit(halfWidth: 184, depth: 64, corner: 20)
    f.setShoulder(6)
    try saveSeed(try profile(f), in: seeds)
    let seed = try #require(existingSeed(testKey, in: seeds))
    let start = try #require(HandFit.start(from: seed))
    #expect(start.left == 1328 && start.right == 1696 && start.depth == 64)
    #expect(abs(start.cornerX - 20) <= 1 && abs(start.shoulder - 6) <= 1)
  }
}

@Suite struct GoalDocsTests {
  private func doc(_ name: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent("docs/\(name)"), encoding: .utf8)
  }

  @Test func theDocsUseTheHUDsGoalSentencesAndFixes() throws {
    let measuring = try doc("measuring.md")
    let checking = try doc("checking.md")
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    var notch = FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true)
    var hole = notch
    _ = hole.press(.mode)
    var huds: [HUDContent] = []
    for _ in 0..<4 {
      huds.append(notch.hud)
      _ = notch.press(.lock)
    }
    _ = notch.press(.refine)
    huds.append(notch.hud)
    for _ in 0..<2 {
      huds.append(hole.hud)
      _ = hole.press(.lock)
    }
    for h in huds {
      for text in [h.goal] + h.misfits { #expect(measuring.contains(text), "measuring.md lacks: \(text)") }
    }
    for h in huds.prefix(4) {
      #expect(checking.contains(h.goal), "checking.md lacks: \(h.goal)")
    }
  }
}
