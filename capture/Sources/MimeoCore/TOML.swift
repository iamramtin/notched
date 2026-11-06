// TOML for the config file: the part of TOML 1.0 a config needs, read with positions so a key's value can be
// replaced in place, keeping the file's comments and layout.
//
// Read: comments; bare, quoted, and dotted keys; [tables] and [[arrays of tables]]; basic and literal strings on one
// line; integers (decimal, 0x, 0o, 0b, with underscores); floats (including inf and nan); booleans; arrays over any
// number of lines; inline tables. Refused, with the line and column: multi-line strings, dates and times, and
// anything malformed, such as a key defined twice.
import Foundation
import NotchedCore

public indirect enum TOMLValue: Equatable, Sendable {
  case string(String)
  case integer(Int)
  case float(Double)
  case bool(Bool)
  case array([TOMLValue])
  case table([String: TOMLValue])

  public subscript(key: String) -> TOMLValue? {
    if case .table(let t) = self { return t[key] }
    return nil
  }

  /// The value at a dotted path of keys.
  public func value(at path: [String]) -> TOMLValue? {
    var v: TOMLValue? = self
    for k in path { v = v?[k] }
    return v
  }

  /// The value as TOML text: strings quoted and escaped, floats always with a point or exponent.
  public var text: String {
    switch self {
    case .string(let s): return quoted(s)
    case .integer(let i): return String(i)
    case .float(let d):
      if d.isNaN { return "nan" }
      if d.isInfinite { return d < 0 ? "-inf" : "inf" }
      let s = String(d)
      return s.contains(".") || s.contains("e") ? s : s + ".0"
    case .bool(let b): return b ? "true" : "false"
    case .array(let a): return "[" + a.map(\.text).joined(separator: ", ") + "]"
    case .table(let t):
      return "{" + t.keys.sorted().map { "\(keyText($0)) = \(t[$0]!.text)" }.joined(separator: ", ") + "}"
    }
  }

  /// The type's name, for messages.
  public var typeName: String {
    switch self {
    case .string: return "a string"
    case .integer: return "an integer"
    case .float: return "a float"
    case .bool: return "a boolean"
    case .array: return "an array"
    case .table: return "a table"
    }
  }
}

func quoted(_ s: String) -> String {
  var out = "\""
  for u in s.unicodeScalars {
    switch u {
    case "\"": out += "\\\""
    case "\\": out += "\\\\"
    case "\n": out += "\\n"
    case "\t": out += "\\t"
    case "\r": out += "\\r"
    case "\u{08}": out += "\\b"
    case "\u{0C}": out += "\\f"
    default:
      if u.value < 0x20 || u.value == 0x7F {
        out += String(format: "\\u%04X", u.value)
      } else {
        out.unicodeScalars.append(u)
      }
    }
  }
  return out + "\""
}

func keyText(_ k: String) -> String {
  let bare = !k.isEmpty && k.unicodeScalars.allSatisfy { isBareKey(UInt8(truncatingIfNeeded: $0.value)) && $0.isASCII }
  return bare ? k : quoted(k)
}

func isBareKey(_ c: UInt8) -> Bool {
  (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || (c >= 0x30 && c <= 0x39) || c == 0x2D || c == 0x5F
}

public struct TOMLError: Error, Equatable, Sendable, CustomStringConvertible {
  public let line: Int
  public let column: Int
  public let message: String
  public var description: String { "line \(line), column \(column): \(message)" }

  public init(line: Int, column: Int, message: String) {
    self.line = line
    self.column = column
    self.message = message
  }
}

/// A parsed TOML document: its value, and where each key's value lies in the text.
public struct TOMLDocument: Sendable {
  public private(set) var text: String
  public private(set) var root: TOMLValue
  /// Each key path's value, as a byte range of `text`, for keys defined with `key = value`.
  var spans: [[String]: Range<Int>] = [:]
  /// The byte range of each `key = value` line, newline included.
  var lines: [[String]: Range<Int>] = [:]
  /// Each [table] header's path and the byte offset just after the last key line in its section.
  var sectionEnds: [[String]: Int] = [:]
  /// Where the root table's keys end: before the first header.
  var rootEnd = 0

  public init(_ text: String) throws {
    self.text = text
    var p = TOMLParser(Array(text.utf8))
    root = try p.document()
    spans = p.spans
    lines = p.lines
    sectionEnds = p.sectionEnds
    rootEnd = p.rootEnd
  }

  /// Sets the value at `path`, keeping comments and layout: an existing value is replaced where it is written;
  /// a new key goes at the end of its table's section, or into a new section at the end of the file.
  public mutating func set(_ path: [String], _ value: TOMLValue) throws {
    guard !path.isEmpty else { throw NotchedError(.usage, "an empty key") }
    var bytes = Array(text.utf8)
    if let span = spans[path] {
      bytes.replaceSubrange(span, with: Array(value.text.utf8))
    } else {
      let table = Array(path.dropLast())
      let line = Array("\(keyText(path.last!)) = \(value.text)\n".utf8)
      if table.isEmpty {
        bytes.insert(contentsOf: line, at: rootEnd)
      } else if let end = sectionEnds[table] {
        bytes.insert(contentsOf: line, at: end)
      } else if root.value(at: table) != nil {
        throw NotchedError(
          .usage, "\(table.joined(separator: ".")) is not a [table] section in the file; edit it by hand")
      } else {
        if let last = bytes.last, last != 0x0a { bytes.append(0x0a) }
        if !bytes.isEmpty { bytes.append(0x0a) }
        bytes += Array("[\(table.map(keyText).joined(separator: "."))]\n".utf8) + line
      }
    }
    try self = TOMLDocument(String(decoding: bytes, as: UTF8.self))
  }

  /// Removes the line that defines `path`. A key defined inside an inline table or array cannot be removed alone.
  public mutating func remove(_ path: [String]) throws {
    guard let line = lines[path] else {
      if root.value(at: path) == nil { return }
      throw NotchedError(.usage, "\(path.joined(separator: ".")) is not on a line of its own; edit it by hand")
    }
    var bytes = Array(text.utf8)
    bytes.removeSubrange(line)
    try self = TOMLDocument(String(decoding: bytes, as: UTF8.self))
  }
}

struct TOMLParser {
  let b: [UInt8]
  var i = 0
  var spans: [[String]: Range<Int>] = [:]
  var lines: [[String]: Range<Int>] = [:]
  var sectionEnds: [[String]: Int] = [:]
  var rootEnd = 0
  /// Tables made by headers or dotted keys, and those closed to further definition (inline tables).
  var defined = Set<[String]>()
  var inlineTables = Set<[String]>()
  /// Tables made by `key = { … }` or by dotted keys, which no header may open again.
  var valueTables = Set<[String]>()

  init(_ bytes: [UInt8]) { b = bytes }

  func fail(_ message: String, at pos: Int? = nil) -> TOMLError {
    let p = min(pos ?? i, b.count)
    var line = 1
    var col = 1
    for k in 0..<p {
      if b[k] == 0x0a {
        line += 1
        col = 1
      } else if b[k] & 0xC0 != 0x80 {
        col += 1
      }
    }
    return TOMLError(line: line, column: col, message: message)
  }

  var atEnd: Bool { i >= b.count }
  var peek: UInt8? { i < b.count ? b[i] : nil }

  mutating func spaces() {
    while let c = peek, c == 0x20 || c == 0x09 { i += 1 }
  }

  /// Spaces, then a comment, then the end of a line or of the text.
  mutating func lineEnd() throws {
    spaces()
    if peek == 0x23 {
      while let c = peek, c != 0x0a {
        if c < 0x20 && c != 0x09 && c != 0x0d { throw fail("a control character in a comment") }
        i += 1
      }
    }
    if peek == 0x0d { i += 1 }
    guard atEnd || peek == 0x0a else { throw fail("expected the end of the line") }
    if peek == 0x0a { i += 1 }
  }

  /// Blank lines, comments, and newlines, inside arrays.
  mutating func gaps() throws {
    while true {
      spaces()
      if peek == 0x23 {
        while let c = peek, c != 0x0a { i += 1 }
      }
      if peek == 0x0d, i + 1 < b.count, b[i + 1] == 0x0a { i += 1 }
      if peek == 0x0a {
        i += 1
        continue
      }
      return
    }
  }

  mutating func document() throws -> TOMLValue {
    var root: [String: TOMLValue] = [:]
    var current: [String] = []
    var currentIsArrayElement = false
    var seenHeader = false
    while !atEnd {
      let lineStart = i
      spaces()
      if peek == 0x23 || peek == 0x0a || peek == 0x0d || atEnd {
        try lineEnd()
        continue
      }
      if peek == 0x5B {
        // a header
        let headerStart = i
        if !seenHeader { rootEnd = lineStart }
        seenHeader = true
        let isArray = i + 1 < b.count && b[i + 1] == 0x5B
        i += isArray ? 2 : 1
        spaces()
        let path = try keyPath()
        spaces()
        guard peek == 0x5D, !isArray || (i + 1 < b.count && b[i + 1] == 0x5D) else {
          throw fail(isArray ? "expected ]] to close the header" : "expected ] to close the header")
        }
        i += isArray ? 2 : 1
        try lineEnd()
        if isArray {
          try appendTable(&root, path, at: headerStart)
          currentIsArrayElement = true
        } else {
          guard !defined.contains(path), !valueTables.contains(path) else {
            throw fail("the table [\(path.joined(separator: "."))] is defined twice", at: headerStart)
          }
          try ensureTable(&root, path, at: headerStart, header: true)
          defined.insert(path)
          currentIsArrayElement = false
        }
        current = path
        sectionEnds[path] = i
        continue
      }
      // key = value
      let keyStart = i
      let key = try keyPath()
      spaces()
      guard peek == 0x3D else { throw fail("expected = after the key") }
      i += 1
      spaces()
      let valueStart = i
      let value = try self.value(path: current + key)
      let valueEnd = i
      try lineEnd()
      let full = current + key
      try insert(&root, current, key, value, at: keyStart, intoArrayElement: currentIsArrayElement)
      if !currentIsArrayElement {
        for k in 1..<(key.count + 1) where k < key.count || value.tableValue != nil {
          valueTables.insert(current + key.prefix(k))
        }
      }
      if !currentIsArrayElement {
        spans[full] = valueStart..<valueEnd
        lines[full] = lineStart..<i
      }
      if seenHeader { sectionEnds[current] = i } else { rootEnd = i }
    }
    if !seenHeader { rootEnd = b.count }
    return .table(root)
  }

  mutating func keyPath() throws -> [String] {
    var path = [try simpleKey()]
    while true {
      spaces()
      guard peek == 0x2E else { return path }
      i += 1
      spaces()
      path.append(try simpleKey())
    }
  }

  mutating func simpleKey() throws -> String {
    if peek == 0x22 { return try basicString() }
    if peek == 0x27 { return try literalString() }
    let s = i
    while let c = peek, isBareKey(c) { i += 1 }
    guard i > s else { throw fail("expected a key") }
    return String(decoding: b[s..<i], as: UTF8.self)
  }

  mutating func value(path: [String]) throws -> TOMLValue {
    guard let c = peek else { throw fail("expected a value") }
    switch c {
    case 0x22:
      if i + 2 < b.count, b[i + 1] == 0x22, b[i + 2] == 0x22 { throw fail("multi-line strings are not supported") }
      return .string(try basicString())
    case 0x27:
      if i + 2 < b.count, b[i + 1] == 0x27, b[i + 2] == 0x27 { throw fail("multi-line strings are not supported") }
      return .string(try literalString())
    case 0x5B: return try array(path: path)
    case 0x7B: return try inlineTable(path: path)
    case 0x74, 0x66:
      for (word, v) in [("true", true), ("false", false)] where matches(word) {
        i += word.utf8.count
        return .bool(v)
      }
      throw fail("expected a value")
    default: return try number()
    }
  }

  func matches(_ word: String) -> Bool {
    let w = Array(word.utf8)
    guard i + w.count <= b.count, Array(b[i..<(i + w.count)]) == w else { return false }
    return i + w.count == b.count || !isBareKey(b[i + w.count])
  }

  mutating func number() throws -> TOMLValue {
    let s = i
    while let c = peek, isBareKey(c) || c == 0x2B || c == 0x2E || c == 0x3A {
      // a sign, digits, letters for prefixes and exponents, points, and (to refuse them) the colons of times
      i += 1
      if c == 0x65 || c == 0x45, peek == 0x2B || peek == 0x2D { i += 1 }
    }
    let raw = String(decoding: b[s..<i], as: UTF8.self)
    guard !raw.isEmpty else { throw fail("expected a value", at: s) }
    if raw.contains(":") || (raw.count >= 10 && raw.dropFirst(4).first == "-" && raw.first?.isNumber == true) {
      throw fail("dates and times are not supported", at: s)
    }
    if ["inf", "+inf"].contains(raw) { return .float(.infinity) }
    if raw == "-inf" { return .float(-.infinity) }
    if ["nan", "+nan", "-nan"].contains(raw) { return .float(.nan) }
    // underscores only between digits
    let chars = Array(raw)
    for (k, ch) in chars.enumerated() where ch == "_" {
      guard k > 0, k < chars.count - 1, chars[k - 1].isHexDigit, chars[k + 1].isHexDigit else {
        throw fail("an underscore must sit between digits", at: s)
      }
    }
    let clean = raw.replacingOccurrences(of: "_", with: "")
    for (prefix, radix) in [("0x", 16), ("0o", 8), ("0b", 2)] where clean.hasPrefix(prefix) {
      guard let v = Int(clean.dropFirst(2), radix: radix) else { throw fail("\(raw) is not a valid integer", at: s) }
      return .integer(v)
    }
    let digits = clean.drop { $0 == "+" || $0 == "-" }
    if digits.count > 1 && digits.first == "0" && digits.dropFirst().first?.isNumber == true {
      throw fail("leading zeros are not allowed: \(raw)", at: s)
    }
    if clean.contains(where: { $0 == "." || $0 == "e" || $0 == "E" }) {
      guard !clean.hasSuffix("."), !clean.contains(".e"), !clean.contains(".E"), !digits.hasPrefix("."),
        let v = Double(clean)
      else { throw fail("\(raw) is not a valid number", at: s) }
      return .float(v)
    }
    guard let v = Int(clean) else { throw fail("\(raw) is not a valid value", at: s) }
    return .integer(v)
  }

  mutating func basicString() throws -> String {
    let start = i
    i += 1
    var out: [UInt8] = []
    while true {
      guard let c = peek, c != 0x0a else { throw fail("a string is not closed", at: start) }
      i += 1
      if c == 0x22 { break }
      if c == 0x5C {
        guard let e = peek else { throw fail("a string is not closed", at: start) }
        i += 1
        switch e {
        case 0x62: out.append(0x08)
        case 0x74: out.append(0x09)
        case 0x6E: out.append(0x0a)
        case 0x66: out.append(0x0c)
        case 0x72: out.append(0x0d)
        case 0x22: out.append(0x22)
        case 0x5C: out.append(0x5C)
        case 0x75, 0x55:
          let n = e == 0x75 ? 4 : 8
          guard i + n <= b.count, let v = UInt32(String(decoding: b[i..<(i + n)], as: UTF8.self), radix: 16),
            let scalar = Unicode.Scalar(v)
          else { throw fail("a bad \\u escape") }
          i += n
          out += Array(String(Character(scalar)).utf8)
        default: throw fail("an unknown escape \\\(Character(UnicodeScalar(e)))")
        }
        continue
      }
      if c < 0x20 && c != 0x09 { throw fail("a control character in a string") }
      out.append(c)
    }
    return String(decoding: out, as: UTF8.self)
  }

  mutating func literalString() throws -> String {
    let start = i
    i += 1
    let s = i
    while let c = peek, c != 0x27 {
      guard c != 0x0a else { throw fail("a string is not closed", at: start) }
      i += 1
    }
    guard peek == 0x27 else { throw fail("a string is not closed", at: start) }
    let v = String(decoding: b[s..<i], as: UTF8.self)
    i += 1
    return v
  }

  mutating func array(path: [String]) throws -> TOMLValue {
    i += 1
    var items: [TOMLValue] = []
    while true {
      try gaps()
      if peek == 0x5D {
        i += 1
        return .array(items)
      }
      items.append(try value(path: path))
      try gaps()
      if peek == 0x2C {
        i += 1
        continue
      }
      try gaps()
      guard peek == 0x5D else { throw fail("expected , or ] in an array") }
    }
  }

  mutating func inlineTable(path: [String]) throws -> TOMLValue {
    i += 1
    var t: [String: TOMLValue] = [:]
    spaces()
    if peek == 0x7D {
      i += 1
      return .table(t)
    }
    while true {
      spaces()
      let at = i
      let key = try keyPath()
      spaces()
      guard peek == 0x3D else { throw fail("expected = in an inline table") }
      i += 1
      spaces()
      let v = try value(path: path + key)
      var table = TOMLValue.table(t)
      try setNested(&table, key, v, at: at)
      t = table.tableValue ?? [:]
      spaces()
      if peek == 0x2C {
        i += 1
        continue
      }
      guard peek == 0x7D else { throw fail("expected , or } in an inline table") }
      i += 1
      inlineTables.insert(path)
      return .table(t)
    }
  }

  /// Puts `value` at `key` (a dotted path) inside `table`, making intermediate tables.
  func setNested(_ table: inout TOMLValue, _ key: [String], _ value: TOMLValue, at pos: Int) throws {
    guard case .table(var t) = table else { throw fail("\(key.joined(separator: ".")) is not a table", at: pos) }
    if key.count == 1 {
      guard t[key[0]] == nil else { throw fail("the key \(key[0]) is defined twice", at: pos) }
      t[key[0]] = value
    } else {
      var child = t[key[0]] ?? .table([:])
      guard child.tableValue != nil else { throw fail("the key \(key[0]) is not a table", at: pos) }
      try setNested(&child, Array(key.dropFirst()), value, at: pos)
      t[key[0]] = child
    }
    table = .table(t)
  }

  /// Inserts a `key = value` line into the current table, or into the last element of the current array of tables.
  mutating func insert(
    _ root: inout [String: TOMLValue], _ table: [String], _ key: [String], _ value: TOMLValue, at pos: Int,
    intoArrayElement: Bool
  ) throws {
    if inlineTables.contains(where: { table.starts(with: $0) && !$0.isEmpty }) {
      throw fail("an inline table cannot be extended", at: pos)
    }
    var r = TOMLValue.table(root)
    try modify(&r, table, at: pos, lastArrayElement: intoArrayElement) { t in
      try setNested(&t, key, value, at: pos)
    }
    root = r.tableValue ?? [:]
  }

  /// Applies `change` to the table at `path`, descending into the last element of arrays of tables.
  func modify(
    _ v: inout TOMLValue, _ path: [String], at pos: Int, lastArrayElement: Bool,
    _ change: (inout TOMLValue) throws -> Void
  ) throws {
    guard let first = path.first else {
      try change(&v)
      return
    }
    guard case .table(var t) = v else { throw fail("\(first) is not a table", at: pos) }
    var child = t[first] ?? .table([:])
    if case .array(var a) = child {
      guard var last = a.last, last.tableValue != nil else { throw fail("\(first) is not a table", at: pos) }
      try modify(&last, Array(path.dropFirst()), at: pos, lastArrayElement: lastArrayElement, change)
      a[a.count - 1] = last
      child = .array(a)
    } else {
      guard child.tableValue != nil else { throw fail("\(first) is not a table", at: pos) }
      try modify(&child, Array(path.dropFirst()), at: pos, lastArrayElement: lastArrayElement, change)
    }
    t[first] = child
    v = .table(t)
  }

  mutating func ensureTable(_ root: inout [String: TOMLValue], _ path: [String], at pos: Int, header: Bool) throws {
    var r = TOMLValue.table(root)
    try modify(&r, path, at: pos, lastArrayElement: false) { t in
      guard t.tableValue != nil else { throw fail("\(path.joined(separator: ".")) is not a table", at: pos) }
    }
    root = r.tableValue ?? [:]
  }

  mutating func appendTable(_ root: inout [String: TOMLValue], _ path: [String], at pos: Int) throws {
    var r = TOMLValue.table(root)
    try modify(&r, Array(path.dropLast()), at: pos, lastArrayElement: true) { t in
      guard case .table(var tt) = t else { throw fail("not a table", at: pos) }
      let key = path.last!
      switch tt[key] {
      case nil: tt[key] = .array([.table([:])])
      case .array(var a) where a.allSatisfy({ $0.tableValue != nil }) && !defined.contains(path):
        a.append(.table([:]))
        tt[key] = .array(a)
      default: throw fail("\(path.joined(separator: ".")) is not an array of tables", at: pos)
      }
      t = .table(tt)
    }
    root = r.tableValue ?? [:]
  }
}

extension TOMLValue {
  public var tableValue: [String: TOMLValue]? { if case .table(let t) = self { return t } else { return nil } }
  public var arrayValue: [TOMLValue]? { if case .array(let a) = self { return a } else { return nil } }
  public var stringValue: String? { if case .string(let s) = self { return s } else { return nil } }
  public var boolValue: Bool? { if case .bool(let v) = self { return v } else { return nil } }
  public var intValue: Int? { if case .integer(let v) = self { return v } else { return nil } }
  /// An integer or a float, as a Double.
  public var numberValue: Double? {
    switch self {
    case .integer(let v): return Double(v)
    case .float(let v): return v
    default: return nil
    }
  }
}
