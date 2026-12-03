import CoreGraphics
import Foundation
import NotchedCore
import NotchedDesign
import NotchedMac
import NotchedSwiftUI
import SwiftUI
import Testing

@testable import NotchHalo

/// The built-in display of the synthetic profile: a 3024×1964 panel at 1512×982 pt, reporting a 184×32 pt notch at
/// x 664 pt, the synthetic outline's own bounds.
private func display() -> DisplayFacts {
  let geometry = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
    pointHeight: 982)
  return DisplayFacts(
    displayID: 1, isMain: true, isBuiltIn: true, name: "Test display",
    key: ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227),
    fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2), geometry: geometry)
}

private func measured() throws -> Profile { try promoted(try syntheticSeed(), to: .measured, id: "synthetic-measured") }

@Suite struct HaloCaptionTests {
  @Test func aMeasuredProfileShowsItsStatusAndError() throws {
    let notch = try #require(Notch(display: display(), profiles: [try measured()]))
    #expect(caption(notch) == "measured · ±0.3 px")
  }

  @Test func aSeedSaysHowItWasMade() throws {
    var seed = try syntheticSeed()
    seed.measurements = [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "test")]
    let notch = try #require(Notch(display: display(), profiles: [try seed.sealed()], allowSeed: true))
    #expect(caption(notch) == "seed · hand fit")
  }

  @Test func theReportedRectangleSaysSo() throws {
    let none = try #require(Notch(display: display(), profiles: []))
    #expect(caption(none) == "reported rectangle · no profile")
    let seed = try #require(Notch(display: display(), profiles: [try syntheticSeed()]))
    #expect(caption(seed) == "reported rectangle · seed not shown")
  }
}

/// NotchHalo's view rendered offscreen at the window's size over a stand-in for the screen: a flat backdrop with the
/// notch in black.
@Suite struct HaloRenderTests {
  @MainActor
  func render(_ notch: Notch, _ scheme: ColorScheme) throws -> CGImage {
    let window = notch.screenRect(padding: haloPadding)
    let backdrop = scheme == .dark ? Color(white: 0.12) : Color(white: 0.92)
    let ring = try notch.ring(6, 14)
    let view = ZStack {
      backdrop
      DesignShape(notch.outline, frame: notch.frame(padding: haloPadding)).fill(Color.black)
      HaloView(notch: notch, ring: ring)
    }
    .frame(width: window.width, height: window.height)
    .environment(\.colorScheme, scheme)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    return try #require(renderer.cgImage)
  }

  @Test(arguments: [(true, ColorScheme.light), (true, .dark), (false, .light), (false, .dark)])
  @MainActor func rendersTheRingAndCaption(_ isMeasured: Bool, _ scheme: ColorScheme) throws {
    let notch = try #require(Notch(display: display(), profiles: isMeasured ? [try measured()] : []))
    let image = try render(notch, scheme)
    let name = "notch-halo-\(isMeasured ? "measured" : "reported")-\(scheme == .dark ? "dark" : "light").png"
    try snapshot(image, name)

    // the window over frame(padding: 112), (1216, 0, 592, 176) px, at 2 px per point: one image pixel per panel pixel
    let pad = Int(haloPadding)
    #expect(image.width == 368 + 2 * pad && image.height == 64 + pad)
    let px = try Pixels(image)
    let back = scheme == .dark ? 31 : 235
    func isBackdrop(_ p: [Int], within tolerance: Int = 2) -> Bool {
      p[0...2].allSatisfy { abs($0 - back) <= tolerance }
    }
    #expect(isBackdrop(px[4, 4]), "the corner away from the ring: \(px[4, 4])")
    // panel x 1706, 10 px right of the outline, between the ring's 6 and 14 px offsets
    let ring = px[1706 - 1328 + pad, 20]
    #expect(
      zip(ring, [0x5b, 0x3f, 0xc4, 255]).allSatisfy { abs($0 - $1) <= 3 }, "the ring is Notched's purple: \(ring)")
    // panel x 1716, 20 px right of the outline and 6 px beyond the ring: the glow, lighter on a dark background
    let glow = px[1716 - 1328 + pad, 20]
    #expect(glow[2] > glow[1] + 10 && !isBackdrop(glow), "the glow: \(glow)")
    // over the dark backdrop only the lighter tint lifts green this far; the purple itself adds under 10
    #expect(scheme == .dark ? glow[1] >= back + 15 : glow[1] < back - 15, "the glow's tint: \(glow)")
    #expect(px[1512 - 1328 + pad, 30][0...2].allSatisfy { $0 < 8 }, "inside the notch: \(px[296, 30])")

    // the glow fades to nothing before any edge: the left, right, and bottom edges are the backdrop, and no row or
    // column of the render is cut where the glow is still visible
    for x in [0, 1, image.width - 2, image.width - 1] {
      for y in 0..<image.height { #expect(isBackdrop(px[x, y], within: 1), "edge column \(x), row \(y): \(px[x, y])") }
    }
    for y in [image.height - 1] {
      for x in 0..<image.width { #expect(isBackdrop(px[x, y], within: 1), "bottom row, column \(x): \(px[x, y])") }
    }
    // from the ring outwards the glow falls off smoothly: each step from the ring to the edge changes a channel by
    // at most 12, and the sum of the changes is the one fall from the glow to the backdrop
    for (from, to, y) in [(1716 - 1328 + pad, image.width, 20), (pad - 16, 0, 20)] {
      let step = from < to ? 1 : -1
      var last = px[from, y]
      var worst = 0
      var x = from + step
      while x != to {
        worst = max(worst, zip(px[x, y], last).map { abs($0 - $1) }.max()!)
        last = px[x, y]
        x += step
      }
      #expect(worst <= 12, "row \(y) from \(from) towards \(to): largest step \(worst)")
    }
    // below the notch the glow is gone before the caption starts: the column under the ring's middle is the backdrop
    // from 40 px below the ring to the caption's top
    let captionRows = (0..<image.height).filter { y in
      (150..<440).contains { !isBackdrop(px[$0, y], within: 6) } && y > 100
    }
    let top = try #require(captionRows.first, "no caption")
    #expect(top > 64 + 14 + 44, "the caption starts at row \(top), inside the glow")
    for y in (64 + 14 + 44)..<top { #expect((150..<440).allSatisfy { isBackdrop(px[$0, y], within: 3) }, "row \(y)") }
    #expect(captionRows.count > 20, "\(captionRows.count) caption rows")
    #expect(captionRows.last! < image.height - 2, "the caption ends inside the window")
  }

  @Test func describesTheModeAndTheRectangles() throws {
    let notch = try #require(Notch(display: display(), profiles: []))
    #expect(
      describe(notch) == """
        mode: 1512.000 × 982.000 pt, framebuffer 3024 × 1964 px, panel 3024 × 1964 px
        scale: 2.000 framebuffer px per point, 2.000 × 2.000 panel px per point
        reported notch: 184.000 × 32.000 at (664.000, 0.000) pt, top-left origin
        outline bounds: 368.000 × 64.000 at (1328.000, 0.000) panel px
        window: 296.000 × 88.000 at (608.000, 894.000) pt, AppKit global
        """)
  }
}

/// The hand-fit seed the pictures are drawn from: the synthetic outline as a seed, captioned `seed · hand fit` as
/// NotchHalo's command prints it, and not as a measurement.
private func handFitSeed() throws -> Profile {
  var seed = try syntheticSeed()
  seed.measurements = [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "test")]
  return try seed.sealed()
}

/// The widths, in image pixels, of the black housing's gap to the ring on one row: from the housing's left edge to the
/// ring's inner edge on the left, and from the housing's right edge to the ring on the right. The housing's edges are
/// read from `bare`, the same picture without the ring, since the glow lightens the housing's rim. The ring is the
/// purple the caption names, far bluer than the backdrop, the glow, or the housing.
private func ringGaps(_ image: CGImage, bare: CGImage, row: Int) throws -> (left: Int, right: Int) {
  let px = try Pixels(image)
  let plain = try Pixels(bare)
  func isHousing(_ x: Int) -> Bool { plain[x, row][0...2].allSatisfy { $0 < 8 } }
  func isRing(_ x: Int) -> Bool {
    let p = px[x, row]
    return p[2] - p[1] > 60
  }
  let housingLeft = try #require((0..<px.width).first(where: isHousing), "no housing on row \(row)")
  let housingRight = try #require((0..<px.width).last(where: isHousing), "no housing on row \(row)")
  let ringLeft = try #require((0..<housingLeft).last(where: isRing), "no ring left of the housing")
  let ringRight = try #require((housingRight + 1..<px.width).first(where: isRing), "no ring right of the housing")
  return (housingLeft - ringLeft - 1, ringRight - housingRight - 1)
}

/// Pictures for the documentation, written only when `NOTCHED_DOC_IMAGES` names a folder: the ring round a simulated
/// housing, once from the outline that matches it and once from an outline moved 4 px to the left. Both are drawn from
/// the hand-fit seed, so the caption in the picture reads `seed · hand fit`.
@Suite(
  .enabled(
    if: ProcessInfo.processInfo.environment["NOTCHED_DOC_IMAGES"] != nil,
    "set NOTCHED_DOC_IMAGES to write the documentation's pictures"))
struct HaloDocImageTests {
  @MainActor
  private func render(housing: Notch, ring: Notch?) throws -> CGImage {
    let window = housing.screenRect(padding: haloPadding)
    let drawn = try ring?.ring(6, 14)
    let view = ZStack {
      Color(white: 0.12)
      DesignShape(housing.outline, frame: housing.frame(padding: haloPadding)).fill(Color.black)
      if let drawn { HaloView(notch: housing, ring: drawn) }
    }
    .frame(width: window.width, height: window.height)
    .environment(\.colorScheme, .dark)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 4
    return try #require(renderer.cgImage)
  }

  /// A row on the straight side of the notch, 30 panel px below the top edge, at the picture's 2 image px per panel px.
  private let sideRow = 60

  @Test @MainActor func writesTheEvenAndTheUnevenRing() throws {
    let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["NOTCHED_DOC_IMAGES"]))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let seed = try handFitSeed()
    let matching = try #require(Notch(display: display(), profiles: [seed], allowSeed: true))
    var moved = seed
    moved.contour = moved.contour.map { ContourVertex(x: $0.x - 4, y: $0.y, sigma: $0.sigma) }
    let off = try #require(Notch(display: display(), profiles: [try moved.sealed()], allowSeed: true))
    let bare = try render(housing: matching, ring: nil)
    var gaps: [String: (left: Int, right: Int)] = [:]
    for (name, ring) in [("halo-even.png", matching), ("halo-uneven.png", off)] {
      let image = try render(housing: matching, ring: ring)
      gaps[name] = try ringGaps(image, bare: bare, row: sideRow)
      try writePNG(image, to: folder.appendingPathComponent(name))
    }
    // the documentation says: 6 px, which is 12 image px, on each side of the even picture; the outline moved left by
    // 4 px leaves 10 px (20 image px) on the left and 2 px (4 image px) on the right
    let even = try #require(gaps["halo-even.png"])
    let uneven = try #require(gaps["halo-uneven.png"])
    #expect(abs(even.left - 12) <= 2 && abs(even.right - 12) <= 2, "even ring: \(even)")
    #expect(abs(uneven.left - 20) <= 2 && abs(uneven.right - 4) <= 2, "uneven ring: \(uneven)")
    #expect(uneven.left > even.left && uneven.right < even.right, "the uneven ring is wider left, narrower right")
  }
}
