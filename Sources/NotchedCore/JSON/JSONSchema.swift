// A JSON Schema (draft 2020-12) validator for the keywords the profile schema uses, so `notched validate` and the
// tests check documents against `schema/profile.schema.json` itself rather than a copy of its rules.
//
// Supported: type (string or list), enum, const, required, properties, additionalProperties (boolean or schema),
// items, minItems, maxItems, minimum, maximum, exclusiveMinimum, exclusiveMaximum, minLength, pattern (anchored
// subset, see below), $ref to "#/$defs/NAME", allOf, anyOf, oneOf. Annotation keywords ($schema, $id, title,
// description, $comment, examples) are ignored. Any other keyword is an error, so the schema cannot silently use a
// rule this validator does not apply.

/// One failure: where in the document, and what.
public struct SchemaViolation: Equatable, Sendable, CustomStringConvertible {
  public let path: String
  public let message: String
  public var description: String { "\(path.isEmpty ? "/" : path): \(message)" }
}

public enum JSONSchemaError: Error, Equatable {
  case unsupportedKeyword(String, at: String)
  case badReference(String)
  case badSchema(String)
}

public struct JSONSchema: Sendable {
  public let root: JSONValue

  private static let annotations: Set<String> = [
    "$schema", "$id", "title", "description", "$comment", "examples", "$defs", "default",
  ]
  private static let supported: Set<String> = [
    "type", "enum", "const", "required", "properties", "additionalProperties", "items", "minItems", "maxItems",
    "minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum", "minLength", "pattern", "$ref", "allOf", "anyOf",
    "oneOf",
  ]

  /// Checks that every keyword in `root` is supported.
  public init(_ root: JSONValue) throws {
    self.root = root
    try JSONSchema.checkKeywords(root, at: "#")
  }

  private static func checkKeywords(_ s: JSONValue, at path: String) throws {
    if case .bool = s { return }
    guard let o = s.objectValue else { throw JSONSchemaError.badSchema("\(path) is not a schema") }
    for (k, v) in o {
      if annotations.contains(k) {
        if k == "$defs", let defs = v.objectValue {
          for (name, d) in defs { try checkKeywords(d, at: "\(path)/$defs/\(name)") }
        }
        continue
      }
      guard supported.contains(k) else { throw JSONSchemaError.unsupportedKeyword(k, at: path) }
      switch k {
      case "properties":
        for (name, p) in v.objectValue ?? [:] { try checkKeywords(p, at: "\(path)/properties/\(name)") }
      case "items", "additionalProperties":
        if v.boolValue == nil { try checkKeywords(v, at: "\(path)/\(k)") }
      case "allOf", "anyOf", "oneOf":
        for (i, p) in (v.arrayValue ?? []).enumerated() { try checkKeywords(p, at: "\(path)/\(k)/\(i)") }
      case "pattern":
        guard let p = v.stringValue, Pattern(p) != nil else { throw JSONSchemaError.badSchema("\(path): pattern") }
      default: break
      }
    }
  }

  /// Every violation of the schema by `document`; empty when it conforms.
  public func validate(_ document: JSONValue) throws -> [SchemaViolation] {
    var out: [SchemaViolation] = []
    try check(document, against: root, path: "", into: &out)
    return out
  }

  private func resolve(_ ref: String) throws -> JSONValue {
    let prefix = "#/$defs/"
    guard ref.hasPrefix(prefix), let def = root["$defs"]?[String(ref.dropFirst(prefix.count))] else {
      throw JSONSchemaError.badReference(ref)
    }
    return def
  }

  private func check(_ v: JSONValue, against s: JSONValue, path: String, into out: inout [SchemaViolation]) throws {
    if let b = s.boolValue {
      if !b { out.append(SchemaViolation(path: path, message: "not allowed")) }
      return
    }
    guard let schema = s.objectValue else { return }
    func fail(_ m: String) { out.append(SchemaViolation(path: path, message: m)) }

    if let ref = schema["$ref"]?.stringValue { try check(v, against: try resolve(ref), path: path, into: &out) }
    if let types = schema["type"] {
      let allowed = types.arrayValue?.compactMap(\.stringValue) ?? [types.stringValue ?? ""]
      let actual = v.typeName
      let ok =
        allowed.contains(actual) || (actual == "integer" && allowed.contains("number"))
        || (actual == "number" && allowed.contains("integer") && v.intValue != nil)
      if !ok {
        fail("is \(actual), expected \(allowed.joined(separator: " or "))")
        return
      }
    }
    if let options = schema["enum"]?.arrayValue, !options.contains(where: { equalJSON($0, v) }) {
      fail("is not one of the allowed values")
    }
    if let c = schema["const"], !equalJSON(c, v) { fail("is not the required constant") }

    if let x = v.doubleValue {
      if let m = schema["minimum"]?.doubleValue, x < m { fail("\(x) is below the minimum \(m)") }
      if let m = schema["maximum"]?.doubleValue, x > m { fail("\(x) is above the maximum \(m)") }
      if let m = schema["exclusiveMinimum"]?.doubleValue, x <= m { fail("\(x) is not above \(m)") }
      if let m = schema["exclusiveMaximum"]?.doubleValue, x >= m { fail("\(x) is not below \(m)") }
    }
    if let str = v.stringValue {
      if let m = schema["minLength"]?.intValue, str.unicodeScalars.count < m { fail("is shorter than \(m)") }
      if let p = schema["pattern"]?.stringValue, let pattern = Pattern(p), !pattern.matches(str) {
        fail("does not match \(p)")
      }
    }
    if let items = v.arrayValue {
      if let m = schema["minItems"]?.intValue, items.count < m { fail("has \(items.count) items, fewer than \(m)") }
      if let m = schema["maxItems"]?.intValue, items.count > m { fail("has \(items.count) items, more than \(m)") }
      if let itemSchema = schema["items"] {
        for (i, item) in items.enumerated() { try check(item, against: itemSchema, path: "\(path)/\(i)", into: &out) }
      }
    }
    if let o = v.objectValue {
      for key in schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? [] where o[key] == nil {
        fail("is missing \"\(key)\"")
      }
      let props = schema["properties"]?.objectValue ?? [:]
      for (key, value) in o {
        if let p = props[key] {
          try check(value, against: p, path: "\(path)/\(key)", into: &out)
        } else if let extra = schema["additionalProperties"] {
          try check(value, against: extra, path: "\(path)/\(key)", into: &out)
        }
      }
    }
    if let all = schema["allOf"]?.arrayValue {
      for sub in all { try check(v, against: sub, path: path, into: &out) }
    }
    if let any = schema["anyOf"]?.arrayValue {
      var passed = false
      for sub in any where !passed {
        var tmp: [SchemaViolation] = []
        try check(v, against: sub, path: path, into: &tmp)
        passed = tmp.isEmpty
      }
      if !passed { fail("matches none of anyOf") }
    }
    if let one = schema["oneOf"]?.arrayValue {
      var count = 0
      for sub in one {
        var tmp: [SchemaViolation] = []
        try check(v, against: sub, path: path, into: &tmp)
        if tmp.isEmpty { count += 1 }
      }
      if count != 1 { fail("matches \(count) of oneOf, expected exactly 1") }
    }
  }
}

/// Equality as JSON Schema defines it: 1 and 1.0 are equal.
private func equalJSON(_ a: JSONValue, _ b: JSONValue) -> Bool {
  if let x = a.doubleValue, let y = b.doubleValue { return x == y }
  return a == b
}

/// The pattern subset the schema uses: `^` ... `$` anchored sequences of literal characters, `.`, character classes
/// (`[a-z0-9,._-]`, and negated `[^\r\n]`, with `\n`, `\r` and `\t` escapes), and the quantifiers `+`, `*`, `?`, `{n}`, `{n,m}`. Anything else is refused when the
/// schema is loaded.
public struct Pattern: Sendable {
  private struct Atom: Sendable {
    let set: [ClosedRange<UInt32>]?  // nil matches any character
    let negated: Bool  // a `[^...]` class: matches what the set does not
    let min: Int
    let max: Int
  }
  private let atoms: [Atom]

  public init?(_ source: String) {
    var chars = Array(source.unicodeScalars)
    guard chars.first == "^", chars.last == "$" else { return nil }
    chars = Array(chars.dropFirst().dropLast())
    var atoms: [Atom] = []
    var i = 0
    while i < chars.count {
      var set: [ClosedRange<UInt32>]?
      var negated = false
      let c = chars[i]
      if c == "[" {
        var ranges: [ClosedRange<UInt32>] = []
        i += 1
        guard i < chars.count else { return nil }
        if chars[i] == "^" {
          negated = true
          i += 1
        }
        guard i < chars.count, chars[i] != "]" else { return nil }
        while i < chars.count, chars[i] != "]" {
          var lo = chars[i]
          if lo == "\\" {
            i += 1
            guard i < chars.count else { return nil }
            lo = Pattern.escaped(chars[i])
          }
          var hi = lo
          if i + 2 < chars.count, chars[i + 1] == "-", chars[i + 2] != "]" {
            i += 2
            hi = chars[i]
            if hi == "\\" {
              i += 1
              guard i < chars.count else { return nil }
              hi = Pattern.escaped(chars[i])
            }
          }
          guard hi.value >= lo.value else { return nil }
          ranges.append(lo.value...hi.value)
          i += 1
        }
        guard i < chars.count else { return nil }
        i += 1
        set = ranges
      } else if c == "." {
        set = nil
        i += 1
      } else if c == "\\" {
        guard i + 1 < chars.count, !"dDwWsSbB".unicodeScalars.contains(chars[i + 1]) else { return nil }
        let literal = Pattern.escaped(chars[i + 1]).value
        set = [literal...literal]
        i += 2
      } else {
        guard !"()|^$+*?{}]".unicodeScalars.contains(c) else { return nil }
        set = [c.value...c.value]
        i += 1
      }
      var lo = 1
      var hi = 1
      if i < chars.count {
        switch chars[i] {
        case "+":
          lo = 1
          hi = Int.max
          i += 1
        case "*":
          lo = 0
          hi = Int.max
          i += 1
        case "?":
          lo = 0
          hi = 1
          i += 1
        case "{":
          guard let close = chars[i...].firstIndex(of: "}") else { return nil }
          let body = String(String.UnicodeScalarView(chars[(i + 1)..<close]))
          let parts = body.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
          guard let a = Int(parts[0]) else { return nil }
          lo = a
          hi = parts.count == 1 ? a : (Int(parts[1]) ?? Int.max)
          guard parts.count <= 2, hi >= lo else { return nil }
          i = close + 1
        default: break
        }
      }
      atoms.append(Atom(set: set, negated: negated, min: lo, max: hi))
    }
    self.atoms = atoms
  }

  public func matches(_ s: String) -> Bool {
    let chars = Array(s.unicodeScalars)
    // backtracking over atoms; patterns are short
    func match(_ a: Int, _ p: Int) -> Bool {
      if a == atoms.count { return p == chars.count }
      let atom = atoms[a]
      var n = 0
      while n < atom.max, p + n < chars.count, accepts(atom, chars[p + n]) { n += 1 }
      if n < atom.min { return false }
      while n >= atom.min {
        if match(a + 1, p + n) { return true }
        n -= 1
      }
      return false
    }
    return match(0, 0)
  }

  private func accepts(_ atom: Atom, _ c: Unicode.Scalar) -> Bool {
    guard let set = atom.set else { return true }
    return set.contains { $0.contains(c.value) } != atom.negated
  }

  /// The character an escape stands for: `\n`, `\r` and `\t` are line feed, carriage return and tab; any other escaped
  /// character stands for itself.
  private static func escaped(_ c: Unicode.Scalar) -> Unicode.Scalar {
    switch c {
    case "n": return "\n"
    case "r": return "\r"
    case "t": return "\t"
    default: return c
    }
  }
}
