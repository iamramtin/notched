// Typed errors that surface as stable codes in JSON output.

/// The codes every Notched tool reports in `--json` output.
public enum ErrorCode: String, Sendable, CaseIterable {
  case display, profile, file, usage
}

/// A failure with a stable code and a message for people.
public struct NotchedError: Error, Equatable, Sendable, CustomStringConvertible {
  public let code: ErrorCode
  public let message: String
  /// A shorter text for a terminal, when `message` carries more than a person needs; `--json` keeps `message`.
  public let brief: String?

  public init(_ code: ErrorCode, _ message: String, brief: String? = nil) {
    self.code = code
    self.message = message
    self.brief = brief
  }

  public static func == (a: NotchedError, b: NotchedError) -> Bool { a.code == b.code && a.message == b.message }

  public var description: String { message }

  /// The exit status a command line gives for this failure: 2 for usage, 1 otherwise.
  public var exitStatus: Int32 {
    switch code {
    case .usage: return 2
    default: return 1
    }
  }

  /// `{"ok": false, "error": code, "message": message}`.
  public var json: JSONValue {
    .object(["ok": .bool(false), "error": .string(code.rawValue), "message": .string(message)])
  }
}
