// Portable Float Map: linear float images, grey (`Pf`) or RGB (`PF`), rows stored bottom to top. Foundation only,
// so reduction reads evidence on every platform.

/// An image as linear channels, row 0 at the top: one for grey, three (R, G, B) for colour.
public struct LinearImage: Equatable, Sendable {
  public let channels: [Luma]
  public var width: Int { channels[0].width }
  public var height: Int { channels[0].height }

  public init(channels: [Luma]) {
    precondition(
      !channels.isEmpty && channels.allSatisfy { $0.width == channels[0].width && $0.height == channels[0].height })
    self.channels = channels
  }

  /// Rec. 709 luminance of colour channels; the channel itself for grey.
  public var luminance: Luma {
    guard channels.count == 3 else { return channels[0] }
    let (r, g, b) = (channels[0].pixels, channels[1].pixels, channels[2].pixels)
    return Luma(
      pixels: r.indices.map { 0.2126 * r[$0] + 0.7152 * g[$0] + 0.0722 * b[$0] }, width: width, height: height)
  }
}

public func readPFM(_ bytes: [UInt8]) throws -> LinearImage {
  func fail(_ why: String) -> NotchedError { NotchedError(.file, "not a PFM image: \(why)") }
  var i = 0
  func token() throws -> String {
    while i < bytes.count, [0x20, 0x0a, 0x0d, 0x09].contains(bytes[i]) { i += 1 }
    let s = i
    while i < bytes.count, ![0x20, 0x0a, 0x0d, 0x09].contains(bytes[i]) { i += 1 }
    guard i > s else { throw fail("short header") }
    return String(decoding: bytes[s..<i], as: UTF8.self)
  }
  let magic = try token()
  guard magic == "Pf" || magic == "PF" else { throw fail("magic \(magic)") }
  guard let w = Int(try token()), let h = Int(try token()), w > 0, h > 0, let scale = Double(try token()), scale != 0
  else { throw fail("bad size or scale") }
  i += 1  // the single whitespace byte after the scale
  let n = magic == "PF" ? 3 : 1
  guard bytes.count - i >= w * h * n * 4 else { throw fail("truncated data") }
  let little = scale < 0
  var planes = [[Float]](repeating: [Float](repeating: 0, count: w * h), count: n)
  for row in 0..<h {
    let y = h - 1 - row
    for x in 0..<w {
      for c in 0..<n {
        let o = i + ((row * w + x) * n + c) * 4
        let b = (UInt32(bytes[o]), UInt32(bytes[o + 1]), UInt32(bytes[o + 2]), UInt32(bytes[o + 3]))
        let bits = little ? b.0 | b.1 << 8 | b.2 << 16 | b.3 << 24 : b.3 | b.2 << 8 | b.1 << 16 | b.0 << 24
        planes[c][y * w + x] = Float(bitPattern: bits)
      }
    }
  }
  return LinearImage(channels: planes.map { Luma(pixels: $0, width: w, height: h) })
}

/// Little-endian PFM bytes.
public func writePFM(_ image: LinearImage) -> [UInt8] {
  let n = image.channels.count
  precondition(n == 1 || n == 3)
  var out = Array("\(n == 3 ? "PF" : "Pf")\n\(image.width) \(image.height)\n-1.0\n".utf8)
  out.reserveCapacity(out.count + image.width * image.height * n * 4)
  for row in 0..<image.height {
    let y = image.height - 1 - row
    for x in 0..<image.width {
      for c in 0..<n {
        let bits = image.channels[c].pixels[y * image.width + x].bitPattern
        out += [UInt8(bits & 0xff), UInt8(bits >> 8 & 0xff), UInt8(bits >> 16 & 0xff), UInt8(bits >> 24)]
      }
    }
  }
  return out
}
