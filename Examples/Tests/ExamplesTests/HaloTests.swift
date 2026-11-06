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

    // the window over frame(padding: 64), (1264, 0, 496, 128) px, at 2 px per point: one image pixel per panel pixel
    #expect(image.width == 496 && image.height == 128)
    let px = try Pixels(image)
    let back = scheme == .dark ? 31 : 235
    func isBackdrop(_ p: [Int]) -> Bool { p[0...2].allSatisfy { abs($0 - back) <= 2 } }
    #expect(isBackdrop(px[4, 4]), "the corner away from the ring: \(px[4, 4])")
    // panel x 1706, 10 px right of the outline, between the ring's 6 and 14 px offsets
    let ring = px[1706 - 1264, 20]
    #expect(
      zip(ring, [0x5b, 0x3f, 0xc4, 255]).allSatisfy { abs($0 - $1) <= 3 }, "the ring is Notched's purple: \(ring)")
    // panel x 1716, 20 px right of the outline and 6 px beyond the ring: the glow, lighter on a dark background
    let glow = px[1716 - 1264, 20]
    #expect(glow[2] > glow[1] + 10 && !isBackdrop(glow), "the glow: \(glow)")
    // over the dark backdrop only the lighter tint lifts green this far; the purple itself adds under 10
    #expect(scheme == .dark ? glow[1] >= back + 15 : glow[1] < back - 15, "the glow's tint: \(glow)")
    #expect(px[1512 - 1264, 30][0...2].allSatisfy { $0 < 8 }, "inside the notch: \(px[248, 30])")
    // the caption, centred under the ring in the bottom rows
    var caption = 0
    for y in 100..<128 { for x in 150..<346 where !isBackdrop(px[x, y]) { caption += 1 } }
    #expect(caption > 300, "\(caption) caption pixels")
  }
}
