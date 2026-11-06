import Foundation
import MimeoCore
import NotchedCore
import Testing

let notchedVectors = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("atlas/vectors")

/// Notched's synthetic seed vector, and the same outline as a measured profile, in memory only.
func vectorProfiles() throws -> (seed: Profile, measured: Profile) {
  let bytes = [UInt8](
    try #require(
      FileManager.default.contents(atPath: notchedVectors.appendingPathComponent("profile-synthetic-seed.json").path)))
  let seed = try #require(validateProfile(bytes: bytes).profile)
  var m = seed
  m.id = "synthetic-measured"
  m.status = .measured
  m.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
  m.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: "2026-11-04", contributor: "test")]
  m.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  return (seed, try m.sealed())
}

@Suite struct CompositingTests {
  /// Over white, each covered pixel becomes 255 − a, so the drawn image gives back the 8-bit alpha, which must hash to
  /// the Notched vector's digest for every display mode it lists.
  @Test func bitExactAgainstTheNotchedVectors() throws {
    let (_, measured) = try vectorProfiles()
    let expected = try JSONValue.parse(
      [UInt8](
        try #require(
          FileManager.default.contents(
            atPath: notchedVectors.appendingPathComponent("profile-synthetic-seed.expected.json").path))))
    let cases = try #require(expected["coverage"]?.arrayValue)
    #expect(cases.count == 3)
    for c in cases {
      let mode = try #require(c["mode"]?.stringValue.flatMap(DisplayMode.init))
      let raw = c["bounds"]?.arrayValue ?? []
      let b = raw.compactMap { $0.intValue }
      try #require(b.count == 4)
      let bounds = PixelRect(x: b[0], y: b[1], width: b[2], height: b[3])
      // capture exactly the raster's bounds, white
      let plan = try notchPlan(enabled: true, profile: measured, display: measured.key, mode: mode, capture: bounds)
        .get()
      var pixels = [UInt8](repeating: 255, count: bounds.width * bounds.height * 4)
      let changed = drawNotch(
        plan, pixels: &pixels, bytesPerRow: bounds.width * 4, width: bounds.width, height: bounds.height)
      #expect(changed > 0)
      let alpha = stride(from: 0, to: pixels.count, by: 4).map { 255 - pixels[$0] }
      #expect(pixels.enumerated().allSatisfy { $0.offset % 4 != 3 || $0.element == 255 }, "alpha is left alone")
      #expect(SHA256.hash(alpha).hex == c["alphaSHA256"]?.stringValue, "\(mode)")
    }
  }

  @Test func theRuleOnEveryChannelAndOffsetCaptures() throws {
    let (_, measured) = try vectorProfiles()
    let mode = DisplayMode(width: 3024, height: 1964)
    // a capture that starts left of and below the notch's top-left, so the raster lands at an offset
    let capture = PixelRect(x: 1300, y: 10, width: 100, height: 80)
    let plan = try notchPlan(enabled: true, profile: measured, display: measured.key, mode: mode, capture: capture)
      .get()
    let rowBytes = capture.width * 4 + 8
    var pixels = [UInt8](repeating: 0, count: rowBytes * capture.height)
    for i in pixels.indices { pixels[i] = UInt8((i * 37) % 251) }
    let before = pixels
    drawNotch(plan, pixels: &pixels, bytesPerRow: rowBytes, width: capture.width, height: capture.height)
    for py in 0..<capture.height {
      for px in 0..<capture.width {
        let a = Int((plan.raster.value(x: capture.x + px, y: capture.y + py) * 255).rounded())
        for c in 0..<4 {
          let o = py * rowBytes + px * 4 + c
          let want = c == 3 || a == 0 ? before[o] : UInt8((Int(before[o]) * (255 - a) + 127) / 255)
          #expect(pixels[o] == want)
        }
      }
    }
    // the row padding past the image is untouched
    for py in 0..<capture.height {
      #expect(
        Array(pixels[(py * rowBytes + capture.width * 4)..<((py + 1) * rowBytes)])
          == Array(before[(py * rowBytes + capture.width * 4)..<((py + 1) * rowBytes)]))
    }
  }

  @Test func refusalsSayWhy() throws {
    let (seed, measured) = try vectorProfiles()
    let mode = DisplayMode(width: 3024, height: 1964)
    let full = PixelRect(x: 0, y: 0, width: 3024, height: 1964)
    func refusal(_ r: Result<NotchPlan, NotchRefusal>) -> NotchRefusal? {
      if case .failure(let f) = r { return f }
      return nil
    }
    #expect(
      refusal(notchPlan(enabled: false, profile: measured, display: measured.key, mode: mode, capture: full))
        == .turnedOff)
    #expect(
      refusal(notchPlan(enabled: true, profile: nil, display: measured.key, mode: mode, capture: full)) == .noProfile)
    #expect(
      refusal(notchPlan(enabled: true, profile: seed, display: seed.key, mode: mode, capture: full))
        == .notAuthoritative(.seed))
    var other = measured.key
    other.panelWidth = 3456
    #expect(
      refusal(notchPlan(enabled: true, profile: measured, display: other, mode: mode, capture: full)) == .otherDisplay)
    var tampered = measured
    tampered.contour[0].x += 1
    #expect(
      refusal(notchPlan(enabled: true, profile: tampered, display: measured.key, mode: mode, capture: full))
        == .unsealed)
    let below = PixelRect(x: 0, y: 500, width: 3024, height: 500)
    #expect(
      refusal(notchPlan(enabled: true, profile: measured, display: measured.key, mode: mode, capture: below))
        == .outsideCapture)
    let record = notchRecord(
      notchPlan(enabled: true, profile: seed, display: seed.key, mode: mode, capture: full), mode: mode)
    #expect(record["applied"] == .bool(false) && record["refusal"] == .string("not-authoritative"))
    #expect(record["reason"]?.stringValue?.contains("seed") == true)
  }

  @Test func theRecordNamesTheProfileAndOperation() throws {
    let (_, measured) = try vectorProfiles()
    let mode = DisplayMode(width: 3024, height: 1964)
    let r = notchRecord(
      notchPlan(
        enabled: true, profile: measured, display: measured.key, mode: mode,
        capture: PixelRect(x: 0, y: 0, width: 3024, height: 1964)),
      mode: mode)
    #expect(r["applied"] == .bool(true) && r["digest"]?.stringValue == measured.digest)
    #expect(r["status"] == .string("measured") && r["operation"] == .string("black-over/1"))
    #expect(r["derivation"]?["profileDigest"]?.stringValue == measured.digest && r["mode"] == .string("3024x1964"))
  }
}

@Suite struct ProtocolTests {
  @Test func messagesRoundTripAndMapToExitStatus() throws {
    let req = RPC.request(id: 7, method: .recordStart, params: .object(["region": .string("full")]))
    let line = try RPC.line(req)
    #expect(line.last == 0x0a && !line.dropLast().contains(0x0a))
    #expect(try JSONValue.parse(line.dropLast())["method"] == .string("record.start"))
    #expect(
      try RPC.outcome(RPC.success(id: .integer(7), result: .object(["ok": .bool(true)]))).get()["ok"] == .bool(true))
    let failed = RPC.outcome(RPC.failure(id: .integer(7), NotchedError(.permission, "Screen Recording is off")))
    #expect(throws: NotchedError(.permission, "Screen Recording is off")) { try failed.get() }
    let usage = RPC.outcome(RPC.failure(id: .integer(7), .invalidParams, "no region"))
    #expect(throws: NotchedError(.usage, "no region")) { try usage.get() }
    // an app failure with a code this client doesn't know is a failure (exit 1), not a usage error
    let newer: JSONValue = .object([
      "jsonrpc": .string("2.0"), "id": .integer(7),
      "error": .object([
        "code": .integer(-32000), "message": .string("x"), "data": .object(["error": .string("quota")]),
      ]),
    ])
    #expect(throws: NotchedError(.capture, "x")) { try RPC.outcome(newer).get() }
    #expect(ExitStatus(nil) == .ok && ExitStatus(NotchedError(.usage, "")) == .usage)
    #expect(ExitStatus(NotchedError(.capture, "")) == .failed && ExitStatus.unreachable.rawValue == 3)
    #expect(Set(Method.allCases.map(\.rawValue)).count == 7)
  }
}
