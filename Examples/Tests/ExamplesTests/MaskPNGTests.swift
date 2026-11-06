import CoreGraphics
import Foundation
import ImageIO
import NotchedCore
import Testing

private final class Marker {}

/// Runs the built `mask-png`, beside the test bundle in the build products directory.
private func maskPNG(_ arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
  let binary = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent().appendingPathComponent("mask-png")
  try #require(FileManager.default.isExecutableFile(atPath: binary.path), "no mask-png at \(binary.path)")
  let process = Process()
  process.executableURL = binary
  process.arguments = arguments
  let out = Pipe()
  let err = Pipe()
  process.standardOutput = out
  process.standardError = err
  try process.run()
  let o = out.fileHandleForReading.readDataToEndOfFile()
  let e = err.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
}

/// One colour over a whole sRGB image of `width`×`height`, opaque.
private func solidPNG(_ url: URL, width: Int, height: Int, rgb: [UInt8]) throws {
  var bytes = [UInt8](repeating: 255, count: width * height * 4)
  for i in 0..<(width * height) { for c in 0..<3 { bytes[i * 4 + c] = rgb[c] } }
  let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
  let image = try #require(
    CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
  try writePNG(image, to: url)
}

private func write(_ profile: Profile, in dir: URL) throws -> URL {
  let url = dir.appendingPathComponent(profile.id + ".json")
  try Data(try profile.fileBytes()).write(to: url)
  return url
}

/// Black over `value` by 8-bit coverage `a`, as mask-png and Mimeo draw it.
private func blackOver(_ value: Int, coverage: Double) -> Int {
  let a = Int((coverage * 255).rounded())
  return (value * (255 - a) + 127) / 255
}

@Suite struct MaskPNGTests {
  /// A 1512×982 capture (the panel at half its size, so the notch's corners partly cover pixels) of one colour: every
  /// pixel is black over that colour by its coverage, the notch's centre black, a corner pixel blended, and everything
  /// outside the notch unchanged.
  @Test func drawsTheNotchByCoverage() throws {
    let dir = try scratch()
    let profile = try promoted(try syntheticSeed(), to: .measured, id: "synthetic-measured")
    let profileFile = try write(profile, in: dir)
    let input = dir.appendingPathComponent("capture.png")
    let colour = [200, 120, 40]
    try solidPNG(input, width: 1512, height: 982, rgb: colour.map(UInt8.init))
    let run = try maskPNG([input.path, "--profile", profileFile.path])
    #expect(run.status == 0, "\(run.stderr)")
    let output = dir.appendingPathComponent("capture-notch.png")
    #expect(run.stdout == "\(output.path): synthetic-measured, status measured\n")
    let pixels = try Pixels(contentsOf: output)
    #expect(pixels.width == 1512 && pixels.height == 982)

    let raster = try coverageRaster(profile, mode: DisplayMode(width: 1512, height: 982))
    #expect(pixels[756, 16] == [0, 0, 0, 255], "the notch's centre")
    #expect(pixels[100, 100] == colour + [255], "far from the notch")
    #expect(pixels[756, 40] == colour + [255], "below the notch")
    // the first partly covered pixel of the left corner, and its exact value
    let b = raster.bounds
    let corner = try #require(
      (b.y..<b.maxY).lazy.flatMap { y in (b.x..<b.maxX).lazy.map { (x: $0, y: y) } }
        .first { raster.value(x: $0.x, y: $0.y) > 0.1 && raster.value(x: $0.x, y: $0.y) < 0.9 })
    let c = raster.value(x: corner.x, y: corner.y)
    #expect(pixels[corner.x, corner.y] == colour.map { blackOver($0, coverage: c) } + [255], "\(corner), coverage \(c)")
    #expect(pixels[corner.x, corner.y] != colour + [255] && pixels[corner.x, corner.y] != [0, 0, 0, 255])
    // every pixel
    var wrong = 0
    for y in 0..<982 {
      for x in 0..<1512 where pixels[x, y] != colour.map({ blackOver($0, coverage: raster.value(x: x, y: y)) }) + [255]
      {
        wrong += 1
      }
    }
    #expect(wrong == 0)
    if let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(output as CFURL, nil)!, 0, nil) {
      try snapshot(image, "mask-png-1512x982.png")
    }
  }

  @Test(arguments: [ProfileStatus.seed, .reported])
  func refusesAProfileBelowMeasured(_ status: ProfileStatus) throws {
    let dir = try scratch()
    let profileFile = try write(try promoted(try syntheticSeed(), to: status, id: "synthetic-\(status)"), in: dir)
    let input = dir.appendingPathComponent("capture.png")
    try solidPNG(input, width: 1512, height: 982, rgb: [255, 255, 255])
    let output = dir.appendingPathComponent("capture-notch.png")

    let refused = try maskPNG([input.path, "--profile", profileFile.path])
    #expect(refused.status == 1)
    #expect(refused.stderr.contains("status \(status.rawValue)") && refused.stderr.contains("--allow-seed"))
    #expect(!FileManager.default.fileExists(atPath: output.path))

    let allowed = try maskPNG([input.path, "--profile", profileFile.path, "--allow-seed"])
    #expect(allowed.status == 0, "\(allowed.stderr)")
    #expect(allowed.stdout.hasSuffix("not the real outline\n"))
    #expect(try Pixels(contentsOf: output)[756, 16] == [0, 0, 0, 255])
  }

  @Test func refusesAnImageOfAnotherShape() throws {
    let dir = try scratch()
    let profileFile = try write(try promoted(try syntheticSeed(), to: .measured, id: "synthetic-measured"), in: dir)
    let input = dir.appendingPathComponent("window.png")
    try solidPNG(input, width: 400, height: 300, rgb: [255, 255, 255])
    let run = try maskPNG([
      input.path, "--profile", profileFile.path, "--out", dir.appendingPathComponent("o.png").path,
    ])
    #expect(run.status == 1)
    #expect(run.stderr.contains("400×300"))
  }
}
