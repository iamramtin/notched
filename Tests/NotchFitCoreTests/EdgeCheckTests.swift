import Foundation
import NotchFitCore
import NotchedCore
import Testing

private func profile(_ path: String) throws -> Profile {
  let url = packageRoot.appendingPathComponent("vectors").appendingPathComponent(path)
  return try #require(try validateProfile(bytes: [UInt8](try Data(contentsOf: url))).profile)
}

private func image(_ path: String, _ style: EdgeLineStyle = .crisp) throws -> (Profile, EdgeLineImage) {
  let p = try profile(path)
  let mode = DisplayMode(width: p.key.panelWidth, height: p.key.panelHeight)
  return (p, style == .crisp ? try edgeLine(p, mode: mode) : try edgeLineGlow(p, mode: mode))
}

private let mode = VisualCheck.Mode(framebufferWidth: 3024, framebufferHeight: 1964, native: true, scale: 2)

@Suite struct CheckOptionsTests {
  @Test func readsTheCheckFlagsAndNothingElseIsACheck() throws {
    let none = try CheckOptions(arguments: ["--seeds", "/tmp/s"])
    #expect(!none.isCheck && none.style == .crisp && none.seeds == "/tmp/s" && none.profile == nil)
    let all = try CheckOptions(
      arguments: [
        "--check", "--profile", "Mac17,2-x", "--profiles", "/p", "--checks", "/c", "--style", "glow", "--handle", "me",
      ])
    #expect(all.isCheck && all.profile == "Mac17,2-x" && all.profiles == "/p" && all.checks == "/c")
    #expect(all.style == .glow && all.handle == "me")
  }

  @Test func refusesAnUnknownStyleAndAnOptionWithoutAValue() {
    #expect(throws: NotchedError.self) { try CheckOptions(arguments: ["--check", "--style", "soft"]) }
    #expect(throws: NotchedError.self) { try CheckOptions(arguments: ["--check", "--profile"]) }
    #expect(throws: NotchedError.self) { try CheckOptions(arguments: ["--check", "--checks", "--style", "glow"]) }
  }
}

@Suite struct ChooseCheckProfileTests {
  private func folder(with profiles: [Profile]) throws -> String {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("check-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for p in profiles { try Data(try p.fileBytes()).write(to: dir.appendingPathComponent("\(p.id).json")) }
    return dir.path
  }

  @Test func theMostTrustedProfileForTheDisplayWinsAndNoneIsNil() throws {
    let seed = try profile("profile-synthetic-seed.json")
    var measured = seed
    measured.status = .measured
    measured.id = "other"
    #expect(
      try chooseCheckProfile(for: seed.key, displayHasNotch: true, reference: nil, folders: [], published: [seed])?.id
        == seed.id)
    let other = ProfileKey(
      modelIdentifier: "Mac1,1", panelWidth: 1, panelHeight: 1, displayVendor: 1, displayProduct: 1)
    #expect(
      try chooseCheckProfile(for: other, displayHasNotch: true, reference: nil, folders: [], published: [seed]) == nil)
  }

  @Test func aFolderOfSeedsIsReadAndItsProfileIsPreferredToAPublishedOneOfTheSameStatus() throws {
    let seed = try profile("profile-synthetic-seed.json")
    var mine = seed
    mine.id = "my-seed"
    mine = try mine.sealed()
    let dir = try folder(with: [mine])
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let chosen = try chooseCheckProfile(
      for: seed.key, displayHasNotch: true, reference: nil, folders: [dir], published: [seed])
    #expect(chosen?.id == "my-seed")
  }

  @Test func theHoleAndPreviousFilesOfTheSeedsFolderAreNotDrawnOnANotchDisplay() throws {
    let seed = try profile("profile-synthetic-seed.json")
    var notch = seed
    notch.id = "notch-seed"
    notch = try notch.sealed()
    var previous = seed
    previous.id = "notch-previous"
    previous = try previous.sealed()
    var hole = try profile("schema-0.4/profile-synthetic-hole.json")
    hole.key = seed.key
    hole.id = "hole-seed"
    hole = try hole.sealed()
    // the same status and date throughout: the file names alone order them, and `.hole.json` sorts before `.json`
    #expect(hole.status == notch.status && hole.measurements.map(\.date) == notch.measurements.map(\.date))
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("check-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    for (name, p) in [("K.json", notch), ("K.hole.json", hole), ("K.previous.json", previous)] {
      try Data(try p.fileBytes()).write(to: dir.appendingPathComponent(name))
    }
    let onNotch = try chooseCheckProfile(
      for: seed.key, displayHasNotch: true, reference: nil, folders: [dir.path], published: [])
    #expect(onNotch?.id == "notch-seed")
    let onHole = try chooseCheckProfile(
      for: seed.key, displayHasNotch: false, reference: nil, folders: [dir.path], published: [])
    #expect(onHole?.id == "hole-seed")
    try FileManager.default.removeItem(at: dir.appendingPathComponent("K.json"))
    let withoutSeed = try chooseCheckProfile(
      for: seed.key, displayHasNotch: true, reference: nil, folders: [dir.path], published: [])
    #expect(withoutSeed == nil, "a previous copy is never chosen")
  }

  @Test func aReferenceIsAFileOrAnIdAndMustBeForThisDisplay() throws {
    let seed = try profile("profile-synthetic-seed.json")
    let path = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path
    #expect(
      try chooseCheckProfile(for: seed.key, displayHasNotch: true, reference: path, folders: [], published: [])?.id
        == seed.id)
    #expect(
      try chooseCheckProfile(for: seed.key, displayHasNotch: true, reference: seed.id, folders: [], published: [seed])?
        .id == seed.id)
    #expect(throws: NotchedError.self) {
      try chooseCheckProfile(
        for: seed.key, displayHasNotch: true, reference: "no-such-profile", folders: [], published: [seed])
    }
    let other = ProfileKey(
      modelIdentifier: "Mac1,1", panelWidth: 1, panelHeight: 1, displayVendor: 1, displayProduct: 1)
    do {
      _ = try chooseCheckProfile(for: other, displayHasNotch: true, reference: seed.id, folders: [], published: [seed])
      Issue.record("a profile for another display was accepted")
    } catch let e as NotchedError {
      #expect(e.code == .profile && e.message.contains("this display is Mac1,1"))
    }
  }
}

@Suite struct CheckSegmentTests {
  @Test func aNotchHasTheTopEdgeShouldersSidesBottomAndItsMeasuredCorners() throws {
    let (_, plain) = try image("profile-synthetic-seed.json")
    #expect(checkSegments(of: plain).contains(.topEdge) && checkSegments(of: plain).contains(.cutoutBottom))
    #expect(!checkSegments(of: plain).contains(.cornerTopLeft), "an unmeasured corner is not judged")
    let (_, withCorners) = try image("schema-0.5/profile-synthetic-corners.json")
    let names = checkSegments(of: withCorners)
    #expect(names == VisualCheckSegment.allCases.filter(names.contains), "the record's order")
    #expect(names.contains(.cornerTopLeft))
    for corner in withCorners.unmeasuredCorners { #expect(!names.contains(corner.segmentName)) }
  }

  @Test func aHoleHasItsRingAndNoShouldersSidesOrBottom() throws {
    let (_, hole) = try image("schema-0.4/profile-synthetic-hole.json")
    let names = checkSegments(of: hole)
    #expect(names == [.topEdge, .cutoutRing])
  }
}

@Suite struct CheckMarkingTests {
  private let segments: [VisualCheckSegment] = [.topEdge, .shoulderLeft, .cutoutBottom]

  private func marking(judgeable: Bool = true) -> CheckMarking {
    CheckMarking(segments: segments, judgeable: judgeable)
  }

  @Test func eachSegmentTakesFitsDoesNotFitAMisfitOrASkip() {
    var m = marking()
    #expect(m.phase == .looking && m.current == nil)
    #expect(m.press(.confirm) == .none && m.phase == .marking && m.current == .topEdge)
    _ = m.press(.fits)
    #expect(m.current == .shoulderLeft)
    _ = m.press(.doesNotFit)
    #expect(m.phase == .misfit && m.current == .shoulderLeft)
    _ = m.press(.doubled)
    #expect(m.phase == .marking && m.current == .cutoutBottom)
    _ = m.press(.skip)
    #expect(m.phase == .summary && m.current == nil)
    #expect(
      m.entries == [
        VisualCheckEntry(segment: .topEdge, result: .fits),
        VisualCheckEntry(segment: .shoulderLeft, result: .doesNotFit, misfit: .doubled),
        VisualCheckEntry(segment: .cutoutBottom, result: .notChecked),
      ])
    #expect(m.markedCount == 2)
    #expect(m.press(.confirm) == .save)
  }

  @Test func aMisfitIsOptionalAndTheOtherThreeLettersWork() {
    var m = CheckMarking(
      segments: [.topEdge, .shoulderLeft, .shoulderRight, .cutoutSideLeft], judgeable: true)
    _ = m.press(.confirm)
    _ = m.press(.doesNotFit)
    #expect(m.press(.confirm) == .none)
    #expect(m.entries[0] == VisualCheckEntry(segment: .topEdge, result: .doesNotFit))
    for key in [CheckKey.gap, .hidden, .step] {
      _ = m.press(.doesNotFit)
      _ = m.press(key)
    }
    #expect(m.entries.dropFirst().map(\.misfit) == [.gap, .hidden, .step])
  }

  @Test func theMisfitKeysDoNothingOutsideAMisfitQuestion() {
    var m = marking()
    _ = m.press(.confirm)
    for key in [CheckKey.gap, .hidden, .doubled, .step, .confirm, .other] { _ = m.press(key) }
    #expect(m.phase == .marking && m.index == 0 && m.markedCount == 0)
  }

  @Test func backStepsOneAtATimeAndClearsTheMarkItLeaves() {
    var m = marking()
    _ = m.press(.confirm)
    _ = m.press(.fits)
    _ = m.press(.doesNotFit)
    _ = m.press(.back)
    #expect(m.phase == .marking && m.index == 1 && m.entries[1].result == .notChecked)
    _ = m.press(.back)
    #expect(m.index == 0)
    _ = m.press(.back)
    #expect(m.phase == .looking)
    var done = marking()
    _ = done.press(.confirm)
    for _ in 0..<3 { _ = done.press(.fits) }
    #expect(done.phase == .summary)
    _ = done.press(.back)
    #expect(done.phase == .marking && done.index == 2)
  }

  @Test func escapeAsksThenClosesAndAnyOtherKeyResumes() {
    var m = marking()
    #expect(m.press(.escape) == .none && m.confirmingCancel)
    #expect(m.press(.confirm) == .none && !m.confirmingCancel && m.phase == .looking, "the resuming key does no more")
    _ = m.press(.escape)
    #expect(m.press(.escape) == .close)
  }

  @Test func aLineNotForJudgingMarksNothingAndClosesOnReturn() {
    var m = marking(judgeable: false)
    #expect(m.press(.confirm) == .close)
    #expect(m.press(.fits) == .none && m.markedCount == 0)
    var none = CheckMarking(segments: [], judgeable: true)
    #expect(none.press(.confirm) == .close)
  }

  @Test func theRecordIsSealedNamesTheProfileAndLeavesItAlone() throws {
    let seed = try profile("profile-synthetic-seed.json")
    let before = seed
    var m = marking()
    _ = m.press(.confirm)
    _ = m.press(.fits)
    _ = m.press(.doesNotFit)
    _ = m.press(.gap)
    _ = m.press(.fits)
    let record = try m.record(
      of: seed, mode: mode, osBuild: "25B78", handle: "iamramtin", date: "2026-12-10", style: .crisp)
    #expect(record.profileID == seed.id && record.profileDigest == seed.digest && record.display == seed.key)
    #expect(record.osBuild == "25B78" && record.handle == "iamramtin" && record.mode == mode && record.style == .crisp)
    #expect(record.segments == m.entries)
    #expect(seed == before && record.problems(against: seed).isEmpty)
    let report = validateVisualCheck(try record.json)
    #expect(report.ok, "\(report.problems)")
    #expect(VisualCheckFolder.fileName(for: record) == "\(seed.id).2026-12-10.iamramtin.check.json")
  }

  @Test func aGlowRecordMarksNoSegmentEvenIfMarksWerePressed() throws {
    let seed = try profile("profile-synthetic-seed.json")
    var m = marking()
    _ = m.press(.confirm)
    _ = m.press(.fits)
    let record = try m.record(of: seed, mode: mode, osBuild: "25B78", handle: "me", date: "2026-12-10", style: .glow)
    #expect(record.style == .glow && record.segments.allSatisfy { $0.result == .notChecked })
    #expect(validateVisualCheck(try record.json).ok)
    // and a record of a line that was never judgeable
    let blind = try marking(judgeable: false).record(
      of: seed, mode: mode, osBuild: "25B78", handle: "me", date: "2026-12-10", style: .crisp)
    #expect(blind.segments.allSatisfy { $0.result == .notChecked })
  }
}

@Suite struct EdgeCheckPictureTests {
  @Test func theLineIsWhiteOnOpaqueBlackAtItsAlpha() throws {
    let (_, line) = try image("profile-synthetic-seed.json")
    let rgba = edgeCheckPicture(line)
    #expect(rgba.count == line.width * line.height * 4)
    for i in stride(from: 3, to: rgba.count, by: 4) where rgba[i] != 255 {
      Issue.record("pixel \(i / 4) is not opaque")
      break
    }
    for y in 0..<line.height {
      for x in 0..<line.width {
        let a = line.value(x: x, y: y)
        let i = (y * line.width + x) * 4
        let dashed = x < edgeCheckDashReach || x >= line.width - edgeCheckDashReach
        if a == 0 {
          #expect(rgba[i] == 0 && rgba[i + 1] == 0 && rgba[i + 2] == 0)
        } else if !(dashed && (y < edgeCheckDashReach || y >= line.height - edgeCheckDashReach)) {
          #expect(rgba[i] == a && rgba[i + 1] == a && rgba[i + 2] == a, "\(x),\(y)")
        }
      }
    }
  }

  @Test func anUnmeasuredCornerIsDashedAndLabelled() throws {
    let (_, line) = try image("profile-synthetic-seed.json")
    let rgba = edgeCheckPicture(line)
    // along the top edge, inside the dash reach of the top left corner: lit, dark, lit in runs of the dash length
    var pattern: [Bool] = []
    for x in 0..<edgeCheckDashReach { pattern.append(rgba[(0 * line.width + x) * 4] > 0) }
    #expect(pattern.contains(true) && pattern.contains(false))
    #expect(pattern[0] && !pattern[edgeCheckDashLength])
    let labels = unmeasuredCornerLabels(of: line)
    #expect(labels.map(\.corner) == PanelCornerName.allCases)
    #expect(labels[0].text.contains("top left corner") && labels[0].text.contains("not measured"))
    #expect(labels[2].anchor == Point(x: Double(line.width), y: Double(line.height)))
    // a measured corner is not dashed and not labelled
    let (_, corners) = try image("schema-0.5/profile-synthetic-corners.json")
    for label in unmeasuredCornerLabels(of: corners) { #expect(corners.unmeasuredCorners.contains(label.corner)) }
  }

  @Test func theSegmentBeingMarkedIsGoldAndTheRestStayWhite() throws {
    let (_, line) = try image("profile-synthetic-seed.json")
    let plain = edgeCheckPicture(line)
    let lit = edgeCheckPicture(line, highlight: .cutoutBottom)
    var gold = 0
    var changed = 0
    for i in stride(from: 0, to: plain.count, by: 4) where plain[i] != lit[i] || plain[i + 2] != lit[i + 2] {
      changed += 1
      if lit[i] > lit[i + 2] { gold += 1 }
    }
    #expect(changed > 0 && gold == changed, "only line pixels turn gold")
    // the top edge, far from the cut-out, is untouched by marking the bottom
    #expect(lit[(0 * line.width + 100) * 4] == plain[(0 * line.width + 100) * 4])
  }

  @Test func theStyleLabelSaysGlowIsNotForJudging() {
    #expect(edgeCheckStyleLabel(.glow).contains("not for judging"))
    #expect(!edgeCheckStyleLabel(.crisp).contains("not for judging"))
    #expect(VisualCheckSegment.cutoutSideLeft.spoken == "cut-out, left side")
    #expect(VisualCheckMisfit.hidden.seen.contains("missing"))
  }
}

@Suite struct SaveCheckRecordTests {
  private func record(style: EdgeLineStyle = .crisp) throws -> (Profile, VisualCheck) {
    let seed = try profile("profile-synthetic-seed.json")
    var m = CheckMarking(segments: [.topEdge], judgeable: true)
    _ = m.press(.confirm)
    _ = m.press(.fits)
    return (seed, try m.record(of: seed, mode: mode, osBuild: "25B78", handle: "me", date: "2026-12-10", style: style))
  }

  @Test func writesTheNamedFileInTheFolderItCreatesAndKeepsTheLastOne() throws {
    let (_, r) = try record()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("checks-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = try saveCheckRecord(r, in: folder.appendingPathComponent("nested"))
    #expect(url.lastPathComponent == VisualCheckFolder.fileName(for: r))
    #expect(try validateVisualCheck(bytes: [UInt8](try Data(contentsOf: url))).ok)
    #expect(try Data(contentsOf: url) == Data(try r.fileBytes()))
  }

  @Test func neverReplacesAnEarlierRecord() throws {
    let (_, r) = try record()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("checks-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = try saveCheckRecord(r, in: folder)
    let before = try Data(contentsOf: first)
    let second = try saveCheckRecord(r, in: folder)
    let third = try saveCheckRecord(r, in: folder)
    let stem = String(VisualCheckFolder.fileName(for: r).dropLast(".check.json".count))
    #expect(
      [first, second, third].map(\.lastPathComponent) == [
        stem + ".check.json", stem + ".2.check.json", stem + ".3.check.json",
      ])
    #expect(try Data(contentsOf: first) == before)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3)
    #expect(try validateVisualCheck(bytes: [UInt8](try Data(contentsOf: third))).ok)
  }

  @Test func leavesTheProfileFolderAndTheProfileFileAlone() throws {
    let (seed, r) = try record()
    let source = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json")
    let before = try Data(contentsOf: source)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("checks-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    _ = try saveCheckRecord(r, in: folder)
    #expect(try Data(contentsOf: source) == before)
    #expect(try seed.computedDigest() == seed.digest && r.profileDigest == seed.digest)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
  }
}
