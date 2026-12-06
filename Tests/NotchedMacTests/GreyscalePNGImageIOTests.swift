import Foundation
import NotchedCore
import NotchedMac
import Testing

/// The encoder's files, read back through ImageIO as every other picture is: 8-bit sRGB, untagged read as sRGB.
@Suite struct GreyscalePNGImageIOTests {
  private func temporary(_ bytes: [UInt8]) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("notched-\(UUID().uuidString).png")
    try Data(bytes).write(to: url)
    return url
  }

  /// Every level reads back as that grey, and the picture is untagged: it is read as sRGB and says so.
  @Test func imageIOReadsTheLevelsBack() throws {
    let levels = (0..<(13 * 7)).map { UInt8(($0 * 37) % 256) }
    let url = try temporary(GreyscalePNG.encode(width: 13, height: 7, levels: levels))
    defer { try? FileManager.default.removeItem(at: url) }
    let image = try loadSRGBImage(url)
    #expect(image.width == 13 && image.height == 7)
    for (i, level) in levels.enumerated() {
      #expect(Array(image.rgba[(4 * i)..<(4 * i + 4)]) == [level, level, level, 255], "pixel \(i)")
    }
    #expect(image.sourceColorSpace == SRGBImage.untagged, "\(image.sourceColorSpace)")
  }

  /// Runs of 258 and longer, and the bytes either side of them, decode to the same pixels.
  @Test func longRunsDecode() throws {
    var levels = [UInt8](repeating: 0, count: 700 * 3)
    for x in 300..<305 { levels[700 + x] = 255 }
    levels[2000] = 9
    let url = try temporary(GreyscalePNG.encode(width: 700, height: 3, levels: levels))
    defer { try? FileManager.default.removeItem(at: url) }
    let image = try loadSRGBImage(url)
    #expect((0..<levels.count).allSatisfy { image.rgba[4 * $0] == levels[$0] })
  }

  /// A session's edge frame and a phase frame at the size of a small panel: what the evidence loader reads is lit
  /// where the plan lights and dark elsewhere.
  @Test func pngDecodesToTheFrame() throws {
    let width = 160
    let height = 90
    let outline = notchOutline(x: 60, width: 40, height: 14, radius: 4)
    let start = try Profile(
      id: "start",
      key: ProfileKey(
        modelIdentifier: "Test1,1", panelWidth: width, panelHeight: height, displayVendor: 0, displayProduct: 0),
      fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      contour: outline.map { ContourVertex(x: $0.x, y: $0.y, sigma: 1) }, status: .seed, scope: .device
    ).sealed()
    let spec = TargetSpec(
      method: .photometry, key: start.key, start: "start.json", margin: 6, gap: 6, perSide: 3, fiducialSide: 5,
      pitch: 4,
      photometryMargin: 8)
    let plan = try targetPlan(spec, start: start)
    for frame in [plan.frames[0], plan.frames[1], plan.frames[5]] {
      let levels = targetLevels(frame, plan: plan, panelWidth: width, panelHeight: height)
      let url = try temporary(GreyscalePNG.encode(width: width, height: height, levels: levels))
      defer { try? FileManager.default.removeItem(at: url) }
      let srgb = try loadSRGBImage(url)
      #expect((0..<levels.count).allSatisfy { srgb.rgba[4 * $0] == levels[$0] }, "\(frame.name)")
      let evidence = try loadEvidenceImage(url)
      let pixels = evidence.image.channels[0].pixels
      #expect(pixels.count == levels.count)
      let matches = zip(pixels, levels).allSatisfy { (pixel: Float, level: UInt8) -> Bool in
        let white = level == 255
        let exact = white ? abs(pixel - 1) < 1e-3 : pixel == 0
        return (pixel > 0.5) == white && exact
      }
      #expect(matches, "\(frame.name)")
    }
  }
}
