// A strict RFC 8259 parser: one value, no trailing commas, no comments, no duplicate keys, UTF-8 input.

/// Why a document could not be parsed, with the byte offset.
public struct JSONParseError: Error, Equatable, CustomStringConvertible {
  public let offset: Int
  public let reason: String
  public var description: String { "invalid JSON at byte \(offset): \(reason)" }
}

extension JSONValue {
  /// Parses `bytes`. A number without a fraction or exponent that fits `Int` becomes `.integer`; any other number
  /// becomes `.number`.
  public static func parse<Bytes: Collection>(_ bytes: Bytes) throws -> JSONValue where Bytes.Element == UInt8 {
    var p = Parser(bytes: Array(bytes))
    p.skipSpace()
    let value = try p.value(depth: 0)
    p.skipSpace()
    guard p.index == p.bytes.count else { throw p.error("trailing content") }
    return value
  }

  /// Parses UTF-8 text.
  public static func parse(_ text: String) throws -> JSONValue { try parse(Array(text.utf8)) }
}

private struct Parser {
  let bytes: [UInt8]
  var index = 0

  init(bytes: [UInt8]) { self.bytes = bytes }

  func error(_ reason: String) -> JSONParseError { JSONParseError(offset: index, reason: reason) }

  mutating func skipSpace() {
    while index < bytes.count, [0x20, 0x09, 0x0a, 0x0d].contains(bytes[index]) { index += 1 }
  }

  mutating func expect(_ literal: String) throws {
    for b in literal.utf8 {
      guard index < bytes.count, bytes[index] == b else { throw error("expected \(literal)") }
      index += 1
    }
  }

  mutating func value(depth: Int) throws -> JSONValue {
    guard depth < 64 else { throw error("nested deeper than 64") }
    guard index < bytes.count else { throw error("unexpected end") }
    switch bytes[index] {
    case UInt8(ascii: "n"):
      try expect("null")
      return .null
    case UInt8(ascii: "t"):
      try expect("true")
      return .bool(true)
    case UInt8(ascii: "f"):
      try expect("false")
      return .bool(false)
    case UInt8(ascii: "\""): return .string(try string())
    case UInt8(ascii: "["): return try array(depth: depth)
    case UInt8(ascii: "{"): return try object(depth: depth)
    case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return try number()
    default: throw error("unexpected character")
    }
  }

  mutating func array(depth: Int) throws -> JSONValue {
    index += 1
    var out: [JSONValue] = []
    skipSpace()
    if index < bytes.count, bytes[index] == UInt8(ascii: "]") {
      index += 1
      return .array(out)
    }
    while true {
      skipSpace()
      out.append(try value(depth: depth + 1))
      skipSpace()
      guard index < bytes.count else { throw error("unterminated array") }
      if bytes[index] == UInt8(ascii: ",") {
        index += 1
        continue
      }
      if bytes[index] == UInt8(ascii: "]") {
        index += 1
        return .array(out)
      }
      throw error("expected , or ]")
    }
  }

  mutating func object(depth: Int) throws -> JSONValue {
    index += 1
    var out: [String: JSONValue] = [:]
    skipSpace()
    if index < bytes.count, bytes[index] == UInt8(ascii: "}") {
      index += 1
      return .object(out)
    }
    while true {
      skipSpace()
      guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else { throw error("expected a key") }
      let keyAt = index
      let key = try string()
      guard out[key] == nil else { throw JSONParseError(offset: keyAt, reason: "duplicate key \"\(key)\"") }
      skipSpace()
      try expect(":")
      skipSpace()
      out[key] = try value(depth: depth + 1)
      skipSpace()
      guard index < bytes.count else { throw error("unterminated object") }
      if bytes[index] == UInt8(ascii: ",") {
        index += 1
        continue
      }
      if bytes[index] == UInt8(ascii: "}") {
        index += 1
        return .object(out)
      }
      throw error("expected , or }")
    }
  }

  mutating func hex4() throws -> UInt32 {
    guard index + 4 <= bytes.count else { throw error("short \\u escape") }
    var v: UInt32 = 0
    for _ in 0..<4 {
      let c = bytes[index]
      let d: UInt32
      switch c {
      case UInt8(ascii: "0")...UInt8(ascii: "9"): d = UInt32(c - UInt8(ascii: "0"))
      case UInt8(ascii: "a")...UInt8(ascii: "f"): d = UInt32(c - UInt8(ascii: "a") + 10)
      case UInt8(ascii: "A")...UInt8(ascii: "F"): d = UInt32(c - UInt8(ascii: "A") + 10)
      default: throw error("bad \\u escape")
      }
      v = v << 4 | d
      index += 1
    }
    return v
  }

  mutating func string() throws -> String {
    index += 1
    var out: [UInt8] = []
    while true {
      guard index < bytes.count else { throw error("unterminated string") }
      let c = bytes[index]
      if c == UInt8(ascii: "\"") {
        index += 1
        break
      }
      if c < 0x20 { throw error("control character in string") }
      if c != UInt8(ascii: "\\") {
        out.append(c)
        index += 1
        continue
      }
      index += 1
      guard index < bytes.count else { throw error("unterminated escape") }
      let e = bytes[index]
      index += 1
      switch e {
      case UInt8(ascii: "\""): out.append(0x22)
      case UInt8(ascii: "\\"): out.append(0x5c)
      case UInt8(ascii: "/"): out.append(0x2f)
      case UInt8(ascii: "b"): out.append(0x08)
      case UInt8(ascii: "f"): out.append(0x0c)
      case UInt8(ascii: "n"): out.append(0x0a)
      case UInt8(ascii: "r"): out.append(0x0d)
      case UInt8(ascii: "t"): out.append(0x09)
      case UInt8(ascii: "u"):
        var scalar = try hex4()
        if (0xd800..<0xdc00).contains(scalar) {
          try expect("\\u")
          let low = try hex4()
          guard (0xdc00..<0xe000).contains(low) else { throw error("unpaired surrogate") }
          scalar = 0x10000 + ((scalar - 0xd800) << 10) + (low - 0xdc00)
        } else if (0xdc00..<0xe000).contains(scalar) {
          throw error("unpaired surrogate")
        }
        guard let u = Unicode.Scalar(scalar) else { throw error("bad code point") }
        out.append(contentsOf: Array(String(Character(u)).utf8))
      default: throw error("bad escape")
      }
    }
    // decoding repairs invalid UTF-8; a repaired string no longer round-trips to the same bytes
    let s = String(decoding: out, as: UTF8.self)
    guard Array(s.utf8) == out else { throw error("invalid UTF-8") }
    return s
  }

  mutating func number() throws -> JSONValue {
    let start = index
    var integral = true
    if bytes[index] == UInt8(ascii: "-") { index += 1 }
    func digits() -> Int {
      let s = index
      while index < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[index]) { index += 1 }
      return index - s
    }
    guard index < bytes.count else { throw error("bad number") }
    if bytes[index] == UInt8(ascii: "0") {
      index += 1
    } else if digits() == 0 {
      throw error("bad number")
    }
    if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
      integral = false
      index += 1
      guard digits() > 0 else { throw error("bad fraction") }
    }
    if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
      integral = false
      index += 1
      if index < bytes.count, bytes[index] == UInt8(ascii: "+") || bytes[index] == UInt8(ascii: "-") { index += 1 }
      guard digits() > 0 else { throw error("bad exponent") }
    }
    let text = String(decoding: bytes[start..<index], as: UTF8.self)
    if integral, let i = Int(text) { return .integer(i) }
    guard let d = Double(text), d.isFinite else { throw JSONParseError(offset: start, reason: "number out of range") }
    return .number(d)
  }
}
