import Foundation
import NotchedCore
import Testing

/// The encoder's bytes. Decoding goes through ImageIO on macOS (`GreyscalePNGImageIOTests` in NotchedMacTests); nothing
/// here reads a PNG.
@Suite struct GreyscalePNGTests {
  /// 5×2 levels `200, 0, 0, …`: the scanlines are `00 C8 00 00 00 00 | 00 00 00 00 00 00`, which deflate codes as the
  /// literals 0, 200 and 0, then one distance-1 match of length 9. The expected bytes come from zlib's run-length
  /// strategy (`zlib.compressobj(1, zlib.DEFLATED, 15, 8, zlib.Z_RLE)`) and the CRC-32 of each chunk, computed outside
  /// this repository.
  @Test func tinyPNGHasExactBytes() {
    let levels: [UInt8] = [200, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    let expected = hex(
      "89504e470d0a1a0a0000000d4948445200000005000000020800000000b50149810000000c4944415478016338c100070008a400c9"
        + "5439c32a0000000049454e44ae426082")
    #expect(GreyscalePNG.encode(width: 5, height: 2, levels: levels) == expected)
  }

  /// Runs longer than 258 split into several matches, and a long input is as stable as a short one.
  @Test func longRunsAreSplitAndStable() {
    let levels = [UInt8](repeating: 0, count: 1000 * 3)
    let a = GreyscalePNG.encode(width: 1000, height: 3, levels: levels)
    #expect(a == GreyscalePNG.encode(width: 1000, height: 3, levels: levels))
    // 3003 scanline bytes: one literal and 11 matches of 258 and one of 164, 13 bits each, then the end symbol
    #expect(a.count < 100, "\(a.count)")
  }

  private func hex(_ text: String) -> [UInt8] {
    stride(from: 0, to: text.count, by: 2).map {
      let start = text.index(text.startIndex, offsetBy: $0)
      return UInt8(text[start..<text.index(start, offsetBy: 2)], radix: 16)!
    }
  }
}
