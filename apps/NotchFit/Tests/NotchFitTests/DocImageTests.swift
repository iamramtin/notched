import AppKit
import CoreGraphics
import Foundation
import ImageIO
import NotchFitCore
import NotchedCore
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotchFit

/// The folder `NOTCHED_DOC_IMAGES` names, where `scripts/docs-images.sh` collects the pictures the documentation shows.
/// The tests below do nothing when it is not set.
private let docImageFolder: URL? = ProcessInfo.processInfo.environment["NOTCHED_DOC_IMAGES"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

/// Writes `image` as a PNG named `name` in `docImageFolder`, with no metadata, so the same view gives the same bytes.
private func writeDocImage(_ image: CGImage, _ name: String) throws {
  let folder = try #require(docImageFolder)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let url = folder.appendingPathComponent(name)
  let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
  CGImageDestinationAddImage(out, image, nil)
  #expect(CGImageDestinationFinalize(out))
}

/// A simulated housing over the dots: the outline's grey, the dots, then the housing in black on top, as the panel
/// hides everything behind the notch. The housing is fixed, and the fit moves against it.
private struct HousingPicture: View {
  let housing: HandFit
  let fit: HandFit
  let caption: String
  /// Points per panel pixel: the lower left corner is shown at 8 times its size.
  static let pointsPerPixel = 8.0
  /// The window on the housing's lower left corner, in panel pixels: 40 wide and 44 tall.
  static let window = CGSize(width: 40, height: 44)

  var body: some View {
    let k = Self.pointsPerPixel
    let originX = housing.left - 8
    let originY = housing.depth - 36
    let size = CGSize(width: Self.window.width * k, height: Self.window.height * k)
    VStack(spacing: 8) {
      Canvas { context, _ in
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x - originX) * k, y: (y - originY) * k) }
        func path(_ fit: HandFit) -> Path {
          var path = Path()
          for (i, v) in fit.shape.contour(step: 0.5).enumerated() {
            let pt = p(v.x, v.y)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
          }
          path.closeSubpath()
          return path
        }
        context.fill(path(fit), with: .color(Palette.slack))
        for d in fit.dots {
          let origin = p(Double(d.column), Double(d.row))
          context.fill(Path(CGRect(origin: origin, size: CGSize(width: k, height: k))), with: .color(Palette.ring))
        }
        context.fill(path(housing), with: .color(.black))
      }
      .frame(width: size.width, height: size.height)
      .clipped()
      .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.12)))
      Text(caption).font(.system(size: 12)).foregroundStyle(Color.white)
    }
  }
}

/// Pictures for the documentation, written only when `NOTCHED_DOC_IMAGES` is set.
@Suite(.enabled(if: docImageFolder != nil, "set NOTCHED_DOC_IMAGES to write the documentation's pictures"))
struct DocImageTests {
  @MainActor
  private func render<V: View>(_ view: V) throws -> CGImage {
    // no animation, so a numeric text or a held key is drawn at its end value and not part way through
    let renderer = ImageRenderer(
      content: view.padding(20).transaction {
        $0.animation = nil
        $0.disablesAnimations = true
      })
    renderer.scale = 2
    return try #require(renderer.cgImage)
  }

  /// `view` drawn by AppKit into a bitmap with the CPU, in a window that is never shown. ImageRenderer's pixels for the
  /// cards differ by one here and there from one process to the next; this path gives the same bytes every time.
  @MainActor
  private func renderOnTheCPU<V: View>(_ view: V) throws -> CGImage {
    _ = NSApplication.shared
    let host = NSHostingView(
      rootView: view.padding(20).transaction {
        $0.animation = nil
        $0.disablesAnimations = true
      })
    host.frame = CGRect(origin: .zero, size: host.fittingSize)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    return try #require(rep.cgImage)
  }

  /// All the pictures in one test, in a fixed order: tests run in any order, and the order the views are first drawn in
  /// can change a pixel here and there.
  @Test @MainActor func writesThePictures() throws {
    try writeCards()
    try writeFits()
  }

  /// The HUD in the Box, Corners, and Detail stages and the Review card, as on the Mac17,2 test display.
  @MainActor private func writeCards() throws {
    let cards = RenderTests()
    for (stage, name) in [
      (Stage.box, "notchfit-hud.png"), (.corners, "notchfit-corners.png"), (.detail, "notchfit-detail.png"),
    ] {
      try writeDocImage(try renderOnTheCPU(HUDCard(hud: cards.staged(stage).hud)), name)
    }
    let review = cards.staged(.review)
    let context = ReviewContext(
      display: "Built-in Retina Display · Mac17,2 · 1512 × 982 pt (default size)",
      seedPath: "~/Library/Application Support/Notched Measure/seeds/Mac17,2-3024x1964.json",
      previousName: "Mac17,2-3024x1964.previous.json")
    try writeDocImage(try renderOnTheCPU(ReviewCard(session: review, context: context)), "notchfit-review.png")
  }

  /// One fixed housing and three fits against it: a pixel too big, snug, and a pixel too small.
  @MainActor private func writeFits() throws {
    var big = docSession()
    let wide = big.fit
    _ = big.press(.left)
    let snug = big.fit
    _ = big.press(.left)
    let small = big.fit
    let row = HStack(alignment: .top, spacing: 24) {
      HousingPicture(housing: snug, fit: wide, caption: "1 px too big: grey shows")
      HousingPicture(housing: snug, fit: snug, caption: "Snug: dots touch the housing")
      HousingPicture(housing: snug, fit: small, caption: "1 px too small: side dots hidden")
    }
    .padding(12)
    .background(Color(white: 0.12))
    try writeDocImage(try render(row), "notchfit-dots.png")
  }
}

/// The session the app tests use, on the Mac17,2 display's reported rectangle.
private func docSession() -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: false, seedUnread: false)
}
