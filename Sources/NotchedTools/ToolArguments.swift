import NotchedCore

/// A tool call's arguments, read by name and JSON type. A present argument of another type, null included, is a usage
/// error naming it and the type (`offset must be a number`); an absent one is nil. An integer is a number, and a whole
/// decimal such as `2.0` is an integer, as the schema validator reads them.
struct ToolArguments: Sendable {
  private let values: [String: JSONValue]

  /// The arguments of a call to a tool with input `schema`. Every declared property that is present is checked
  /// against its schema type here, so no order of reads in a tool can leave a wrong type unseen.
  init(_ arguments: JSONValue, schema: JSONValue) throws {
    values = arguments.objectValue ?? [:]
    for (name, property) in (schema["properties"]?.objectValue ?? [:]).sorted(by: { $0.key < $1.key }) {
      guard values[name] != nil else { continue }
      switch property["type"]?.stringValue {
      case "string": _ = try string(name)
      case "number": _ = try number(name)
      case "integer": _ = try integer(name)
      case "array": _ = try array(name)
      case "object": _ = try object(name)
      case "boolean": _ = try boolean(name)
      default: throw NotchedError(.usage, "\(name) has a schema type this server cannot read")
      }
    }
  }

  /// Whether the argument is given, whatever its value.
  func has(_ name: String) -> Bool { values[name] != nil }

  func string(_ name: String) throws -> String? { try read(name, "a string", \.stringValue) }
  func number(_ name: String) throws -> Double? { try read(name, "a number", \.doubleValue) }
  func integer(_ name: String) throws -> Int? { try read(name, "an integer", \.intValue) }
  func array(_ name: String) throws -> [JSONValue]? { try read(name, "an array", \.arrayValue) }
  func object(_ name: String) throws -> JSONValue? { try read(name, "an object") { $0.objectValue == nil ? nil : $0 } }
  func boolean(_ name: String) throws -> Bool? { try read(name, "a boolean", \.boolValue) }

  private func read<T>(_ name: String, _ article: String, _ extract: (JSONValue) -> T?) throws -> T? {
    guard let v = values[name] else { return nil }
    guard let t = extract(v) else { throw NotchedError(.usage, "\(name) must be \(article)") }
    return t
  }
}
