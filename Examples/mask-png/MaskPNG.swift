// mask-png: draws the notch into a screenshot of the whole built-in display, as the panel shows it. Each pixel is
// darkened by the fraction of it the notch covers, from the profile's coverage raster for the image's size, so partly
// covered pixels are blended.
import ArgumentParser
import CoreGraphics
import Foundation
import ImageIO
import NotchedCore
import UniformTypeIdentifiers

@main
struct MaskPNG: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "mask-png", abstract: "Draw the notch into a PNG of the whole built-in display.")

  @Argument(help: "A PNG of the whole built-in display, in any display mode.") var input: String
  @Option(help: "The display's profile, measured or better.") var profile: String
  @Option(help: "Where to write; INPUT-notch.png when omitted.") var out: String?
  @Flag(help: "Accept a seed or reported profile: the result is then not the real outline.") var allowSeed = false

  func run() throws {
    let p = try loadProfile(atPath: profile)
    guard p.status.isAuthoritative || allowSeed else {
      throw failure("\(p.id) has status \(p.status.rawValue), not the real outline; pass --allow-seed to draw it")
    }
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: input) as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw failure("cannot read \(input) as an image") }
    let (w, h) = (image.width, image.height)
    guard abs(Double(w * p.key.panelHeight) / Double(h * p.key.panelWidth) - 1) < 0.01 else {
      throw failure("\(input) is \(w)×\(h), not the shape of the \(p.key.panelWidth)×\(p.key.panelHeight) panel")
    }
    // the image's own colour space, so no colour is converted
    let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
    guard
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data
    else { throw failure("cannot decode \(input)") }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let raster = try coverageRaster(p, mode: DisplayMode(width: w, height: h))
    let pixels = data.assumingMemoryBound(to: UInt8.self)  // the top row first
    let b = raster.bounds
    let alpha = raster.alpha.bytes
    for y in b.y..<b.maxY {
      for x in b.x..<b.maxX {
        // black over each channel by the 8-bit coverage a, as Mimeo draws it: c·(255 − a) / 255, rounded
        let a = Int(alpha[(y - b.y) * b.width + x - b.x])
        let o = (y * w + x) * 4
        for c in o..<(o + 3) { pixels[c] = UInt8((Int(pixels[c]) * (255 - a) + 127) / 255) }
      }
    }
    let path = out ?? (input as NSString).deletingPathExtension + "-notch.png"
    guard let result = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw failure("cannot write \(path)") }
    CGImageDestinationAddImage(dest, result, nil)
    guard CGImageDestinationFinalize(dest) else { throw failure("cannot write \(path)") }
    let note = p.status.isAuthoritative ? "" : ", not the real outline"
    print("\(path): \(p.id), status \(p.status.rawValue)\(note)")
  }

  /// Prints `message` to standard error; the error exits with status 1.
  func failure(_ message: String) -> ExitCode {
    FileHandle.standardError.write(Data(("mask-png: " + message + "\n").utf8))
    return .failure
  }
}
