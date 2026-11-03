// Stimuli as images for the screen, in linear light. Values are written as floats into an image tagged with the
// screen's own colour space made linear, so the system applies the display's transfer function from its colour
// profile when it composites them: a level of 0.5 then emits half the light of 1. Extended dynamic range is never
// used; values are clamped to 0 through 1.
import AppKit
import CoreGraphics
import NotchAtlasCore

/// The display's colour space as the stimuli need it: its name, and its linear form.
public struct LinearDisplaySpace: @unchecked Sendable {
  /// The screen's colour space, for the window.
  public let screen: CGColorSpace
  /// The same primaries with a linear transfer function, for the stimuli.
  public let linear: CGColorSpace
  /// The colour profile's name, as recorded in the trial log.
  public let name: String

  /// The linear form of `screen`'s colour space; nil when it has none or cannot be linearised.
  @MainActor
  public init?(screen s: NSScreen) {
    guard let space = s.colorSpace, let cg = space.cgColorSpace, let linear = CGColorSpaceCreateLinearized(cg) else {
      return nil
    }
    screen = cg
    self.linear = linear
    name = space.localizedName ?? "unnamed"
  }

  public init?(screen cg: CGColorSpace, name: String) {
    guard let linear = CGColorSpaceCreateLinearized(cg) else { return nil }
    screen = cg
    self.linear = linear
    self.name = name
  }

  /// A grey of linear `level` in the linear space.
  public func grey(_ level: Double) -> CGColor {
    let v = CGFloat(min(1, max(0, level)))
    return CGColor(colorSpace: linear, components: [v, v, v, 1]) ?? CGColor(gray: v, alpha: 1)
  }
}

/// The stimulus over `bounds` as an image, one pixel per panel pixel, in `space`'s linear form: 32-bit float RGB,
/// every channel equal.
public func stimulusImage(_ s: Stimulus, bounds: PixelRect, space: LinearDisplaySpace) -> CGImage? {
  let values = render(s, bounds: bounds)
  return linearImage(values, width: bounds.width, height: bounds.height, space: space.linear)
}

/// Linear grey values, row-major, row 0 at the top, as a float RGB image in `space`.
public func linearImage(_ values: [Double], width w: Int, height h: Int, space: CGColorSpace) -> CGImage? {
  guard w > 0, h > 0, values.count == w * h else { return nil }
  var floats = [Float](repeating: 1, count: w * h * 4)
  for i in 0..<(w * h) {
    let v = Float(min(1, max(0, values[i])))
    floats[i * 4] = v
    floats[i * 4 + 1] = v
    floats[i * 4 + 2] = v
  }
  let info = CGBitmapInfo(
    rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue
      | CGImageByteOrderInfo.order32Little.rawValue)  // host order: every supported Mac is little-endian
  guard let provider = CGDataProvider(data: Data(bytes: floats, count: floats.count * 4) as CFData) else { return nil }
  return CGImage(
    width: w, height: h, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: w * 16, space: space, bitmapInfo: info,
    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
}

/// The linear grey levels an image holds, read back in its own colour space: for checking what was drawn.
public func linearValues(_ image: CGImage) -> [Double]? {
  guard let space = image.colorSpace,
    let ctx = CGContext(
      data: nil, width: image.width, height: image.height, bitsPerComponent: 32, bytesPerRow: image.width * 16,
      space: space,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue
        | CGImageByteOrderInfo.order32Little.rawValue)
  else { return nil }
  ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
  guard let raw = ctx.data else { return nil }
  let f = raw.bindMemory(to: Float.self, capacity: image.width * image.height * 4)
  return (0..<(image.width * image.height)).map { Double(f[$0 * 4]) }
}
