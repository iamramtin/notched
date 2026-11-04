import Foundation
import NotchAtlasCore
import NotchedCore
import Testing

@Suite struct TOMLTests {
  @Test func readsTheSubsetAConfigUses() throws {
    let doc = try TOMLDocument(
      #"""
      # a comment
      title = "Notched \"settings\"\tok" # trailing
      lit = 'C:\path'
      n = 1_000
      neg = -17
      hex = 0xff
      f = 6.02e23
      g = -0.5
      big = inf
      on = true
      list = [1, 2,
        3, # comment
      ]
      point = { x = 1, y.z = "a" }
      a.b.c = 1

      [capture]
      delay = 2.5

      [display."Mac17,2-3024x1964".recording]
      fps = 30

      [[hotkeys.binding]]
      keys = "hyper+r"
      tap = "screenshot"

      [[hotkeys.binding]]
      keys = "cmd+1"
      """#)
    let r = doc.root
    #expect(r["title"] == .string("Notched \"settings\"\tok"))
    #expect(r["lit"] == .string(#"C:\path"#))
    #expect(r["n"] == .integer(1000) && r["neg"] == .integer(-17) && r["hex"] == .integer(255))
    #expect(r["f"] == .float(6.02e23) && r["g"] == .float(-0.5) && r["big"] == .float(.infinity))
    #expect(r["on"] == .bool(true) && r["list"] == .array([.integer(1), .integer(2), .integer(3)]))
    #expect(r["point"]?["y"]?["z"] == .string("a") && r.value(at: ["a", "b", "c"]) == .integer(1))
    #expect(r.value(at: ["capture", "delay"]) == .float(2.5))
    #expect(r.value(at: ["display", "Mac17,2-3024x1964", "recording", "fps"]) == .integer(30))
    let bindings = try #require(r.value(at: ["hotkeys", "binding"])?.arrayValue)
    #expect(bindings.count == 2 && bindings[1]["keys"] == .string("cmd+1"))
  }

  @Test(arguments: [
    ("a = \"\"\"x\"\"\"", "multi-line"), ("d = 1979-05-27", "dates"), ("t = 07:32:00", "dates"),
    ("a = 1\na = 2", "twice"),
    ("[t]\n[t]", "twice"), ("a = \"open", "not closed"), ("a = 01", "leading zeros"), ("a = 1_", "underscore"),
    ("a = [1 2]", "expected , or ]"), ("= 1", "expected a key"), ("a = 1 b", "end of the line"),
    ("a = \"\\q\"", "escape"),
    ("x = {a = 1}\n[x]", "twice"), ("a.b = 1\n[a]", "twice"),
  ])
  func refusesWithThePlace(_ text: String, _ contains: String) {
    do {
      _ = try TOMLDocument(text)
      Issue.record("\(text) was accepted")
    } catch let e as TOMLError {
      #expect(e.description.contains(contains), "\(text): \(e)")
      #expect(e.line >= 1 && e.column >= 1)
    } catch {
      Issue.record("\(error)")
    }
  }

  @Test func errorsNameTheLineAndColumn() {
    #expect(throws: TOMLError(line: 3, column: 5, message: "a string is not closed")) {
      try TOMLDocument("a = 1\n\nb = \"x")
    }
    #expect(throws: TOMLError(line: 1, column: 7, message: "expected the end of the line")) {
      try TOMLDocument("b = 2 \"x")
    }
  }

  @Test func setKeepsCommentsAndLayout() throws {
    var doc = try TOMLDocument(
      """
      # top
      [recording]
      fps = 60   # frames per second
      codec = "h264"

      [feedback]
      sound = true
      """)
    try doc.set(["recording", "fps"], .integer(30))
    try doc.set(["recording", "cursor"], .bool(false))
    try doc.set(["output", "folder"], .string("~/Shots"))
    try doc.set(["top"], .integer(1))
    #expect(
      doc.text == """
        # top
        top = 1
        [recording]
        fps = 30   # frames per second
        codec = "h264"
        cursor = false

        [feedback]
        sound = true

        [output]
        folder = "~/Shots"

        """)
    try doc.remove(["recording", "codec"])
    #expect(!doc.text.contains("codec") && doc.root.value(at: ["recording", "fps"]) == .integer(30))
    try doc.remove(["not", "there"])
    var inline = try TOMLDocument("p = { x = 1 }")
    #expect(throws: AtlasError.self) { try inline.remove(["p", "x"]) }
  }

  @Test func valuesWriteBackAsTOML() throws {
    for v: TOMLValue in [
      .string("a \"q\"\n\u{1}"), .integer(-3), .float(2), .float(-.infinity), .bool(false),
      .array([.integer(1), .string("x")]), .table(["a b": .integer(1), "c": .bool(true)]),
    ] {
      let back = try TOMLDocument("v = \(v.text)").root["v"]
      #expect(back == v, "\(v.text)")
    }
  }
}
