import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import SwiftUI
import Testing

@testable import NotchFit

private func keyEvent(code: UInt16, characters: String) throws -> NSEvent {
  try #require(
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
}

private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)

private func session() -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  let region = FitLayout(geometry: geometry).holeRegion
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false,
    hole: HoleFit.start(panelWidth: 3024, panelHeight: 1964, reportedDepth: 64, within: region),
    replacesHoleFile: true)
}

@Suite struct KeyMapTests {
  @Test @MainActor func theNewKeys() throws {
    #expect(FitWindowController.key(for: try keyEvent(code: 4, characters: "h")) == .mode)
    #expect(FitWindowController.key(for: try keyEvent(code: 1, characters: "s")) == .sides)
    #expect(FitWindowController.key(for: try keyEvent(code: 48, characters: "\t")) == .nextSide)
  }

  @Test @MainActor func theExistingKeysAreUnchanged() throws {
    let expected: [(UInt16, String, FitKey)] = [
      (123, "", .left), (124, "", .right), (125, "", .down), (126, "", .up), (36, "\r", .lock), (51, "", .back),
      (53, "", .escape), (14, "e", .toggleCorners), (11, "b", .blink), (2, "d", .refine), (0, "a", .other),
    ]
    for (code, characters, key) in expected {
      #expect(FitWindowController.key(for: try keyEvent(code: code, characters: characters)) == key, "\(code)")
    }
  }
}

@Suite struct HoleLayoutTests {
  private let layout = FitLayout(geometry: geometry)

  @Test func theHoleRegionKeepsTheShapeAndItsApronInThePicture() {
    let region = layout.holeRegion
    #expect(region == PixelRect(x: 1020, y: 1, width: 984, height: 151))
    #expect(Double(region.x) - layout.apronPixels >= Double(layout.originX))
    #expect(Double(region.maxX) + layout.apronPixels <= Double(layout.originX + layout.widthPixels))
    #expect(Double(region.maxY) + layout.apronPixels <= Double(layout.bandPixels))
  }

  @Test func theHUDStartsUnderAHolesApron() {
    var s = session()
    _ = s.press(.mode)
    // the default hole's bottom is row 56: 56 + 48 px of apron is 52 pt, then 10 pt
    #expect(s.shapeBottom == 56 && layout.hudTop(bottom: s.shapeBottom) == 62)
    #expect(layout.hudTop(for: s.fit) == layout.hudTop(bottom: s.fit.depth), "a notch is as it was")
  }

  @Test func theDefaultHoleLiesInsideTheRegion() {
    let s = session()
    let region = layout.holeRegion
    #expect(Double(region.x) <= s.hole.left && s.hole.right <= Double(region.maxX))
    #expect(Double(region.y) <= s.hole.top && s.hole.bottom <= Double(region.maxY))
  }

  @Test func theWindowDrawsTheHoleThroughTheSession() throws {
    var s = session()
    _ = s.press(.mode)
    let band = layout.bandRect
    let rgba = s.raster(window: band, apronDistance: layout.apronPixels)
    #expect(rgba.count == band.width * band.height * 4)
    func pixel(_ c: Int, _ r: Int) -> [UInt8] {
      let i = (r * band.width + (c - band.x)) * 4
      return Array(rgba[i..<i + 4])
    }
    // the hole's middle is slack grey; the dot left of its middle row is gold
    #expect(pixel(1512, 32) == FitColour.slack)
    #expect(pixel(Int(s.hole.left) - 1, 32) == FitColour.dot)
    #expect(s.marks.count == 1)
  }
}

@Suite struct HoleRenderTests {
  @MainActor
  func render<V: View>(_ view: V) throws -> CGImage {
    let renderer = ImageRenderer(content: view.padding(20))
    renderer.scale = 2
    return try #require(renderer.cgImage)
  }

  private func atStage(_ locks: Int) -> FitSession {
    var s = session()
    _ = s.press(.mode)
    for _ in 0..<locks { _ = s.press(.lock) }
    return s
  }

  @Test(arguments: [0, 1]) @MainActor func theHoleHUDFitsItsCardAndTheWindow(_ locks: Int) throws {
    let s = atStage(locks)
    let image = try render(HUDCard(hud: s.hud))
    #expect(image.width == Int((HUDCard.width + 40) * 2))
    let height = Double(image.height) / 2 - 40
    #expect(height > 150 && height < 420, "\(s.stage) card is \(height) pt tall")
    #expect(FitLayout(geometry: geometry).hudTop(bottom: s.shapeBottom) + height <= FitLayout.height)
    try snapshot(image, "notchfit-hud-hole-\(s.stage).png")
  }

  @Test @MainActor func theHoleReviewCardFitsTheWindow() throws {
    let s = atStage(2)
    #expect(s.stage == .review)
    let context = ReviewContext(
      display: "Built-in Retina Display · Mac17,2 · 1512 × 982 pt (default size)",
      seedPath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.json",
      previousName: "Mac17,2-3024x1964.previous.json",
      holePath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.hole.json",
      holePreviousName: "Mac17,2-3024x1964.hole.previous.json")
    let image = try render(ReviewCard(session: s, context: context))
    #expect(image.width == Int((ReviewCard.width + 40) * 2))
    let height = Double(image.height) / 2 - 40
    #expect(height > 250, "\(height) pt: rows and preview are drawn")
    #expect(FitLayout(geometry: geometry).hudTop(bottom: s.shapeBottom) + height <= FitLayout.height, "\(height) pt")
    try snapshot(image, "notchfit-review-hole.png")
  }

  @Test @MainActor func theHolePreviewDrawsTheDots() throws {
    let s = atStage(0)
    let image = try render(HolePreview(hole: s.hole))
    #expect(image.width == Int((48 * 1.25 + 12 + 40) * 2))
  }

  @Test @MainActor func theHoleToastSaysItIsNotTheSeed() throws {
    let toast = SavedToast(model: "Mac17,2", width: 24, depth: 24, hole: true)
    #expect(toast.title == "Hole fit saved" && toast.tag == "Hole")
    #expect(toast.detail == "Mac17,2 · hand fit, hole · 24 × 24 px")
    #expect(toast.note.contains("never as the display's seed"))
    let notch = SavedToast(model: "Mac17,2", width: 368, depth: 64)
    #expect(notch.title == "Seed saved" && notch.note == SavedToast.note && notch.tag == "Seed")
    _ = try render(ToastCard(toast: toast))
  }
}
