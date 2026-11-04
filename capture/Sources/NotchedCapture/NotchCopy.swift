// The notch copy of a still: the captured pixels in BGRA, black drawn over them by the profile's coverage (the rule
// in NotchedCore's drawNotch), and an image again, in the capture's own colour space so no value is converted.
import CoreGraphics
import NotchAtlasCore
import NotchedCore

/// `image` with the notch drawn in, or nil when the pixels cannot be read.
public func notchCopy(of image: CGImage, plan: NotchPlan) -> CGImage? {
  let w = image.width
  let h = image.height
  let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
  let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGImageByteOrderInfo.order32Little.rawValue  // B G R x in memory
  guard
    let ctx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info)
  else { return nil }
  ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
  guard let data = ctx.data else { return nil }
  let bytes = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
  var pixels = Array(UnsafeBufferPointer(start: bytes, count: w * h * 4))
  drawNotch(plan, pixels: &pixels, bytesPerRow: w * 4, width: w, height: h)
  pixels.withUnsafeBufferPointer { src in bytes.update(from: src.baseAddress!, count: src.count) }
  return ctx.makeImage()
}
