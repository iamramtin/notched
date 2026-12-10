import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import SwiftUI
import Testing

@testable import NotchFit

private let repoRoot = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }

private func vector(_ path: String) throws -> Profile {
  let bytes = try Data(contentsOf: repoRoot.appendingPathComponent("vectors").appendingPathComponent(path))
  return try #require(try validateProfile(bytes: [UInt8](bytes)).profile)
}

private func keyEvent(code: UInt16, characters: String) throws -> NSEvent {
  try #require(
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
}

/// A Mac17,2's built-in display at its default size, with the key of the synthetic seed.
private func display(_ profile: Profile, scale: Double = 2) -> DisplayFacts {
  let key = profile.key
  let geometry = DisplayGeometry(
    panelWidth: key.panelWidth, panelHeight: key.panelHeight, framebufferWidth: key.panelWidth,
    framebufferHeight: key.panelHeight, pointWidth: Double(key.panelWidth) / scale,
    pointHeight: Double(key.panelHeight) / scale)
  return DisplayFacts(
    displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in Retina Display", key: key,
    fingerprint: Fingerprint(reportedNotch: nil, scale: scale), geometry: geometry)
}

@MainActor private func model(_ path: String = "profile-synthetic-seed.json", style: EdgeLineStyle = .crisp) throws
  -> CheckModel
{
  let profile = try vector(path)
  let mode = DisplayMode(width: profile.key.panelWidth, height: profile.key.panelHeight)
  let image = style == .crisp ? try edgeLine(profile, mode: mode) : try edgeLineGlow(profile, mode: mode)
  return CheckModel(
    profile: profile, image: image,
    displayLine: "Built-in Retina Display · Mac17,2 · mode \(mode) (the panel's own) · macOS build 25B78",
    checksPath: "~/Library/Application Support/Notched/checks")
}

@Suite struct CheckKeyMapTests {
  @Test @MainActor func theKeysThatMarkAndMove() throws {
    let expected: [(UInt16, String, CheckKey)] = [
      (3, "f", .fits), (45, "n", .doesNotFit), (5, "g", .gap), (4, "h", .hidden), (2, "d", .doubled),
      (1, "s", .step), (49, " ", .skip), (51, "", .back), (36, "\r", .confirm), (76, "\r", .confirm),
      (53, "", .escape), (0, "a", .other), (123, "", .other),
    ]
    for (code, characters, key) in expected {
      #expect(CheckWindowController.key(for: try keyEvent(code: code, characters: characters)) == key, "\(code)")
    }
  }

  @Test @MainActor func aCapitalLetterIsTheSameKey() throws {
    #expect(CheckWindowController.key(for: try keyEvent(code: 3, characters: "F")) == .fits)
  }
}

@Suite struct CheckWindowTests {
  @Test @MainActor func theWindowIsTheWholePanelInPoints() throws {
    let d = display(try vector("profile-synthetic-seed.json"))
    #expect(CheckWindowController.frame(of: d.geometry) == CGRect(x: 0, y: 0, width: 1512, height: 982))
  }

  @Test @MainActor func theLinePictureIsOneImagePixelPerPanelPixelAndOpaque() throws {
    let m = try model()
    let rgba = edgeCheckPicture(m.image)
    let image = try #require(makeImage(rgba: rgba, width: m.image.width, height: m.image.height))
    #expect(image.width == 3024 && image.height == 1964)
    func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(rgba[(y * 3024 + x) * 4..<(y * 3024 + x) * 4 + 4]) }
    // the top edge, away from the dashed corners: white at full alpha on black
    #expect(pixel(1000, 0) == [255, 255, 255, 255])
    #expect(pixel(1000, 5) == [0, 0, 0, 255])
  }

  @Test @MainActor func theWindowsPictureLayerShowsOneImagePixelOnOnePanelPixelWithNoInterpolation() throws {
    let m = try model()
    let d = display(m.profile)
    let layer = CheckWindowController(display: d, model: m).picture
    #expect(layer.magnificationFilter == .nearest && layer.minificationFilter == .nearest)
    #expect(abs(layer.contentsScale - d.geometry.scale) < 1e-6)
    // the layer's size in points times its scale is the panel in pixels
    #expect(abs(layer.frame.width * layer.contentsScale - Double(d.key.panelWidth)) < 1e-6)
    #expect(abs(layer.frame.height * layer.contentsScale - Double(d.key.panelHeight)) < 1e-6)
    // once drawn, the image is the panel's size: nothing to resample
    let controller = CheckWindowController(display: d, model: m)
    controller.redraw()
    let contents = try #require(controller.picture.contents)
    #expect(CFGetTypeID(contents as CFTypeRef) == CGImage.typeID)
    let image = contents as! CGImage  // swiftlint:disable:this force_cast
    #expect(image.width == d.key.panelWidth && image.height == d.key.panelHeight)
  }

  @Test @MainActor func aKeyMovesThroughTheMarksAndReturnSavesFromTheSummary() throws {
    let m = try model()
    let controller = CheckWindowController(display: display(m.profile), model: m)
    var saved: CheckMarking?
    var closed = false
    controller.onSave = { saved = $0 }
    controller.onClose = { closed = true }
    controller.apply(.confirm)
    #expect(m.marking.phase == .marking && m.marking.current == m.marking.segments.first)
    controller.apply(.doesNotFit)
    controller.apply(.gap)
    for _ in 1..<m.marking.segments.count { controller.apply(.fits) }
    #expect(m.marking.phase == .summary && saved == nil)
    controller.apply(.confirm)
    #expect(saved?.entries.first == VisualCheckEntry(segment: m.marking.segments[0], result: .doesNotFit, misfit: .gap))
    #expect(!closed)
    // once a result is shown, Return closes
    m.result = .saved(path: "~/checks/x.check.json")
    controller.apply(.confirm)
    #expect(closed)
  }

  @Test @MainActor func escapeTwiceClosesAndMarksNothingOnGlow() throws {
    let m = try model(style: .glow)
    let controller = CheckWindowController(display: display(m.profile), model: m)
    var saved = false
    var closed = 0
    controller.onSave = { _ in saved = true }
    controller.onClose = { closed += 1 }
    controller.apply(.fits)
    controller.apply(.confirm)
    #expect(closed == 1 && !saved && m.marking.markedCount == 0, "Return on a glow line only closes")
    controller.apply(.escape)
    controller.apply(.escape)
    #expect(closed == 2)
  }
}

/// The check's cards rendered offscreen, so a broken layout shows in a test.
@Suite struct CheckRenderTests {
  private let rendered = RenderTests()

  @MainActor private func card(_ m: CheckModel) throws -> CGImage { try rendered.render(CheckCard(model: m)) }

  @Test @MainActor func theCardNamesTheProfileItsStatusAndDigest() throws {
    let m = try model()
    #expect(m.header == edgeLineHeader(m.profile) && m.header.contains(m.profile.id))
    #expect(m.header.contains("status seed, not authoritative") && m.header.contains("digest "))
    let image = try card(m)
    #expect(image.width == Int((CheckCard.width + 40) * 2))
    #expect(Double(image.height) / 2 < 982 && Double(image.height) / 2 > 150)
    #expect(try rendered.count(image, near: [0xe8, 0x96, 0x2e]) > 20, "the tag is drawn in gold")
  }

  @Test @MainActor func everyPhaseFitsTheScreen() throws {
    let m = try model("schema-0.5/profile-synthetic-corners.json")
    try snapshot(try card(m), "notchfit-check-looking.png")
    var heights: [Double] = []
    let steps: [CheckKey] = [.confirm, .doesNotFit]
    for key in steps {
      _ = m.marking.press(key)
      heights.append(Double(try card(m).height) / 2 - 40)
    }
    try snapshot(try card(m), "notchfit-check-misfit.png")
    _ = m.marking.press(.step)
    while m.marking.phase == .marking {
      _ = m.marking.press(.fits)
    }
    #expect(m.marking.phase == .summary)
    let summary = try card(m)
    try snapshot(summary, "notchfit-check-summary.png")
    heights.append(Double(summary.height) / 2 - 40)
    m.result = .saved(path: "~/Library/Application Support/Notched/checks/x.check.json")
    heights.append(Double(try card(m).height) / 2 - 40)
    m.result = .failed(reason: "cannot write /nowhere/x.check.json")
    heights.append(Double(try card(m).height) / 2 - 40)
    for h in heights { #expect(h > 100 && h < 600, "\(h) pt") }
  }

  @Test @MainActor func aGlowCardSaysItIsNotForJudging() throws {
    let m = try model(style: .glow)
    #expect(edgeCheckStyleLabel(m.style).contains("not for judging"))
    let image = try card(m)
    // the warning is drawn in the dots' colour, as the crisp card's secondary text is not
    #expect(try rendered.count(image, near: [0xf6, 0xc2, 0x7a]) > 50)
    let crisp = try card(try model())
    #expect(try rendered.count(crisp, near: [0xf6, 0xc2, 0x7a]) < 50)
  }

  @Test @MainActor func aLabelStandsByEachUnmeasuredCornerAndNoneByAMeasuredOne() throws {
    let plain = try model()
    #expect(plain.labels.count == 4 && plain.labels.map(\.corner) == PanelCornerName.allCases)
    let measured = try model("schema-0.5/profile-synthetic-corners.json")
    #expect(measured.labels.map(\.corner) == measured.image.unmeasuredCorners)
    let image = try rendered.render(CornerLabel(label: plain.labels[0]))
    #expect(image.width == Int((CornerLabel.width + 40) * 2))
    #expect(try rendered.count(image, near: [0xb3, 0xb3, 0xb3], tolerance: 40) > 20)
  }

  @Test @MainActor func theWholeScreenLaysOutWithTheCardInTheMiddle() throws {
    let m = try model()
    let renderer = ImageRenderer(
      content: CheckRootView(model: m).frame(width: 1512, height: 982).background(Color.black))
    renderer.scale = 1
    let image = try #require(renderer.cgImage)
    #expect(image.width == 1512 && image.height == 982)
    // the card's fill is in the middle; a corner label's text is near each corner, and the corners themselves are black
    #expect(try rendered.pixel(image, 756, 491)[0] < 80 && rendered.pixel(image, 756, 491)[3] == 255)
    #expect(try rendered.pixel(image, 2, 2) == [0, 0, 0, 255])
    try snapshot(image, "notchfit-check-screen.png")
  }

  @Test(arguments: [0, 1, 2, 3, 4])
  @MainActor func theCheckCardsFitAndNameTheirCause(_ index: Int) throws {
    let profile = try vector("profile-synthetic-seed.json")
    let problem = try #require(
      edgeLineModeProblem(for: DisplayMode(width: 2880, height: 1864), profile: profile))
    let edge = [
      EdgeCase.checkNoBuiltInDisplay, .checkNoProfile(profile.key), .checkScaled(problem.message),
      .checkProblem("--style is soft; use crisp or glow"), .checkNoOSBuild,
    ][index]
    let image = try rendered.render(EdgeCaseCard(edge: edge))
    #expect(image.width == Int((EdgeCaseCard.width + 40) * 2) && Double(image.height) / 2 < 400)
    try snapshot(image, "notchfit-check-card-\(index).png")
    if index == 4 { #expect(edge.title.contains("OS build") && !edge.body.contains("unknown")) }
    if index == 1 { #expect(edge.body.contains(profile.key.modelIdentifier) && edge.body.contains("3024×1964")) }
    if index == 2 {
      #expect(edge.body.contains("2880x1864") && edge.opensDisplaySettings, "the mode is named: \(edge.body)")
    }
  }
}

@Suite struct PanelCornerStageViewTests {
  private let rendered = RenderTests()

  @Test @MainActor func theCornerHUDFitsItsCardAndTheWindow() throws {
    var s = rendered.staged(.shoulders)
    _ = s.press(.lock)
    #expect(s.stage == .panelCorner)
    _ = s.press(.right)
    let image = try rendered.render(HUDCard(hud: s.hud))
    #expect(image.width == Int((HUDCard.width + 40) * 2))
    let height = Double(image.height) / 2 - 40
    #expect(height > 150 && height < 330, "\(height) pt")
    #expect(try rendered.count(image, near: [0xf6, 0xc2, 0x7a]) > 100, "the selected chip")
    try snapshot(image, "notchfit-panel-corner.png")
  }

  @Test func theDotPictureLiesInTheCornersSquareAtOnePixelPerPixel() throws {
    var c = PanelCornerFit(panelWidth: 3024, panelHeight: 1964)
    c.setRadius(24, of: .bottomRight)
    let (window, rgba) = try #require(c.picture(of: .bottomRight, active: true))
    #expect(window == PixelRect(x: 3000, y: 1940, width: 24, height: 24) && rgba.count == 24 * 24 * 4)
    let dots = c.dots(of: .bottomRight)
    let lit = stride(from: 3, to: rgba.count, by: 4).filter { rgba[$0] == 255 }.count
    #expect(lit == dots.count && lit > 0)
    let dim = try #require(c.picture(of: .bottomRight, active: false))
    #expect(stride(from: 3, to: dim.rgba.count, by: 4).allSatisfy { dim.rgba[$0] == 0 || dim.rgba[$0] == 110 })
    #expect(c.picture(of: .topLeft, active: true) == nil, "a skipped corner has no picture")
    let blink = try #require(c.picture(of: .bottomRight, active: true, dotsVisible: false))
    #expect(blink.rgba.allSatisfy { $0 == 0 })
    let image = try #require(makeImage(rgba: rgba, width: 24, height: 24))
    #expect(image.width == 24)
  }
}

@Suite struct RefitKeepsCornersTests {
  @Test @MainActor func aRefitStartsFromTheSeedsCornersAndSavingKeepsThem() throws {
    var fitted = PanelCornerFit(panelWidth: 3024, panelHeight: 1964)
    fitted.setRadius(24, of: .topLeft)
    fitted.setRadius(18, of: .bottomRight)
    var seed = try vector("profile-synthetic-seed.json")
    seed.corners = fitted.corners
    seed = try seed.sealed()
    let stated = PanelCornerFit.start(from: seed)
    #expect(stated.radius(of: .topLeft) == 24 && stated.radius(of: .bottomRight) == 18)
    let geometry = DisplayGeometry(
      panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
      pointHeight: 982)
    let display = DisplayFacts(
      displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in Retina Display", key: seed.key,
      fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2), geometry: geometry)
    let session = AppController.fitSession(
      display: display, notch: Rect(x: 1328, y: 0, width: 368, height: 64),
      notchPoints: Rect(x: 664, y: 0, width: 184, height: 32), existing: seed, existingHole: nil,
      seedFileExists: true, holeFileExists: false)
    #expect(session.panelCorners == stated)
    let saved = try session.profile(
      key: seed.key, fingerprint: display.fingerprint, date: "2026-12-10", contributor: "tester")
    for name in PanelCornerName.allCases where stated.radius(of: name) != nil {
      #expect(saved.corners?[name].measuredCorner != nil, "\(name) is kept")
    }
  }

  @Test @MainActor func aHoleFitStartsFromTheHoleFilesCornersWhenThereIsNoSeed() throws {
    var fitted = PanelCornerFit(panelWidth: 3024, panelHeight: 1964)
    fitted.setRadius(22, of: .bottomLeft)
    var hole = try vector("schema-0.4/profile-synthetic-hole.json")
    hole.schema = Profile.cornersSchemaVersion
    hole.corners = fitted.corners
    hole = try hole.sealed()
    let geometry = DisplayGeometry(
      panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
      pointHeight: 982)
    let display = DisplayFacts(
      displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in Retina Display", key: hole.key,
      fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2), geometry: geometry)
    let session = AppController.fitSession(
      display: display, notch: Rect(x: 1328, y: 0, width: 368, height: 64),
      notchPoints: Rect(x: 664, y: 0, width: 184, height: 32), existing: nil, existingHole: hole,
      seedFileExists: false, holeFileExists: true)
    #expect(session.panelCorners.radius(of: .bottomLeft) == 22)
  }
}
