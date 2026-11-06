// File names: a template with fields, timestamps independent of the user's locale and calendar, and a suffix when a
// name is taken.
import Foundation
import NotchedCore

/// `2026-11-01` and `15.45.09`, as macOS names screenshots, in the given time zone, whatever the user's locale and
/// calendar.
public func dateAndTime(_ date: Date, timeZone: TimeZone = .current) -> (date: String, time: String) {
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = timeZone
  format.dateFormat = "yyyy-MM-dd'|'HH.mm.ss"
  let parts = format.string(from: date).split(separator: "|").map(String.init)
  return (parts[0], parts[1])
}

/// A file-name template: text with fields in braces.
///
/// - `{date}`: `2026-11-01`
/// - `{time}`: `15.45.09`
/// - `{kind}`: `screenshot` or `recording`
/// - `{display}`: the display's name, such as `built-in`
/// - `{region}`: the preset region, or `region` or `window`
public struct NameTemplate: Equatable, Sendable {
  /// The screenshot name macOS uses: `Screenshot 2026-11-01 at 15.45.09`.
  public static let screenshots = NameTemplate(unchecked: "Screenshot {date} at {time}")
  /// The recording name macOS uses: `Screen Recording 2026-11-01 at 15.45.09`.
  public static let recordings = NameTemplate(unchecked: "Screen Recording {date} at {time}")
  public static let fields = ["date", "time", "kind", "display", "region"]

  public let text: String

  init(unchecked text: String) { self.text = text }

  /// A template, or a usage error naming an unknown field, an unclosed brace, or a path separator.
  public init(_ text: String) throws {
    guard !text.isEmpty else { throw NotchedError(.usage, "the name template is empty") }
    guard !text.contains("/"), !text.contains(":") else {
      throw NotchedError(.usage, "the name template \(text) contains a path separator")
    }
    var rest = Substring(text)
    while let open = rest.firstIndex(of: "{") {
      guard let close = rest[open...].firstIndex(of: "}") else {
        throw NotchedError(.usage, "the name template \(text) has an unclosed {")
      }
      let field = String(rest[rest.index(after: open)..<close])
      guard NameTemplate.fields.contains(field) else {
        throw NotchedError(
          .usage,
          "the name template \(text) has an unknown field {\(field)}; fields are "
            + NameTemplate.fields.map { "{\($0)}" }.joined(separator: ", "))
      }
      rest = rest[rest.index(after: close)...]
    }
    if rest.contains("}") { throw NotchedError(.usage, "the name template \(text) has a } with no {") }
    self.text = text
  }

  /// The name with its fields filled in. Characters a file name cannot hold become `-`.
  public func name(date: Date, timeZone: TimeZone = .current, kind: String, display: String, region: String)
    -> String
  {
    let (d, t) = dateAndTime(date, timeZone: timeZone)
    var out = text
    for (field, value) in [("date", d), ("time", t), ("kind", kind), ("display", display), ("region", region)] {
      out = out.replacingOccurrences(
        of: "{\(field)}", with: value.map { "/:".contains($0) ? "-" : $0 }.map(String.init).joined())
    }
    return out
  }
}

/// `<dir>/<name>.<ext>`, or with ` (2)`, ` (3)`, and so on added, as macOS numbers a taken name, when that name or
/// any of `companions` (other extensions written beside it, such as `notch.png`) is taken.
public func availableURL(
  in dir: URL, name: String, ext: String, companions: [String] = [], exists: (URL) -> Bool
) -> URL {
  func urls(_ base: String) -> [URL] {
    ([ext] + companions).map { dir.appendingPathComponent("\(base).\($0)") }
  }
  var base = name
  var n = 2
  while urls(base).contains(where: exists) {
    base = "\(name) (\(n))"
    n += 1
  }
  return dir.appendingPathComponent("\(base).\(ext)")
}
