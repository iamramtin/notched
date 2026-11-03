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
