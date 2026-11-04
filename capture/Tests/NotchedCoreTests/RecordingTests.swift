import NotchAtlasCore
import NotchedCore
import Testing

@Suite struct RecordingTests {
  @Test func aPlanTakesItsSettings() {
    let settings = resolveSettings(
      file: nil,
      flags: ["recording.fps": "30", "recording.codec": "hevc", "recording.cursor": "false", "recording.limit": "90"]
    ).settings
    let plan = RecordingPlan(PixelRect(x: 10, y: 20, width: 1513, height: 981), scale: 1, settings: settings)
    #expect(plan.size == recordingSize(for: PixelRect(x: 10, y: 20, width: 1513, height: 981), scale: 1, codec: .hevc))
    #expect(plan.size.width == 1512 && plan.size.height == 980)
    #expect(plan.fps == 30 && plan.codec == .hevc && !plan.cursor && plan.limit == 90)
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

  @Test func aRecordingSaysWhyItHasNoNotchCopy() throws {
    let (seed, measured) = try vectorProfiles()
    let mode = DisplayMode(width: 3024, height: 1964)
    let all = PixelRect(x: 0, y: 0, width: 3024, height: 1964)
    let would = notchPlan(enabled: true, profile: measured, display: measured.key, mode: mode, capture: all)
    #expect(recordingNotchRecord(would, mode: mode)["refusal"] == .string("recording"))
    let seedOnly = notchPlan(enabled: true, profile: seed, display: seed.key, mode: mode, capture: all)
    #expect(recordingNotchRecord(seedOnly, mode: mode)["refusal"] == .string("not-authoritative"))
  }

  /// One mask drawn into many frames gives what drawing the plan into each gives.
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
      var a = (0..<(capture.width * capture.height * 4)).map { UInt8(($0 * seed) % 256) }
      var b = a
      drawNotch(plan, pixels: &a, bytesPerRow: capture.width * 4, width: capture.width, height: capture.height)
      let changed = b.withUnsafeMutableBytes {
        mask.draw(into: $0.baseAddress!, bytesPerRow: capture.width * 4, width: capture.width, height: capture.height)
      }
      #expect(changed > 0)
      #expect(a == b)
    }
  }
}
