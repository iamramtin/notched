// A portable PNG encoder for 8-bit greyscale pictures: the same bytes on every platform for the same pixels. It writes
// only what the format requires (signature, IHDR, one IDAT, IEND), with no colour space, text, or time chunks, and
// compresses with one fixed-Huffman deflate block in which a byte equal to the one before it is coded as a
// distance-1 match. Pictures of flat fields, such as measurement targets, shrink to a few kilobytes.
//
// Decoding is not done here: readers go through ImageIO.
import Foundation

/// Encodes 8-bit greyscale PNGs.
public enum GreyscalePNG {
  /// The PNG file for `levels`, row-major from the top-left, one byte per pixel, 0 black to 255 white. Untagged, so
  /// readers take it as sRGB. The output depends only on the arguments: no time, text, or ordering enters it.
  ///
  /// Precondition: `levels.count == width * height`, and both sizes are at least 1.
  public static func encode(width: Int, height: Int, levels: [UInt8]) -> [UInt8] {
    precondition(width >= 1 && height >= 1 && levels.count == width * height, "levels must hold width × height bytes")
    var raw: [UInt8] = []
    raw.reserveCapacity((width + 1) * height)
    for y in 0..<height {
      raw.append(0)  // filter type none
      raw += levels[(y * width)..<((y + 1) * width)]
    }
    var out: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    var header = bigEndian(UInt32(width)) + bigEndian(UInt32(height))
    header += [8, 0, 0, 0, 0]  // depth 8, greyscale, deflate, adaptive filtering, no interlace
    chunk("IHDR", header, into: &out)
    chunk("IDAT", zlib(raw), into: &out)
    chunk("IEND", [], into: &out)
    return out
  }

  private static func bigEndian(_ v: UInt32) -> [UInt8] {
    [UInt8(v >> 24), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
  }

  private static func chunk(_ type: String, _ data: [UInt8], into out: inout [UInt8]) {
    let name = Array(type.utf8)
    out += bigEndian(UInt32(data.count))
    out += name
    out += data
    out += bigEndian(crc32(name + data))
  }

  private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
    var c = UInt32(n)
    for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    return c
  }

  private static func crc32(_ bytes: [UInt8]) -> UInt32 {
    var c: UInt32 = 0xFFFF_FFFF
    for b in bytes { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
    return c ^ 0xFFFF_FFFF
  }

  private static func adler32(_ bytes: [UInt8]) -> UInt32 {
    var a: UInt32 = 1
    var b: UInt32 = 0
    var i = 0
    // 5552 bytes is the most that cannot overflow 32 bits before the reduction
    while i < bytes.count {
      let end = min(i + 5552, bytes.count)
      while i < end {
        a &+= UInt32(bytes[i])
        b &+= a
        i += 1
      }
      a %= 65521
      b %= 65521
    }
    return (b << 16) | a
  }

  /// Deflate length codes 257...285: the first length of each and its extra bits.
  private static let lengthBase: [Int] = [
    3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
  ]
  private static let lengthExtra: [Int] = [
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
  ]

  /// Packs bits least significant first, as deflate does.
  private struct BitWriter {
    var bytes: [UInt8] = []
    var current: UInt32 = 0
    var count = 0
    /// `value`'s low `n` bits, least significant first (header bits and extra bits).
    mutating func bits(_ value: Int, _ n: Int) {
      for i in 0..<n {
        current |= UInt32((value >> i) & 1) << UInt32(count)
        count += 1
        if count == 8 { flushByte() }
      }
    }
    /// A Huffman code of `n` bits, most significant bit first.
    mutating func code(_ value: Int, _ n: Int) {
      for i in stride(from: n - 1, through: 0, by: -1) {
        current |= UInt32((value >> i) & 1) << UInt32(count)
        count += 1
        if count == 8 { flushByte() }
      }
    }
    private mutating func flushByte() {
      bytes.append(UInt8(current))
      current = 0
      count = 0
    }
    mutating func finish() -> [UInt8] {
      if count > 0 { flushByte() }
      return bytes
    }
  }

  /// The fixed-Huffman code of a literal/length symbol (0...287).
  private static func symbol(_ s: Int, _ w: inout BitWriter) {
    switch s {
    case 0...143: w.code(0x30 + s, 8)
    case 144...255: w.code(0x190 + (s - 144), 9)
    case 256...279: w.code(s - 256, 7)
    default: w.code(0xC0 + (s - 280), 8)
    }
  }

  private static func zlib(_ raw: [UInt8]) -> [UInt8] {
    var w = BitWriter()
    w.bits(1, 1)  // final block
    w.bits(1, 2)  // fixed Huffman codes
    var i = 0
    while i < raw.count {
      if i > 0 && raw[i] == raw[i - 1] {
        var run = 1
        while i + run < raw.count && run < 258 && raw[i + run] == raw[i - 1] { run += 1 }
        if run >= 3 {
          var index = lengthBase.count - 1
          while lengthBase[index] > run { index -= 1 }
          symbol(257 + index, &w)
          w.bits(run - lengthBase[index], lengthExtra[index])
          w.code(0, 5)  // distance code 0: one byte back
          i += run
          continue
        }
      }
      symbol(Int(raw[i]), &w)
      i += 1
    }
    symbol(256, &w)
    return [0x78, 0x01] + w.finish() + bigEndian(adler32(raw))
  }
}
