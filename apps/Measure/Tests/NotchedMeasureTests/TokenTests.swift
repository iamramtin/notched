import Foundation
import Testing

@testable import NotchedMeasure

/// The design token file, Notched Measure's sources, and the generated Swift agree (NotchFit's tests also check use): see docs/design/tokens.json.
struct TokenTests {
  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// Every Swift file under the sources of both apps, but the generated tokens, as name and text.
  private static func sources() throws -> [(name: String, text: String)] {
    var found: [(String, String)] = []
    for app in ["apps/Measure/Sources"] {
      let base = root.appendingPathComponent(app)
      let walker = try #require(FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil))
      for case let url as URL in walker where url.pathExtension == "swift" {
        if url.lastPathComponent == "Tokens.generated.swift" { continue }
        found.append((url.path.replacingOccurrences(of: root.path + "/", with: ""), try String(contentsOf: url)))
      }
    }
    return found
  }

  private static func tokens() throws -> [String: [String: [String: Any]]] {
    let data = try Data(contentsOf: root.appendingPathComponent("docs/design/tokens.json"))
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: [String: [String: Any]]])
  }

  @Test func noColourLiteralOutsideTheTokenFile() throws {
    let literal = try Regex(
      #"Color\(\s*\.sRGB|srgbRed|NSColor\((calibrated|deviceRed|white|red)|0x[0-9a-fA-F]{6}|#colorLiteral|\.white\b|\.black\b|Color\.(white|black)\b"#
    )
    for (name, text) in try Self.sources() {
      let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
      for (i, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
        #expect(!line.contains(literal), "\(name):\(i + 1) holds a colour literal: \(line)")
      }
    }
  }

  @Test func theGeneratedSwiftMatchesTheTokenFile() throws {
    var expected: [String: String] = [:]
    for (kind, group) in try Self.tokens() {
      for (name, token) in group {
        switch kind {
        case "colors":
          let opacity = (token["opacity"] as? Double) ?? 1
          expected["color.\(name)"] = "\(token["hex"] as! String)@\(opacity)"
        case "radii": expected["radius.\(name)"] = "\((token["value"] as! NSNumber).doubleValue)"
        default: expected["size.\(name)"] = "\((token["value"] as! NSNumber).doubleValue)"
        }
      }
    }
    #expect(Token.listing == expected, "run scripts/gen-tokens.py")
  }
}
