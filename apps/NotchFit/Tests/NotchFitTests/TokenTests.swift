import Foundation
import Testing

@testable import NotchFit

/// The design token file, the apps' sources, and the generated Swift agree: see docs/design/tokens.json.
struct TokenTests {
  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// Every Swift file under the sources of both apps, but the generated tokens, as name and text.
  private static func sources() throws -> [(name: String, text: String)] {
    var found: [(String, String)] = []
    for app in ["apps/NotchFit/Sources", "apps/Measure/Sources"] {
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

  @Test func everyTokenIsUsed() throws {
    let all = try Self.sources().map(\.text).joined(separator: "\n")
    for (kind, group) in try Self.tokens() {
      let scope = ["colors": "Token", "radii": "Token.Radius", "sizes": "Token.Size"][kind]!
      for name in group.keys {
        let pattern = try Regex("\(NSRegularExpression.escapedPattern(for: scope))\\.\(name)(CG)?\\b")
        #expect(all.contains(pattern), "\(kind) token \(name) is used by neither app")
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

  @Test func theTokensKeepTheirValues() {
    #expect(Token.listing["color.gold"] == "#e8962e@1.0")
    #expect(Token.listing["color.ring"] == "#f6c27a@1.0")
    #expect(Token.listing["color.card"] == "#1c1a17@1.0")
    #expect(Token.listing["color.paper"] == "#fbfaf7@1.0")
    #expect(Token.listing["color.tagText"] == "#f7c78a@1.0")
    #expect(Token.listing["color.slack"] == "#55555c@1.0")
    #expect(Token.listing["color.hairline"] == "#ffffff@0.16")
    #expect(Token.listing["radius.card"] == "22.0")
  }
}
