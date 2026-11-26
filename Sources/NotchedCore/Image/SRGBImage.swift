// A decoded picture as 8-bit sRGB, the one form ink tracing reads. Decoding lives in the platform adapter (ImageIO on
// macOS); this type has no decoder, so the portable code never depends on one.

/// An image as 8-bit sRGB, RGBA, alpha not premultiplied, row 0 at the top. Pixel (i, j) is the square
/// [i, i+1) × [j, j+1).
public struct SRGBImage: Equatable, Sendable {
  /// The name of the colour space the file declared, or `untagged`. An untagged image is read as sRGB; a tagged one
  /// was converted to sRGB, and colours outside sRGB's gamut were clipped.
  public static let untagged = "untagged"

  public let width: Int
  public let height: Int
  /// Four bytes per pixel (R, G, B, A), row-major, `width × height × 4` of them.
  public let rgba: [UInt8]
  public let sourceColorSpace: String

  public init(width: Int, height: Int, rgba: [UInt8], sourceColorSpace: String = SRGBImage.untagged) {
    precondition(width > 0 && height > 0 && rgba.count == width * height * 4, "rgba holds width × height pixels")
    self.width = width
    self.height = height
    self.rgba = rgba
    self.sourceColorSpace = sourceColorSpace
  }
}
