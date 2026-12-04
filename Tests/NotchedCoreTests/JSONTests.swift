import Foundation
import NotchedCore
import Testing

@Suite struct CanonicalJSONTests {
  func compact(_ v: JSONValue) throws -> String { String(decoding: try v.canonicalCompact(), as: UTF8.self) }

  @Test func sortedKeysAndFixedPrecision() throws {
    let v: JSONValue = .object([
      "b": .number(1.5), "a": .integer(2), "c": .array([.number(-0.0004), .null, .bool(true)]),
    ])
    #expect(try compact(v) == #"{"a":2,"b":1.500,"c":[0.000,null,true]}"#)
  }

  @Test func keysSortByUTF8Bytes() throws {
    let v: JSONValue = .object(["é": .integer(1), "z": .integer(2), "Z": .integer(3), "a": .integer(4)])
    #expect(try compact(v) == #"{"Z":3,"a":4,"z":2,"é":1}"#)
  }

  @Test(arguments: [
    (0.0, "0.000"), (1.0, "1.000"), (0.0125, "0.013"), (-0.0125, "-0.013"), (-0.0004, "0.000"), (1234.5678, "1234.568"),
    (-3.0, "-3.000"), (0.001, "0.001"), (0.0005, "0.001"),
  ])
  func fixedDecimals(_ value: Double, _ text: String) throws {
    #expect(try fixedDecimal(value) == text)
  }

  @Test func nonFiniteIsRefused() {
    #expect(throws: CanonicalJSONError.nonFinite) { try JSONValue.number(.nan).canonicalCompact() }
  }

  @Test func stringEscapes() throws {
    #expect(try compact(.string("a\"b\\c\n\t\u{1}é")) == #""a\"b\\c\n\t\u0001é""#)
  }

  @Test func prettyPutsScalarContainersOnOneLine() throws {
    let v: JSONValue = .object(["list": .array([.object(["x": .number(1), "y": .number(2)])]), "n": .integer(1)])
    let text = String(decoding: try v.canonicalPretty(), as: UTF8.self)
    #expect(text == "{\n  \"list\": [\n    {\"x\": 1.000, \"y\": 2.000}\n  ],\n  \"n\": 1\n}\n")
  }

  @Test func parseRoundTrip() throws {
    let text = #"{"a":[1,2.500,"x",{"k":null}],"b":true,"c":-0.125}"#
    let v = try JSONValue.parse(text)
    #expect(try compact(v) == text)
    #expect(try JSONValue.parse(try v.canonicalPretty()) == v)
  }

  @Test func integersAndDecimalsAreDistinguished() throws {
    #expect(try JSONValue.parse("3") == .integer(3))
    #expect(try JSONValue.parse("3.0") == .number(3))
    #expect(try JSONValue.parse("1e2") == .number(100))
  }

  @Test(arguments: [
    "", "{", "[1,]", "{\"a\":1,}", "{\"a\":1,\"a\":2}", "01", "1.", "-", "\"\\x\"", "nul", "[1] 2", "\"\u{1}\"",
    "\"\\ud800\"",
  ])
  func strictParserRefuses(_ text: String) {
    #expect(throws: JSONParseError.self) { try JSONValue.parse(text) }
  }

  @Test func unicodeEscapesAndSurrogatePairs() throws {
    #expect(try JSONValue.parse(#""\u00e9\ud83d\ude00""#) == .string("é😀"))
  }

  @Test func invalidUTF8IsRefused() {
    #expect(throws: JSONParseError.self) { try JSONValue.parse([0x22, 0xff, 0x22]) }
  }
}

@Suite struct JSONSchemaTests {
  @Test func unsupportedKeywordIsRefused() throws {
    #expect(throws: JSONSchemaError.unsupportedKeyword("format", at: "#")) {
      try JSONSchema(try JSONValue.parse(#"{"format": "date"}"#))
    }
  }

  @Test func keywords() throws {
    let s = try JSONSchema(
      try JSONValue.parse(
        #"""
        {"type": "object", "required": ["a"], "additionalProperties": false,
         "properties": {"a": {"type": "integer", "minimum": 1}, "b": {"enum": ["x", "y"]},
                        "c": {"type": "string", "pattern": "^[a-z]+[0-9]{2}$"},
                        "d": {"oneOf": [{"type": "null"}, {"type": "array", "minItems": 2, "items": {"type": "number"}}]}}}
        """#))
    #expect(try s.validate(try JSONValue.parse(#"{"a": 1, "b": "x", "c": "ab12", "d": [1, 2.5]}"#)).isEmpty)
    #expect(try s.validate(try JSONValue.parse(#"{"a": 1, "d": null}"#)).isEmpty)
    let bad = try s.validate(try JSONValue.parse(#"{"a": 0, "b": "z", "c": "ab1", "d": [1], "e": 1}"#))
    #expect(bad.map(\.path).sorted() == ["/a", "/b", "/c", "/d", "/e"])
    #expect(try s.validate(try JSONValue.parse("{}")).map(\.message) == ["is missing \"a\""])
    #expect(try !s.validate(try JSONValue.parse(#"{"a": 1.5}"#)).isEmpty)
  }

  @Test(arguments: [
    ("^[a-c]+$", "abc", true), ("^[a-c]+$", "abd", false), ("^x?y{2,3}$", "yy", true), ("^x?y{2,3}$", "xyyyy", false),
    ("^a.c$", "abc", true), ("^[0-9a-f]{4}$", "0f9a", true),
  ])
  func patterns(_ pattern: String, _ text: String, _ matches: Bool) throws {
    #expect(try #require(Pattern(pattern)).matches(text) == matches)
  }

  /// `[^\r\n]+` accepts text on one line and refuses any CR or LF; `[^a]` refuses only `a`; `\t` is a tab.
  @Test func negatedClassesAndLineEscapes() throws {
    let oneLine = try #require(Pattern(#"^[^\r\n]+$"#))
    #expect(oneLine.matches("one line, with | and \u{201C}quotes\u{201D}"))
    for text in ["", "a\nb", "a\rb", "a\r\nb", "\n", "a\n"] {
      #expect(!oneLine.matches(text), "\(text.debugDescription)")
    }
    let notA = try #require(Pattern("^[^a]+$"))
    #expect(notA.matches("bcd") && !notA.matches("bad"))
    #expect(try #require(Pattern(#"^a\tb$"#)).matches("a\tb"))
    #expect(try #require(Pattern(#"^a\tb$"#)).matches("atb") == false)
    #expect(Pattern("^[^]$") == nil)
  }

  /// An escape ends a range as well as starts one: `[\t-\r]` is the controls TAB to CR, and nothing else.
  @Test func anEscapeEndsAClassRange() throws {
    let controls = try #require(Pattern(#"^[\t-\r]+$"#))
    #expect(controls.matches("\t\n\r"))
    for text in ["r", "A", "\\", " "] {
      #expect(!controls.matches(text), "\(text.debugDescription)")
    }
  }

  @Test func unsupportedPatternIsRefused() {
    #expect(Pattern("^(a|b)$") == nil)
    #expect(Pattern("a+") == nil)
    #expect(Pattern("^[z-a]$") == nil, "a reversed range is refused, not trapped on")
    #expect(Pattern(#"^[\r-\t]$"#) == nil, "a reversed range of escapes is refused")
  }
}
