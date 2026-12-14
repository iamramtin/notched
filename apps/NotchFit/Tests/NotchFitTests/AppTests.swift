import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import SwiftUI
import Testing

@testable import NotchFit

/// Mac17,2's built-in display at its default size: 3024 × 1964 px, 1512 × 982 pt, a 185 × 32 pt notch at x 665.
private func display(
  mode: (Int, Int) = (3024, 1964), points: (Double, Double) = (1512, 982), notch: Bool = true, builtIn: Bool = true
) -> DisplayFacts {
  let geometry = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: mode.0, framebufferHeight: mode.1, pointWidth: points.0,
    pointHeight: points.1)
  return DisplayFacts(
    displayID: 1, isMain: true, isBuiltIn: builtIn, name: "Built-in Retina Display",
    key: ProfileKey(
      modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41052),
    fingerprint: Fingerprint(
      reportedNotch: notch ? Rect(x: 665, y: 0, width: 185, height: 32) : nil, scale: geometry.scale),
    geometry: geometry)
}

private func session(replaces: Bool = false, unread: Bool = false) -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: replaces, seedUnread: unread)
}

@Suite struct DisplayVerdictTests {
  @Test func theDefaultSizeWithANotchIsReady() {
    let d = display()
    #expect(DisplayVerdict(displays: [d]) == .ready(d))
  }

  @Test func noBuiltInDisplayIsALidClosed() {
    #expect(DisplayVerdict(displays: []) == .noBuiltInDisplay)
    #expect(DisplayVerdict(displays: [display(builtIn: false)]) == .noBuiltInDisplay)
  }

  @Test func noReportedNotchIsRefused() {
    let d = display(notch: false)
    #expect(DisplayVerdict(displays: [d]) == .noNotch(d))
  }

  @Test func aScaledModeIsRefused() {
    let d = display(mode: (3600, 2338), points: (1800, 1169))
    #expect(DisplayVerdict(displays: [d]) == .scaled(d))
    // a mirrored built-in display at another size is a framebuffer that is not the panel's
    let mirrored = display(mode: (1920, 1080), points: (1920, 1080))
    #expect(DisplayVerdict(displays: [mirrored]) == .scaled(mirrored))
  }

  @Test func theBuiltInDisplayIsFittedWhateverElseIsMain() {
    let external = display(builtIn: false)
    let built = display()
    #expect(DisplayVerdict(displays: [external, built]) == .ready(built))
  }
}

@Suite struct LayoutTests {
  private let layout = FitLayout(geometry: display().geometry)

  @Test func theWindowIsCentredOnThePanelsCentreLine() {
    #expect(layout.widthPixels == 1080 && layout.originX == 972)
    #expect(Double(layout.originX) + Double(layout.widthPixels) / 2 == 1512)
    let frame = layout.frame
    #expect(frame.width == 540 && frame.height == 640 && frame.midX == 756)
    #expect(frame.maxY == 982, "its top edge is the display's")
  }

  @Test func windowPointsMapToPanelPixels() {
    // the window's top-left in AppKit points is (0, 640); a point 100 pt in and 30 pt down
    let p = layout.panelPoint(fromWindow: CGPoint(x: 100, y: 640 - 30))
    #expect(p == Point(x: 972 + 200, y: 60))
    #expect(layout.windowPoint(fromPanel: p) == CGPoint(x: 100, y: 30))
    // the centre line is the window's middle
    #expect(layout.panelPoint(fromWindow: CGPoint(x: 270, y: 640)).x == 1512)
  }

  @Test func theHUDStartsTenPointsUnderTheApron() {
    let start = session().fit
    // depth 64 px and the apron's 24 pt = 48 px: 56 pt, then 10 pt
    #expect(layout.hudTop(for: start) == 66)
  }

  @Test func theBandHoldsTheApronAndAFittedNotch() {
    #expect(layout.bandPixels == 200)
    let fit = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: 185, depth: 64)
    #expect(Double(layout.bandPixels) >= fit.depth + layout.apronPixels)
    #expect(layout.apronPixels == 48)
  }
}

/// The views rendered offscreen at the screen's scale, so a broken layout shows in a test.
@Suite struct RenderTests {
  @MainActor
  func render<V: View>(_ view: V) throws -> CGImage {
    let renderer = ImageRenderer(content: view.padding(20))
    renderer.scale = 2
    return try #require(renderer.cgImage)
  }

  /// The pixel at (x, y) as RGBA.
  func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [Int] {
    let w = image.width
    var data = [UInt8](repeating: 0, count: w * image.height * 4)
    let ctx = try #require(
      CGContext(
        data: &data, width: w, height: image.height, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: image.height))
    let i = (y * w + x) * 4
    return data[i..<i + 4].map(Int.init)
  }

  /// How many pixels are close to `colour`, for finding text and chips.
  func count(_ image: CGImage, near colour: [Int], tolerance: Int = 24) throws -> Int {
    let w = image.width
    var data = [UInt8](repeating: 0, count: w * image.height * 4)
    let ctx = try #require(
      CGContext(
        data: &data, width: w, height: image.height, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: image.height))
    var n = 0
    for i in stride(from: 0, to: data.count, by: 4) {
      if (0..<3).allSatisfy({ abs(Int(data[i + $0]) - colour[$0]) <= tolerance }) && data[i + 3] > 200 { n += 1 }
    }
    return n
  }

  /// Steps a session to `stage` with a few edits, as a person would.
  func staged(_ stage: Stage, unread: Bool = false) -> FitSession {
    var s = session(replaces: true, unread: unread)
    _ = s.press(.left)
    if stage == .detail {
      for _ in 0..<3 { _ = s.press(.lock) }
      _ = s.press(.refine)
      return s
    }
    while s.stage != stage {
      _ = s.press(.lock)
      if s.stage == .corners { _ = s.press(.right, shift: true) }
      if s.stage == .shoulders { _ = s.press(.right, shift: true) }
    }
    return s
  }

  /// The Box stage with an unread seed has the longest detail line, so it is checked too.
  @Test(arguments: [(Stage.box, false), (.corners, false), (.shoulders, false), (.detail, false), (.box, true)])
  @MainActor func theHUDFitsItsCardAndTheWindow(_ stage: Stage, unread: Bool) throws {
    let s = staged(stage, unread: unread)
    #expect(s.hud.detail.contains("could not be rebuilt") == unread, "\(s.hud.detail)")
    let image = try render(HUDCard(hud: s.hud))
    // 380 pt wide at 2×, plus the 20 pt of padding each side
    #expect(image.width == Int((HUDCard.width + 40) * 2))
    let height = Double(image.height) / 2 - 40
    #expect(height > 150 && height < 420, "\(stage) card is \(height) pt tall")
    let layout = FitLayout(geometry: display().geometry)
    #expect(layout.hudTop(for: s.fit) + height <= FitLayout.height)
    // the dark card fills its middle, and the padding around it is clear
    let mid = try pixel(image, image.width / 2, image.height / 2)
    #expect(mid[3] > 200 && mid[0] < 80, "card fill \(mid)")
    #expect(try pixel(image, 4, 4)[3] == 0)
    // the value, in gold, and the selected chip, in the dots' colour, both drawn
    #expect(try count(image, near: [0xe8, 0x96, 0x2e]) > 100)
    #expect(try count(image, near: [0xf6, 0xc2, 0x7a]) > 100)
    try snapshot(image, "notchfit-hud-\(stage)\(unread ? "-unread" : "").png")
  }

  /// Every stage name is drawn in full: the strip's natural width, with every title at its own width, fits the HUD.
  @Test(arguments: [FitKind.notch, .hole])
  @MainActor func everyStageTabFitsTheHUDWidth(_ kind: FitKind) {
    for current in Stage.sequence(for: kind) {
      let sequence = Stage.sequence(for: kind)
      let at = sequence.firstIndex(of: current)!
      let steps = sequence.enumerated().map {
        StageStep(number: $0 + 1, title: $1.title, state: $0 < at ? .done : ($0 == at ? .current : .upcoming))
      }
      let host = NSHostingView(rootView: StageStrip(stages: steps).fixedSize())
      #expect(host.fittingSize.width <= HUDCard.width - 32, "\(kind) at \(current): \(host.fittingSize.width) pt")
    }
  }

  @Test @MainActor func theReviewCardFitsTheWindow() throws {
    let s = staged(.review)
    let context = ReviewContext(
      display: "Built-in Retina Display · Mac17,2 · 1512 × 982 pt (default size)",
      seedPath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.json",
      previousName: "Mac17,2-3024x1964.previous.json")
    let image = try render(ReviewCard(session: s, context: context))
    #expect(image.width == Int((ReviewCard.width + 40) * 2))
    let height = Double(image.height) / 2 - 40
    let layout = FitLayout(geometry: display().geometry)
    #expect(height > 300, "\(height) pt: rows and preview are drawn")
    #expect(layout.hudTop(for: s.fit) + height <= FitLayout.height, "the card is \(height) pt tall")
    #expect(ReviewCard.width <= FitLayout.width)
    try snapshot(image, "notchfit-review.png")
  }

  @Test @MainActor func theOutlinePreviewDrawsTheDotsAtOnePointEightTimes() throws {
    var s = session()
    _ = s.press(.left)
    let image = try render(OutlinePreview(fit: s.fit))
    #expect(abs(image.width - Int((2 * 184 * 0.9 + 12 + 40) * 2)) <= 1)
    #expect(try count(image, near: [0xf6, 0xc2, 0x7a], tolerance: 4) > 200)
    #expect(try count(image, near: [0x55, 0x55, 0x5c], tolerance: 4) > 5000)
  }

  @Test(arguments: [EdgeCase.noNotch, .noBuiltInDisplay, .scaled])
  @MainActor func theEdgeCaseCardsFit(_ edge: EdgeCase) throws {
    let image = try render(EdgeCaseCard(edge: edge))
    #expect(image.width == Int((EdgeCaseCard.width + 40) * 2))
    #expect(Double(image.height) / 2 < 400)
    #expect(try count(image, near: [0xf6, 0xc2, 0x7a]) > 50, "a primary button is drawn")
    try snapshot(image, "notchfit-card-\(edge.tag.replacingOccurrences(of: " ", with: "-")).png")
  }

  @Test @MainActor func theToastIsTheSavedCard() throws {
    let toast = SavedToast(model: "Mac17,2", width: 368, depth: 64)
    #expect(toast.detail == "Mac17,2 · hand fit · 368 × 64 px")
    let image = try render(ToastCard(toast: toast))
    #expect(image.width == Int((ToastCard.width + 40) * 2))
    try snapshot(image, "notchfit-toast.png")
  }

  @Test @MainActor func thePictureHasOneImagePixelPerPanelPixel() throws {
    let layout = FitLayout(geometry: display().geometry)
    var s = session()
    _ = s.press(.left)
    let band = layout.bandRect
    let rgba = s.fit.raster(window: band, apronDistance: layout.apronPixels)
    let image = try #require(makeImage(rgba: rgba, width: band.width, height: band.height))
    #expect(image.width == 1080 && image.height == 200)
    // the dot beside the side's top: panel column 1327, row 10
    let dot = try pixel(image, 1327 - band.x, 10)
    #expect(dot == [0xf6, 0xc2, 0x7a, 255])
    #expect(try pixel(image, 1512 - band.x, 30) == [0x55, 0x55, 0x5c, 255])
    #expect(try pixel(image, 1327 - band.x, 11) == [0xf6, 0xc2, 0x7a, 255], "every pixel along the side")
  }
}
