import Foundation
import NotchedCore
import Testing

/// The coverage PNG is the coverage raster written as greyscale. Nothing here reads a PNG: the expected file is built
/// from the raster pixel by pixel and encoded, and the macOS decode check is `CoveragePNGImageIOTests`.
@Suite struct CoveragePNGTests {
  let seed = try! loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
  /// Validation refuses a none profile, so the decoded one comes from the report, which keeps it.
  let none = try! validateProfile(
    bytes: [UInt8](
      FileManager.default.contents(
        atPath: packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-none.json").path)!)
  ).profile!

  /// Every framebuffer pixel of `mode` as the raster states it, row-major.
  private func expectedLevels(_ mode: DisplayMode) throws -> [UInt8] {
    let raster = try coverageRaster(seed, mode: mode)
    var levels: [UInt8] = []
    for y in 0..<mode.height {
      for x in 0..<mode.width { levels.append(UInt8((raster.value(x: x, y: y) * 255).rounded())) }
    }
    return levels
  }

  /// The file is the panel-size frame with the raster's value at each pixel and 0 outside its bounds.
  @Test func nativePNGHoldsTheRaster() throws {
    let mode = DisplayMode(width: seed.key.panelWidth, height: seed.key.panelHeight)
    let png = try coveragePNG(seed, mode: mode)
    let levels = try expectedLevels(mode)
    #expect(levels.contains { $0 == 255 } && levels.contains { $0 > 0 && $0 < 255 } && levels.contains(0))
    #expect(png.bytes == GreyscalePNG.encode(width: mode.width, height: mode.height, levels: levels))
    #expect(png.derivation.operation == "coverage-png/1")
    #expect(png.derivation.parameters["framebufferWidth"] == .integer(mode.width))
    #expect(png.derivation.parameters["framebufferHeight"] == .integer(mode.height))
    #expect(png.derivation.matches(seed))
  }

  /// A framebuffer of another size is a frame of that size, not the panel's.
  @Test func otherModeIsAFrameOfThatSize() throws {
    let mode = DisplayMode(width: 1512, height: 982)
    let png = try coveragePNG(seed, mode: mode)
    let levels = try expectedLevels(mode)
    #expect(png.bytes == GreyscalePNG.encode(width: 1512, height: 982, levels: levels))
  }

  /// The seed's native file has these bytes on every platform: the pinned digest is checked by Linux and macOS CI
  /// alike. A change of rasteriser, rounding, or encoder changes it, and is a decision, not a side effect.
  @Test func nativePNGDigestIsPinned() throws {
    let png = try coveragePNG(seed, mode: DisplayMode(width: seed.key.panelWidth, height: seed.key.panelHeight))
    #expect(SHA256.hash(png.bytes).hex == "8ce1425b6653e379c744d275fcf0debee14cee19550cefadef0f9e80c59f462b")
  }

  /// A cut-out of kind none has no contour, so no picture: the same error every contour derivation gives.
  @Test func noneProfileHasNoPicture() {
    #expect(throws: NotchedError.self) {
      try coveragePNG(none, mode: DisplayMode(width: none.key.panelWidth, height: none.key.panelHeight))
    }
    do {
      _ = try coveragePNG(none, mode: DisplayMode(width: none.key.panelWidth, height: none.key.panelHeight))
    } catch let e as NotchedError {
      #expect(e.code == .profile && e.message.contains("cutout kind none"), "\(e)")
    } catch {
      Issue.record("\(error)")
    }
  }
}
