// JSONValue: a JSON document as a value, with its own parser and canonical writer, so serialisation is identical on
// every platform and never depends on Foundation's JSON number formatting or key order.

/// A JSON value. Numbers are either integers or fixed-precision decimals: canonical output writes `.integer` without a
/// fraction and `.number` with exactly three decimal places (0.001 resolution).
public enum JSONValue: Equatable, Sendable {
  case null
  case bool(Bool)
  case integer(Int)
  case number(Double)
  case string(String)
  case array([JSONValue])
  case object([String: JSONValue])

  public subscript(key: String) -> JSONValue? {
    if case .object(let o) = self { return o[key] }
    return nil
  }
  /// The array element at `index`; nil when this is not an array or the index is out of range.
  public subscript(index: Int) -> JSONValue? {
    guard case .array(let a) = self, a.indices.contains(index) else { return nil }
    return a[index]
  }

  public var objectValue: [String: JSONValue]? { if case .object(let o) = self { return o } else { return nil } }
  public var arrayValue: [JSONValue]? { if case .array(let a) = self { return a } else { return nil } }
  public var stringValue: String? { if case .string(let s) = self { return s } else { return nil } }
  public var boolValue: Bool? { if case .bool(let b) = self { return b } else { return nil } }
  public var isNull: Bool { self == .null }

  /// An integer, or a decimal with no fractional part.
  public var intValue: Int? {
    switch self {
    case .integer(let i): return i
    case .number(let d) where d.rounded() == d && abs(d) < 9e15: return Int(d)
    default: return nil
    }
  }

  /// Any number as a Double.
  public var doubleValue: Double? {
    switch self {
    case .integer(let i): return Double(i)
    case .number(let d): return d
    default: return nil
    }
  }

  /// The JSON Schema type name: null, boolean, integer, number, string, array, or object.
  public var typeName: String {
    switch self {
    case .null: return "null"
    case .bool: return "boolean"
    case .integer: return "integer"
    case .number: return "number"
    case .string: return "string"
    case .array: return "array"
    case .object: return "object"
    }
  }
}
