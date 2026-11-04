import CoreGraphics
import Foundation
import ImageIO
import NotchAtlasCore
import NotchAtlasMac
import Testing
import UniformTypeIdentifiers

private func writeImage(_ type: UTType, width: Int, height: Int, value: (Int, Int) -> UInt16) throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent(
    "atlas-\(UUID().uuidString).\(type.preferredFilenameExtension!)")
  var pixels = [UInt16](repeating: 0, count: width * height)
  for y in 0..<height { for x in 0..<width { pixels[y * width + x] = value(x, y) } }
  let space = try #require(CGColorSpace(name: CGColorSpace.linearGray))
  let provider = try #require(CGDataProvider(data: Data(bytes: pixels, count: pixels.count * 2) as CFData))
  let image = try #require(
    CGImage(
      width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 16, bytesPerRow: width * 2, space: space,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageByteOrderInfo.order16Little.rawValue), provider: provider, decode: nil,
      shouldInterpolate: false, intent: .defaultIntent))
  let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
  CGImageDestinationAddImage(dest, image, nil)
  #expect(CGImageDestinationFinalize(dest))
  return url
}

@Suite struct NotchAtlasMacTests {
  @Test func linksCore() {
    #expect(NotchAtlasMac.coreVersion == NotchAtlas.version)
  }

  @Test func sixteenBitLinearTIFFReadsAsLinearValues() throws {
    let url = try writeImage(.tiff, width: 4, height: 2) { x, y in UInt16(x * 16384 + y * 100) }
    let (_, image) = try loadEvidenceImage(url)
    #expect(image.width == 4 && image.height == 2)
    let l = image.luminance
    for x in 0..<4 {
      #expect(abs(Double(l.at(x, 0)) - Double(x * 16384) / 65535) < 2e-3, "x \(x): \(l.at(x, 0))")
    }
  }

  @Test func jpegIsRefusedForReduction() throws {
    let url = try writeImage(.jpeg, width: 8, height: 8) { _, _ in 30000 }
    #expect(throws: AtlasError.self) { try loadEvidenceImage(url) }
    do {
      _ = try loadEvidenceImage(url)
    } catch let e as AtlasError {
      #expect(e.code == .file && e.message.contains("tone curves"))
    }
  }

  @Test func pfmReadsWithoutImageIO() throws {
    let img = LinearImage(channels: [Luma(pixels: [0, 0.25, 0.5, 1], width: 2, height: 2)])
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("atlas-\(UUID().uuidString).pfm")
    try Data(writePFM(img)).write(to: url)
    #expect(try loadEvidenceImage(url).image == img)
  }

  /// Display facts come from Core Graphics and NSScreen, with no Screen Recording permission. On a machine without
  /// displays (a headless runner) the list is empty, which is also valid.
  @Test @MainActor func identifyNeedsNoPermission() {
    for d in activeDisplayFacts() {
      #expect(d.key.panelWidth > 0 && d.key.panelHeight > 0 && d.fingerprint.scale > 0)
      if let n = d.fingerprint.reportedNotch { #expect(n.y == 0 && n.width > 0 && n.height > 0) }
    }
  }
}

@Suite struct StimulusImageTests {
  @Test func linearValuesSurviveTheImage() throws {
    let space = try #require(
      LinearDisplaySpace(screen: CGColorSpace(name: CGColorSpace.displayP3)!, name: "Display P3"))
    let s = Stimulus(
      background: 0.18, primitives: [.rect(Rect(x: 1.5, y: 0, width: 2, height: 1), level: 1)])
    let image = try #require(
      stimulusImage(s, bounds: PixelRect(x: 0, y: 0, width: 5, height: 1), space: space, layout: .assumed))
    let back = try #require(linearValues(image))
    // pixel 1 half covered: 0.18 · 0.5 + 1 · 0.5; pixel 2 covered; pixel 3 half
    let want = [0.18, 0.59, 1, 0.59, 0.18]
    for (a, b) in zip(back, want) { #expect(abs(a - b) < 1e-6, "\(back)") }
  }

  /// A subpixel cut on a stripe boundary turns off exactly the channels on the housing's side: with RGB stripes and the
  /// housing to the left of x = ⅓ in a pixel, red only; with BGR, blue only.
  @Test func subpixelCutTurnsChannelsOff() throws {
    let space = try #require(
      LinearDisplaySpace(screen: CGColorSpace(name: CGColorSpace.displayP3)!, name: "Display P3"))
    let s = Stimulus(
      background: 1, primitives: [],
      cuts: [
        SubpixelCut(normal: Vector(dx: 1, dy: 0), edge: 1 + 1.0 / 3, region: Rect(x: 0, y: 0, width: 3, height: 1))
      ]
    )
    for (layout, lit) in [
      (SubpixelLayout.assumed, [0.0, 1, 1]),
      (
        SubpixelLayout(
          order: .bgr, weights: SubpixelLayout.assumed.weights, apertureWidth: 0.8, apertureHeight: 0.9, verified: false
        ), [1.0, 1, 0]
      ),
    ] {
      let image = try #require(
        stimulusImage(s, bounds: PixelRect(x: 0, y: 0, width: 3, height: 1), space: space, layout: layout))
      let back = try #require(linearChannels(image))
      #expect(back[0].allSatisfy { abs($0) < 1e-6 }, "pixel 0 lies wholly under the housing: \(back[0])")
      for c in 0..<3 { #expect(abs(back[1][c] - lit[c]) < 1e-6, "\(layout.order): \(back[1])") }
      #expect(back[2].allSatisfy { abs($0 - 1) < 1e-6 })
    }
  }

  /// The image converts to the display's encoding through its transfer curve: linear 0.5 encodes above 0.5.
  @Test func linearHalfEncodesThroughTheTransferCurve() throws {
    let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
    let space = try #require(LinearDisplaySpace(screen: p3, name: "Display P3"))
    let image = try #require(linearImage([0.5], width: 1, height: 1, space: space.linear))
    let ctx = try #require(
      CGContext(
        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: p3,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    let byte = ctx.data!.load(as: UInt8.self)
    // the sRGB curve, which Display P3 uses, encodes linear 0.5 as about 188 of 255
    #expect(abs(Int(byte) - 188) <= 2, "\(byte)")
  }
}
