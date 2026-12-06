// PNG files for tests, encoded with ImageIO at test time (macOS only). Nothing here is committed as a binary except
// what a test regenerates and compares.
#if canImport(ImageIO)
  import CoreGraphics
  import Foundation
  import ImageIO
  import NotchedCore
  import UniformTypeIdentifiers

  /// The colour space a fixture is written in.
  public enum FixtureColorSpace {
    case srgb, displayP3
    /// Any colour space, such as one made from a custom ICC profile.
    case custom(CGColorSpace)
    /// Device RGB: a writer has no profile to embed, so a TIFF or JPEG made from it carries none.
    case device

    var space: CGColorSpace {
      switch self {
      case .srgb: CGColorSpace(name: CGColorSpace.sRGB)!
      case .displayP3: CGColorSpace(name: CGColorSpace.displayP3)!
      case .custom(let space): space
      case .device: CGColorSpaceCreateDeviceRGB()
      }
    }
  }

  /// sRGB's ICC profile with its description renamed to `name` (which must have as many characters as the original,
  /// "sRGB IEC61966-2.1", 17, so every offset stays valid) and its red primary moved, so that CoreGraphics no longer
  /// matches it to sRGB and gives the colour space no name of its own.
  public func customRGBSpace(named name: String) -> CGColorSpace? {
    let original = Data("sRGB IEC61966-2.1".utf8)
    precondition(name.utf8.count == original.count, "the new name must keep the description's length")
    guard var profile = CGColorSpace(name: CGColorSpace.sRGB)?.copyICCData() as Data? else { return nil }
    while let found = profile.range(of: original) { profile.replaceSubrange(found, with: Data(name.utf8)) }
    // the tag table follows the 128-byte header: a count, then (signature, offset, size) entries; rXYZ holds the red
    // primary as three s15Fixed16 numbers after an 8-byte type header, whose X is nudged by 0.03
    let count = (0..<4).reduce(0) { $0 << 8 | Int(profile[128 + $1]) }
    for entry in 0..<count where profile[132 + entry * 12..<136 + entry * 12].elementsEqual("rXYZ".utf8) {
      let offset = (0..<4).reduce(0) { $0 << 8 | Int(profile[136 + entry * 12 + $1]) }
      let x = (0..<4).reduce(0) { $0 << 8 | Int(profile[offset + 8 + $1]) } + 0x0800
      for i in 0..<4 { profile[offset + 8 + i] = UInt8(x >> (24 - 8 * i) & 255) }
    }
    return CGColorSpace(iccData: profile as CFData)
  }

  /// `image` (read as sRGB) drawn into a bitmap in `colorSpace`, as a PNG carrying that colour space's profile. A colour
  /// drawn as sRGB #ff0000 is stored as the P3 numbers that mean the same red.
  public func pngData(_ image: SRGBImage, colorSpace: FixtureColorSpace = .srgb) -> Data {
    encoded(image, as: .png, colorSpace: colorSpace)
  }

  /// `image` as a JPEG or TIFF, written by ImageIO like `pngData`.
  public func data(_ image: SRGBImage, as type: UTType, colorSpace: FixtureColorSpace = .srgb) -> Data {
    encoded(image, as: type, colorSpace: colorSpace)
  }

  private func encoded(_ image: SRGBImage, as type: UTType, colorSpace: FixtureColorSpace) -> Data {
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    // alpha not premultiplied, as `SRGBImage` stores it
    let provider = CGDataProvider(data: Data(image.rgba) as CFData)!
    let source = CGImage(
      width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: image.width * 4,
      space: srgb, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
      decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let ctx = CGContext(
      data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
      space: colorSpace.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setBlendMode(.copy)
    ctx.interpolationQuality = .none
    ctx.draw(source, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let out = NSMutableData()
    let destination = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, ctx.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination), "ImageIO could not write the fixture")
    return out as Data
  }

  /// `image` as a PNG written directly from its straight-alpha bytes, with no premultiplying context in between, so
  /// colour under a low alpha survives into the file (`pngData` draws through a premultiplied bitmap and cannot carry it).
  public func straightPNG(_ image: SRGBImage) -> Data {
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let provider = CGDataProvider(data: Data(image.rgba) as CFData)!
    let source = CGImage(
      width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: image.width * 4,
      space: srgb, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
      decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let out = NSMutableData()
    let destination = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, source, nil)
    precondition(CGImageDestinationFinalize(destination), "ImageIO could not write the fixture")
    return out as Data
  }

  /// A greyscale PNG of `levels` (one 8-bit value per pixel, row by row), written by ImageIO from device grey. A
  /// writer has no profile to embed for device grey, but may add colour chunks: run it through `untagged` for a file
  /// that declares nothing.
  public func greyPNG(width: Int, height: Int, levels: [UInt8]) -> Data {
    precondition(levels.count == width * height, "one level per pixel")
    let provider = CGDataProvider(data: Data(levels) as CFData)!
    let source = CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let out = NSMutableData()
    let destination = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, source, nil)
    precondition(CGImageDestinationFinalize(destination), "ImageIO could not write the fixture")
    return out as Data
  }

  /// A palette (colour type 3) PNG of `indices` (one palette index per pixel, row by row) over `palette` (opaque RGB
  /// triples), written by ImageIO from an indexed sRGB image. Run it through `untagged` for a file that declares nothing.
  public func palettePNG(width: Int, height: Int, palette: [[UInt8]], indices: [UInt8]) -> Data {
    precondition(indices.count == width * height, "one index per pixel")
    let table = palette.flatMap { $0 }
    let base = CGColorSpace(name: CGColorSpace.sRGB)!
    let indexed = table.withUnsafeBufferPointer {
      CGColorSpace(indexedBaseSpace: base, last: palette.count - 1, colorTable: $0.baseAddress!)!
    }
    let provider = CGDataProvider(data: Data(indices) as CFData)!
    let source = CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: indexed,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil,
      shouldInterpolate: false, intent: .defaultIntent)!
    let out = NSMutableData()
    let destination = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, source, nil)
    precondition(CGImageDestinationFinalize(destination), "ImageIO could not write the fixture")
    let png = out as Data
    // colour type is the 10th byte of IHDR's data, at offset 25
    precondition(png[25] == 3, "ImageIO did not write a palette PNG")
    return png
  }

  /// `png` with a one-byte `sRGB` chunk (rendering intent perceptual) after IHDR.
  public func withSRGBChunk(_ png: Data) -> Data {
    var crc: UInt32 = 0xFFFF_FFFF
    for byte in Array("sRGB".utf8) + [0] {
      crc ^= UInt32(byte)
      for _ in 0..<8 { crc = crc & 1 == 1 ? crc >> 1 ^ 0xEDB8_8320 : crc >> 1 }
    }
    crc = ~crc
    // split up: Swift 6.0 cannot type-check the one-expression form in reasonable time
    let crcBytes: [UInt8] = [24, 16, 8, 0].map { (shift: UInt32) -> UInt8 in UInt8((crc >> shift) & 255) }
    var chunk: [UInt8] = [0, 0, 0, 1]
    chunk += Array("sRGB".utf8)
    chunk.append(0)
    chunk += crcBytes
    let ihdrEnd = 8 + 12 + 13
    return png.prefix(ihdrEnd) + Data(chunk) + png.dropFirst(ihdrEnd)
  }

  /// `png` without its colour chunks (iCCP, sRGB, gAMA, cHRM, cICP): the same pixels, untagged. Chunks are kept whole, so the
  /// remaining CRCs stay valid.
  public func untagged(_ png: Data) -> Data {
    let bytes = [UInt8](png)
    var out = Array(bytes.prefix(8))
    var i = 8
    let drop: Set<String> = ["iCCP", "sRGB", "gAMA", "cHRM", "cICP"]
    while i + 12 <= bytes.count {
      let length = bytes[i..<i + 4].reduce(0) { $0 << 8 | Int($1) }
      let type = String(decoding: bytes[i + 4..<i + 8], as: UTF8.self)
      let end = i + 12 + length
      guard end <= bytes.count else { break }
      if !drop.contains(type) { out += bytes[i..<end] }
      i = end
    }
    return Data(out)
  }
#endif
