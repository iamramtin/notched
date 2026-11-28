import Foundation
import NotchedCore
import NotchedMac
import Testing

/// The coverage PNG read back through ImageIO: every pixel's grey is the raster's alpha, and 0 outside its bounds.
@Suite struct CoveragePNGImageIOTests {
  @Test func imageIOReadsTheCoverageBack() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let seed = try loadProfile(atPath: root.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
    let mode = DisplayMode(width: seed.key.panelWidth, height: seed.key.panelHeight)
    let png = try coveragePNG(seed, mode: mode)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("notched-\(UUID().uuidString).png")
    try Data(png.bytes).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let image = try loadSRGBImage(url)
    #expect(image.width == mode.width && image.height == mode.height)
    let raster = try coverageRaster(seed, mode: mode)
    let alpha = raster.alpha.bytes
    let b = raster.bounds
    var mismatches = 0
    for y in 0..<mode.height {
      for x in 0..<mode.width {
        let expected: UInt8 =
          b.x <= x && x < b.maxX && b.y <= y && y < b.maxY ? alpha[(y - b.y) * b.width + (x - b.x)] : 0
        let i = 4 * (y * mode.width + x)
        if image.rgba[i] != expected || image.rgba[i + 1] != expected || image.rgba[i + 2] != expected
          || image.rgba[i + 3] != 255
        {
          mismatches += 1
        }
      }
    }
    #expect(mismatches == 0, "\(mismatches) pixels differ")
  }
}
