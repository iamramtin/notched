import CoreGraphics
import Foundation
import ImageIO
import NotchedCore
import NotchedDesign
import NotchedMac
import NotchedTestSupport
import Testing
import UniformTypeIdentifiers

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

  /// A flat colour, so that a JPEG's compression leaves it within a few levels.
  static let flat = SRGBImage(width: 16, height: 16, rgba: (0..<256).flatMap { _ in [200, 100, 50, 255] as [UInt8] })

  private func read(_ data: Data, as type: String) throws -> SRGBImage {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("notched-\(UUID().uuidString).\(type)")
    try data.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    return try loadSRGBImage(url)
  }

  /// What ImageIO says of a file, for failure messages.
  private func properties(_ data: Data) -> String {
    let source = CGImageSourceCreateWithData(data as CFData, nil)
    let all = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [String: Any]
    return "\(all ?? [:])"
  }

  @Test func aProfileWithNoCoreGraphicsNameRecordsItsOwnName() throws {
    let space = try #require(customRGBSpace(named: "Notched test sRGB"))
    #expect(space.name == nil, "CoreGraphics named the custom profile \(String(describing: space.name))")
    for (type, ext) in [(UTType.png, "png"), (.jpeg, "jpg"), (.tiff, "tiff")] {
      let file = data(Self.flat, as: type, colorSpace: .custom(space))
      let image = try read(file, as: ext)
      #expect(image.sourceColorSpace == "Notched test sRGB", "\(ext): \(image.sourceColorSpace) \(properties(file))")
    }
  }

  @Test func aJPEGWithNoProfileIsReportedAsImageIOGivesItSRGBWithTheSameValues() throws {
    // Written from device RGB, the JPEG carries no profile (it is smaller than one written as sRGB). ImageIO gives it
    // the sRGB profile anyway, so it cannot be told from a tagged one: it is reported as sRGB.
    let untagged = data(Self.flat, as: .jpeg, colorSpace: .device)
    let tagged = data(Self.flat, as: .jpeg)
    #expect(untagged.count < tagged.count, "the untagged JPEG carries a profile")
    let image = try read(untagged, as: "jpg")
    let withProfile = try read(tagged, as: "jpg")
    #expect(image.sourceColorSpace == "kCGColorSpaceSRGB", "\(image.sourceColorSpace) \(properties(untagged))")
    #expect(withProfile.sourceColorSpace == "kCGColorSpaceSRGB", "\(withProfile.sourceColorSpace)")
    #expect(image.rgba == withProfile.rgba)
    for (a, b) in zip(image.rgba, Self.flat.rgba) { #expect(abs(Int(a) - Int(b)) <= 6) }
  }

  @Test func aTIFFWithNoProfileIsUntaggedAndATaggedOneIsNot() throws {
    let image = try read(data(Self.flat, as: .tiff, colorSpace: .device), as: "tiff")
    #expect(image.sourceColorSpace == SRGBImage.untagged, "\(image.sourceColorSpace)")
    #expect(image.rgba == Self.flat.rgba)
    #expect(try read(data(Self.flat, as: .tiff), as: "tiff").sourceColorSpace == "kCGColorSpaceSRGB")
  }

  /// A greyscale picture whose levels are left as they are by a reader that takes grey as sRGB's.
  static let greyLevels: [UInt8] = [0, 40, 128, 200, 255, 90, 10, 170]

  @Test func aGreyscalePNGWithNoColourChunksIsUntaggedAndReadAsSRGBGrey() throws {
    let file = untagged(greyPNG(width: 4, height: 2, levels: Self.greyLevels))
    let image = try read(file, as: "png")
    #expect(image.sourceColorSpace == SRGBImage.untagged, "\(image.sourceColorSpace) \(properties(file))")
    let expected = Self.greyLevels.flatMap { [$0, $0, $0, 255] as [UInt8] }
    #expect(image.rgba == expected, "\(image.rgba)")
  }

  static let palette: [[UInt8]] = [[255, 0, 0], [0, 255, 0], [0, 0, 255], [200, 100, 50]]
  static let paletteIndices: [UInt8] = [0, 1, 2, 3, 3, 2, 1, 0]
  static let paletteRGBA: [UInt8] = paletteIndices.flatMap { (i: UInt8) -> [UInt8] in palette[Int(i)] + [255] }

  @Test func anUntaggedPalettePNGIsUntaggedAndReadAsItsPalette() throws {
    let file = untagged(palettePNG(width: 4, height: 2, palette: Self.palette, indices: Self.paletteIndices))
    let image = try read(file, as: "png")
    #expect(image.sourceColorSpace == SRGBImage.untagged, "\(image.sourceColorSpace) \(properties(file))")
    #expect(image.rgba == Self.paletteRGBA, "\(image.rgba)")
  }

  @Test func aPalettePNGWithAnSRGBChunkIsNotUntagged() throws {
    let file = withSRGBChunk(
      untagged(palettePNG(width: 4, height: 2, palette: Self.palette, indices: Self.paletteIndices)))
    let image = try read(file, as: "png")
    #expect(image.sourceColorSpace == "kCGColorSpaceSRGB", "\(image.sourceColorSpace) \(properties(file))")
    #expect(image.rgba == Self.paletteRGBA, "\(image.rgba)")
  }

  /// A straight-alpha PNG whose pixels are `rgba` numbers in `space`, written from the bytes with no premultiplying.
  private func straightPNGBytes(_ rgba: [UInt8], width: Int, in space: CGColorSpace) -> Data {
    let provider = CGDataProvider(data: Data(rgba) as CFData)!
    let source = CGImage(
      width: width, height: rgba.count / 4 / width, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
      decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let out = NSMutableData()
    let destination = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, source, nil)
    precondition(CGImageDestinationFinalize(destination), "ImageIO could not write the fixture")
    return out as Data
  }

  /// The sRGB bytes of an opaque colour given as Display P3 bytes, by CoreGraphics' own conversion.
  private func sRGBBytes(ofP3 p3: [UInt8]) -> [UInt8] {
    let from = CGColorSpace(name: CGColorSpace.displayP3)!
    let to = CGColorSpace(name: CGColorSpace.sRGB)!
    let color = CGColor(colorSpace: from, components: p3.map { CGFloat($0) / 255 } + [1])!
    let converted = color.converted(to: to, intent: .defaultIntent, options: nil)!
    return (0..<3).map { UInt8(max(0, min(255, (converted.components![$0] * 255).rounded()))) }
  }

  @Test func aDisplayP3PictureAtLowAlphaConvertsItsStraightColour() throws {
    let colours: [[UInt8]] = [[200, 100, 50], [0, 255, 0], [37, 201, 99], [250, 20, 180]]
    let alphas: [UInt8] = [1, 3, 20, 255]
    let rgba = zip(colours, alphas).flatMap { $0 + [$1] }
    let file = straightPNGBytes(rgba, width: 4, in: CGColorSpace(name: CGColorSpace.displayP3)!)
    let image = try read(file, as: "png")
    #expect(image.sourceColorSpace.contains("P3"), "\(image.sourceColorSpace)")
    for (i, colour) in colours.enumerated() {
      let expected = sRGBBytes(ofP3: colour)
      #expect(image.rgba[i * 4 + 3] == alphas[i])
      for c in 0..<3 {
        #expect(
          abs(Int(image.rgba[i * 4 + c]) - Int(expected[c])) <= 1,
          "pixel \(i) channel \(c): \(image.rgba[i * 4 + c]) expected \(expected[c])")
      }
    }
  }

  /// `png` (a palette PNG) with a tRNS chunk of `alphas` after its PLTE chunk.
  private func withTransparency(_ png: Data, alphas: [UInt8]) -> Data {
    var crc: UInt32 = 0xFFFF_FFFF
    for byte in Array("tRNS".utf8) + alphas {
      crc ^= UInt32(byte)
      for _ in 0..<8 { crc = crc & 1 == 1 ? crc >> 1 ^ 0xEDB8_8320 : crc >> 1 }
    }
    crc = ~crc
    let length = UInt32(alphas.count)
    // split up: Swift 6.0 cannot type-check the one-expression form in reasonable time
    let shifts: [UInt32] = [24, 16, 8, 0]
    var chunk: [UInt8] = shifts.map { (shift: UInt32) -> UInt8 in UInt8((length >> shift) & 255) }
    chunk += Array("tRNS".utf8)
    chunk += alphas
    chunk += shifts.map { (shift: UInt32) -> UInt8 in UInt8((crc >> shift) & 255) }
    let bytes = [UInt8](png)
    var i = 8
    while i + 12 <= bytes.count {
      let size = bytes[i..<i + 4].reduce(0) { $0 << 8 | Int($1) }
      i += 12 + size
      if String(decoding: bytes[i - 8 - size..<i - 4 - size], as: UTF8.self) == "PLTE" { break }
    }
    var out = Array(bytes.prefix(i))
    out += chunk
    out += bytes.dropFirst(i)
    return Data(out)
  }

  @Test func aPalettePNGWithLowAlphaTransparencyKeepsItsStraightColour() throws {
    let alphas: [UInt8] = [1, 3, 20, 255]
    let base = palettePNG(width: 4, height: 2, palette: Self.palette, indices: Self.paletteIndices)
    for file in [withTransparency(base, alphas: alphas), untagged(withTransparency(base, alphas: alphas))] {
      #expect(file.range(of: Data("tRNS".utf8)) != nil)
      let image = try read(file, as: "png")
      let expected = Self.paletteIndices.flatMap { (i: UInt8) -> [UInt8] in Self.palette[Int(i)] + [alphas[Int(i)]] }
      #expect(image.rgba == expected, "\(image.rgba) \(properties(file))")
    }
  }

  /// Thrown by a size check in a test, to tell that it was the check that stopped the load.
  private struct TooBig: Error {}

  @Test func theSizeIsOfferedForRefusalBeforeAnyPixelIsDecoded() throws {
    let url = try temporary(pngData(Self.swatches))
    defer { try? FileManager.default.removeItem(at: url) }
    var offered: [[Int]] = []
    let image = try loadSRGBImage(url) { w, h in offered.append([w, h]) }
    #expect(offered == [[4, 2]])
    #expect(image.width == 4)
    #expect(throws: TooBig.self) { try loadSRGBImage(url) { _, _ in throw TooBig() } }
  }

  @Test func aPictureOverTheSizeLimitIsAFileErrorAndNotOfferedToTheSizeCheck() throws {
    // 40000 grey pixels in a row is a few hundred bytes as a PNG, and over the 32768 a side that is read
    let url = try temporary(greyPNG(width: 40000, height: 1, levels: [UInt8](repeating: 7, count: 40000)))
    defer { try? FileManager.default.removeItem(at: url) }
    var offered = false
    let error = try #require(thrownError { _ = try loadSRGBImage(url) { _, _ in offered = true } })
    #expect(error.code == .file && error.message.contains("40000×1 px is too large to read"), "\(error.message)")
    #expect(!offered)
  }

  @Test func alphaIsNotPremultiplied() throws {
    let half = SRGBImage(width: 2, height: 1, rgba: [200, 100, 50, 128, 10, 20, 30, 0])
    let url = try temporary(pngData(half))
    defer { try? FileManager.default.removeItem(at: url) }
    let image = try loadSRGBImage(url)
    #expect(image.rgba[3] == 128 && image.rgba[7] == 0)
    for c in 0..<3 { #expect(abs(Int(image.rgba[c]) - Int(half.rgba[c])) <= 2, "channel \(c): \(image.rgba[c])") }
  }

  @Test func lowAlphaColoursReadBackExactly() throws {
    let pixels = SRGBImage(
      width: 4, height: 1,
      rgba: [200, 100, 50, 1, 10, 20, 30, 0, 37, 201, 99, 3, 90, 180, 250, 255])
    for file in [straightPNG(pixels), untagged(straightPNG(pixels))] {
      let image = try read(file, as: "png")
      #expect(image.rgba == pixels.rgba, "\(image.rgba)")
    }
  }

  @Test func notAPictureIsAFileError() throws {
    let url = try temporary(Data("not a picture".utf8))
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(throws: NotchedError.self) { try loadSRGBImage(url) }
    #expect(throws: NotchedError.self) { try loadSRGBImage(url.appendingPathExtension("missing")) }
  }
}

/// The one committed picture: the seed outline as a PNG, regenerated at test time and compared pixel for pixel.
@Suite struct OutlinePictureVectorTests {
  @Test func theCommittedPictureIsWhatTheFixtureWritesAndTracesToTheOutline() throws {
    let profile = try loadProfile(atPath: root.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
    let generated = picture(of: [profile.polygon], width: 1800, height: 80)
    let url = root.appendingPathComponent("vectors/shape-outline-synthetic.png")
    if writing {
      try untagged(pngData(generated)).write(to: url)
      return
    }
    // decoded pixels, not bytes: the encoder's output may change with the OS, the picture it holds may not
    #expect(FileManager.default.fileExists(atPath: url.path), "missing shape-outline-synthetic.png")
    let image = try loadSRGBImage(url)
    #expect(image.width == generated.width && image.height == generated.height)
    #expect(image.rgba == generated.rgba, "shape-outline-synthetic.png differs from the picture the fixture draws")
    #expect(image.sourceColorSpace == SRGBImage.untagged)
    let trace = try traceInk(image, ink: InkColor(hex: "000000"), tolerance: 16)
    // the seed's stair-stepped corners are cut by up to half a pixel
    #expect(hausdorff([trace.loop], [profile.polygon]) <= 0.5)
  }
}
