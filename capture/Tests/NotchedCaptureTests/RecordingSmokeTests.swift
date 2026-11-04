import CoreGraphics
import Foundation
import NotchAtlasCore
import NotchAtlasMac
import NotchedCapture
import NotchedCore
import Testing

@Suite(.enabled(if: CGPreflightScreenCaptureAccess(), "needs Screen Recording")) struct RecordingSmokeTests {
  /// A second of the main display's top quarter: an MP4 of the planned size, codec, and length.
  @Test @MainActor func recordsAPresetRegion() async throws {
    let main = try #require(activeDisplayFacts().first { $0.isMain })
    let g = main.geometry
    let r = regionRect(.topQuarter, pointWidth: Int(g.pointWidth), pointHeight: Int(g.pointHeight), scale: g.scale)
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("smoke.\(recordingExtension)")
    let settings = resolveSettings(file: nil, flags: ["recording.fps": "30"]).settings
    let recorder = try await Recorder.start(.rect(r), on: main, settings: settings, to: url)
    try await Task.sleep(nanoseconds: 1_000_000_000)
    let result = try await recorder.stop()
    #expect(result.plan.size == recordingSize(for: r, scale: g.scale))
    #expect(result.bytes > 0 && result.seconds >= 0.9)
    let facts = try await inspectVideo(url)
    #expect(facts.codec == "avc1")
    #expect(facts.width == result.plan.size.width && facts.height == result.plan.size.height)
    #expect(facts.seconds > 0.5 && facts.seconds < 2)
  }

  @Test @MainActor func aWindowIsNotRecorded() async throws {
    let main = try #require(activeDisplayFacts().first { $0.isMain })
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    await #expect(throws: AtlasError.self) {
      _ = try await Recorder.start(
        .window(1), on: main, settings: resolveSettings(file: nil).settings, to: dir.appendingPathComponent("w.mp4"))
    }
  }
}
