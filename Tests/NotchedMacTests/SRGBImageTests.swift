import CoreGraphics
import Foundation
import ImageIO
import NotchedCore
import NotchedDesign
import NotchedMac
import NotchedTestSupport
import Testing

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()
private let writing = ProcessInfo.processInfo.environment["NOTCHED_WRITE_VECTORS"] == "1"

private func temporary(_ data: Data) throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("notched-\(UUID().uuidString).png")
  try data.write(to: url)
  return url
}

/// Decoding through ImageIO into 8-bit sRGB, alpha not premultiplied.
@Suite struct SRGBImageTests {
  /// A 4×2 picture of distinct opaque colours.
  static let swatches = SRGBImage(
    width: 4, height: 2,
    rgba: [
      255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 0, 0, 0, 255,
      255, 255, 255, 255, 128, 128, 128, 255, 200, 100, 50, 255, 10, 20, 30, 255,
    ])

  @Test func sRGBPixelsReadBackExactly() throws {
    let url = try temporary(pngData(Self.swatches))
    defer { try? FileManager.default.removeItem(at: url) }
    let image = try loadSRGBImage(url)
    #expect(image.width == 4 && image.height == 2)
    #expect(image.rgba == Self.swatches.rgba)
    #expect(
      image.sourceColorSpace == "kCGColorSpaceSRGB",
      "\(image.sourceColorSpace)")
  }

  @Test func theSameBytesWithoutAProfileAreReadAsSRGB() throws {
    let url = try temporary(untagged(pngData(Self.swatches)))
    defer { try? FileManager.default.removeItem(at: url) }
    let image = try loadSRGBImage(url)
    #expect(image.rgba == Self.swatches.rgba)
    #expect(image.sourceColorSpace == SRGBImage.untagged)
  }

  @Test func displayP3IsConvertedToSRGB() throws {
    let tagged = pngData(Self.swatches, colorSpace: .displayP3)
    let url = try temporary(tagged)
    defer { try? FileManager.default.removeItem(at: url) }
    let image = try loadSRGBImage(url)
    #expect(image.sourceColorSpace.contains("P3"), "\(image.sourceColorSpace)")
    for (a, b) in zip(image.rgba, Self.swatches.rgba) { #expect(abs(Int(a) - Int(b)) <= 4) }
    // stored as P3 numbers, sRGB red is not 255, 0, 0
    let raw = try temporary(untagged(tagged))
    defer { try? FileManager.default.removeItem(at: raw) }
    let asIs = try loadSRGBImage(raw)
    #expect(Array(asIs.rgba[0..<3]) != [255, 0, 0])
    #expect(asIs.sourceColorSpace == SRGBImage.untagged)
  }

  @Test func alphaIsNotPremultiplied() throws {
    let half = SRGBImage(width: 2, height: 1, rgba: [200, 100, 50, 128, 10, 20, 30, 0])
    let url = try temporary(pngData(half))
    defer { try? FileManager.default.removeItem(at: url) }
    let image = try loadSRGBImage(url)
    #expect(image.rgba[3] == 128 && image.rgba[7] == 0)
    for c in 0..<3 { #expect(abs(Int(image.rgba[c]) - Int(half.rgba[c])) <= 2, "channel \(c): \(image.rgba[c])") }
  }

  @Test func notAPictureIsAFileError() throws {
    let url = try temporary(Data("not a picture".utf8))
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(throws: NotchedError.self) { try loadSRGBImage(url) }
    #expect(throws: NotchedError.self) { try loadSRGBImage(url.appendingPathExtension("missing")) }
  }
}

/// The one committed picture: the seed outline as a PNG, regenerated at test time and compared byte for byte.
@Suite struct OutlinePictureVectorTests {
  @Test func theCommittedPictureIsWhatTheFixtureWritesAndTracesToTheOutline() throws {
    let profile = try loadProfile(atPath: root.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
    let generated = untagged(pngData(picture(of: [profile.polygon], width: 1800, height: 80)))
    let url = root.appendingPathComponent("vectors/shape-outline-synthetic.png")
    if writing {
      try generated.write(to: url)
      return
    }
    let stored = try #require(FileManager.default.contents(atPath: url.path), "missing shape-outline-synthetic.png")
    #expect(stored == generated, "shape-outline-synthetic.png differs from what the fixture writes")
    let image = try loadSRGBImage(url)
    let trace = try traceInk(image, ink: InkColor(hex: "000000"), tolerance: 16)
    // the seed's stair-stepped corners are cut by up to half a pixel
    #expect(hausdorff([trace.loop], [profile.polygon]) <= 0.5)
  }
}
