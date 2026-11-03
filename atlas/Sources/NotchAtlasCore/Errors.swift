// Typed errors that surface as stable codes in JSON output.

/// The codes every NotchAtlas and Notched tool reports in `--json` output.
public enum ErrorCode: String, Sendable, CaseIterable {
  case permission, display, profile, capture, encoder, file, timeout, usage
}

/// A failure with a stable code and a message for people.
public struct AtlasError: Error, Equatable, Sendable, CustomStringConvertible {
  public let code: ErrorCode
  public let message: String

  public init(_ code: ErrorCode, _ message: String) {
    self.code = code
    self.message = message
  }

  public var description: String { message }

  /// `{"ok": false, "error": code, "message": message}`.
  public var json: JSONValue {
    .object(["ok": .bool(false), "error": .string(code.rawValue), "message": .string(message)])
  }
}
