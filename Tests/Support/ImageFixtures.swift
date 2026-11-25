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

    var space: CGColorSpace {
      CGColorSpace(name: self == .srgb ? CGColorSpace.sRGB : CGColorSpace.displayP3)!
    }
  }

  /// `image` (read as sRGB) drawn into a bitmap in `colorSpace`, as a PNG carrying that colour space's profile. A colour
  /// drawn as sRGB #ff0000 is stored as the P3 numbers that mean the same red.
  public func pngData(_ image: SRGBImage, colorSpace: FixtureColorSpace = .srgb) -> Data {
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
    let destination = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, ctx.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination), "ImageIO could not write the fixture")
    return out as Data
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
