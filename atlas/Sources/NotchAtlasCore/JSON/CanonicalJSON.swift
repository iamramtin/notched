// Canonical serialisation. Two forms of the same rules:
// - compact: no whitespace; what digests are computed over;
// - pretty: two-space indentation, one line per object key, and any array or object holding only scalars on one line.
//
// Rules for both: object keys sorted by their UTF-8 bytes; `.integer` written as a plain integer; `.number` written
// with exactly three decimal places, rounded half away from zero, with negative zero written as 0.000; strings escape
// only `"`, `\`, and control characters (as \b \f \n \r \t or \u00XX), everything else written as UTF-8.

/// Why a value cannot be written canonically.
public enum CanonicalJSONError: Error, Equatable {
  case nonFinite
  case outOfRange(Double)
}

extension JSONValue {
  /// The compact canonical form.
  public func canonicalCompact() throws -> [UInt8] {
    var out: [UInt8] = []
    try write(self, into: &out, pretty: false, indent: 0)
    return out
  }

  /// The pretty canonical form, ending in a newline.
  public func canonicalPretty() throws -> [UInt8] {
    var out: [UInt8] = []
    try write(self, into: &out, pretty: true, indent: 0)
    out.append(0x0a)
    return out
  }

  /// `value` at 0.001 resolution: what `.number` writes, as a Double.
  public static func fixed(_ value: Double) -> Double {
    (value * 1000).rounded(.toNearestOrAwayFromZero) / 1000
  }
}

/// `value` with exactly three decimals, rounding `value × 1000` (in binary floating point) half away from zero:
/// 1.5 -> "1.500", -0.0004 -> "0.000", 0.0125 -> "0.013".
public func fixedDecimal(_ value: Double) throws -> String {
  guard value.isFinite else { throw CanonicalJSONError.nonFinite }
  let scaled = (value * 1000).rounded(.toNearestOrAwayFromZero)
  guard abs(scaled) < 9e15 else { throw CanonicalJSONError.outOfRange(value) }
  let m = Int64(scaled)
  if m == 0 { return "0.000" }
  let magnitude = m.magnitude
  let whole = magnitude / 1000
  let frac = magnitude % 1000
  let fracText = String(frac)
  return (m < 0 ? "-" : "") + String(whole) + "." + String(repeating: "0", count: 3 - fracText.count) + fracText
}

private func isScalar(_ v: JSONValue) -> Bool {
  switch v {
  case .array, .object: return false
  default: return true
  }
}

private func sortedKeys(_ o: [String: JSONValue]) -> [String] {
  o.keys.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
}

private func writeString(_ s: String, into out: inout [UInt8]) {
  out.append(0x22)
  for b in s.utf8 {
    switch b {
    case 0x22: out += [0x5c, 0x22]
    case 0x5c: out += [0x5c, 0x5c]
    case 0x08: out += [0x5c, UInt8(ascii: "b")]
    case 0x0c: out += [0x5c, UInt8(ascii: "f")]
    case 0x0a: out += [0x5c, UInt8(ascii: "n")]
    case 0x0d: out += [0x5c, UInt8(ascii: "r")]
    case 0x09: out += [0x5c, UInt8(ascii: "t")]
    case 0..<0x20:
      let digits = Array("0123456789abcdef".utf8)
      out += Array("\\u00".utf8) + [digits[Int(b >> 4)], digits[Int(b & 0xf)]]
    default: out.append(b)
    }
  }
  out.append(0x22)
}

private func write(_ v: JSONValue, into out: inout [UInt8], pretty: Bool, indent: Int) throws {
  switch v {
  case .null: out += Array("null".utf8)
  case .bool(let b): out += Array((b ? "true" : "false").utf8)
  case .integer(let i): out += Array(String(i).utf8)
  case .number(let d): out += Array(try fixedDecimal(d).utf8)
  case .string(let s): writeString(s, into: &out)
  case .array(let items):
    let inline = !pretty || items.allSatisfy(isScalar)
    out.append(UInt8(ascii: "["))
    for (i, item) in items.enumerated() {
      if i > 0 { out += inline && pretty ? [UInt8(ascii: ","), 0x20] : [UInt8(ascii: ",")] }
      if !inline { newline(&out, indent + 1) }
      try write(item, into: &out, pretty: pretty && !inline, indent: indent + 1)
    }
    if !inline && !items.isEmpty { newline(&out, indent) }
    out.append(UInt8(ascii: "]"))
  case .object(let o):
    let keys = sortedKeys(o)
    let inline = !pretty || o.values.allSatisfy(isScalar)
    out.append(UInt8(ascii: "{"))
    for (i, key) in keys.enumerated() {
      if i > 0 { out += inline && pretty ? [UInt8(ascii: ","), 0x20] : [UInt8(ascii: ",")] }
      if !inline { newline(&out, indent + 1) }
      writeString(key, into: &out)
      out += pretty ? [UInt8(ascii: ":"), 0x20] : [UInt8(ascii: ":")]
      try write(o[key]!, into: &out, pretty: pretty && !inline, indent: indent + 1)
    }
    if !inline && !keys.isEmpty { newline(&out, indent) }
    out.append(UInt8(ascii: "}"))
  }
}

private func newline(_ out: inout [UInt8], _ indent: Int) {
  out.append(0x0a)
  out += [UInt8](repeating: 0x20, count: indent * 2)
}
