import NotchAtlasCore
import NotchedCore
import Testing

@Suite struct RecordingTests {
  @Test func aPlanTakesItsSettings() {
    let settings = resolveSettings(
      file: nil,
      flags: ["recording.fps": "30", "recording.codec": "hevc", "recording.cursor": "false"]
    ).settings
    let plan = RecordingPlan(PixelRect(x: 10, y: 20, width: 1513, height: 981), scale: 1, settings: settings)
    #expect(plan.size == recordingSize(for: PixelRect(x: 10, y: 20, width: 1513, height: 981), scale: 1, codec: .hevc))
    #expect(plan.size.width == 1512 && plan.size.height == 980)
    #expect(plan.fps == 30 && plan.codec == .hevc && !plan.cursor)
  }

  @Test func aLargeDisplayIsScaledForH264ButNotHEVC() {
    let big = PixelRect(x: 0, y: 0, width: 6016, height: 3384)
    let h264 = RecordingPlan(big, scale: 2, settings: resolveSettings(file: nil).settings)
    #expect(h264.size.scaled && macroblocks(h264.size.width, h264.size.height) <= Codec.h264.maxMacroblocks)
    let hevc = RecordingPlan(
      big, scale: 2, settings: resolveSettings(file: nil, flags: ["recording.codec": "hevc"]).settings)
    #expect(!hevc.size.scaled && hevc.size.width == 6016)
  }

  @Test func elapsedTimeAsShown() {
    #expect(elapsedText(0) == "0:00")
    #expect(elapsedText(7.9) == "0:07")
    #expect(elapsedText(750) == "12:30")
    #expect(elapsedText(3723) == "1:02:03")
    #expect(elapsedText(-3) == "0:00")
  }

  @Test func aRecordingGetsANotchCopyAsAScreenshotWould() throws {
    let (seed, measured) = try vectorProfiles()
    let mode = DisplayMode(width: 3024, height: 1964)
    let all = PixelRect(x: 0, y: 0, width: 3024, height: 1964)
    let unscaled = RecordingSize(source: all, width: 3024, height: 1964, scaled: false)
    let plan = try recordingNotchPlan(
      enabled: true, profile: measured, display: measured.key, mode: mode, size: unscaled
    )
    .get()
    #expect(plan.capture == all)
    #expect(notchRecord(.success(plan), mode: mode)["applied"] == .bool(true))
    // the same refusals as a screenshot
    let seedOnly = recordingNotchPlan(enabled: true, profile: seed, display: seed.key, mode: mode, size: unscaled)
    #expect(notchRecord(seedOnly, mode: mode)["refusal"] == .string("not-authoritative"))
    let off = recordingNotchPlan(enabled: false, profile: measured, display: measured.key, mode: mode, size: unscaled)
    #expect(notchRecord(off, mode: mode)["refusal"] == .string("off"))
    let below = RecordingSize(
      source: PixelRect(x: 0, y: 1000, width: 3024, height: 964), width: 3024, height: 964, scaled: false)
    let outside = recordingNotchPlan(enabled: true, profile: measured, display: measured.key, mode: mode, size: below)
    #expect(notchRecord(outside, mode: mode)["refusal"] == .string("outside"))
    // a recording scaled down to fit the codec doesn't, since its pixels aren't the panel's
    let scaled = RecordingSize(source: all, width: 2048, height: 1330, scaled: true)
    let small = recordingNotchPlan(enabled: true, profile: measured, display: measured.key, mode: mode, size: scaled)
    #expect(notchRecord(small, mode: mode)["refusal"] == .string("scaled"))
    let writing = recordingNotchRecord(notchRecord(.success(plan), mode: mode), written: false)
    #expect(writing["applied"] == .bool(true) && writing["written"] == .bool(false))
    #expect(recordingNotchRecord(writing, written: true)["written"] == .bool(true))
    let failed = failedNotchRecord(AtlasError(.encoder, "disk full"), mode: mode)
    #expect(failed["applied"] == .bool(false) && failed["refusal"] == .string("failed"))
    #expect(failed["reason"] == .string("the notch copy could not be written: disk full"))
    #expect(JSONValue.null.merging(["a": .bool(true)]) == .null)
    // a refusal for other reasons wins over scaling
    let scaledSeed = recordingNotchPlan(enabled: true, profile: seed, display: seed.key, mode: mode, size: scaled)
    #expect(notchRecord(scaledSeed, mode: mode)["refusal"] == .string("not-authoritative"))
  }

  /// One mask drawn into many frames, and the plan drawn into each, both give the rule itself: each colour channel c
  /// under alpha a becomes (c·(255 − a) + 127) / 255, worked out here from the raster, over pixels that are not
  /// white so the rounding term counts.
  @Test func aMaskDrawsAsThePlanDoes() throws {
    let (_, measured) = try vectorProfiles()
    let mode = DisplayMode(width: 3024, height: 1964)
    let capture = PixelRect(x: 1400, y: 0, width: 400, height: 100)
    let plan = try notchPlan(enabled: true, profile: measured, display: measured.key, mode: mode, capture: capture)
      .get()
    let mask = NotchMask(plan)
    #expect(mask.rect.x == 0 && mask.rect.y == 0 && mask.rect.width > 0)
    #expect(mask.alpha.count == mask.rect.width * mask.rect.height)
    for seed in [3, 101] {
      let before = (0..<(capture.width * capture.height * 4)).map { UInt8(($0 * seed) % 256) }
      var want = before
      for py in 0..<capture.height {
        for px in 0..<capture.width {
          let a = Int((plan.raster.value(x: capture.x + px, y: capture.y + py) * 255).rounded())
          guard a > 0 else { continue }
          for c in 0..<3 {
            let o = (py * capture.width + px) * 4 + c
            want[o] = UInt8((Int(before[o]) * (255 - a) + 127) / 255)
          }
        }
      }
      #expect(want != before)
      var a = before
      var b = before
      drawNotch(plan, pixels: &a, bytesPerRow: capture.width * 4, width: capture.width, height: capture.height)
      let changed = b.withUnsafeMutableBytes {
        mask.draw(into: $0.baseAddress!, bytesPerRow: capture.width * 4, width: capture.width, height: capture.height)
      }
      #expect(changed > 0)
      #expect(a == want, "the plan, seed \(seed)")
      #expect(b == want, "the mask, seed \(seed)")
    }
  }
}
