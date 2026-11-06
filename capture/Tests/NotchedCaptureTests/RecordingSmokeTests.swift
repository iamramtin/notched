import CoreGraphics
import Foundation
import NotchAtlasCore
import NotchAtlasMac
import NotchedCapture
import NotchedCore
import Testing

@Suite struct RecordingFileTests {
  /// A recording that wrote nothing leaves no file behind; one that wrote something is kept and measured.
  @Test func anEmptyRecordingIsRemoved() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let empty = dir.appendingPathComponent("empty.mp4")
    try Data().write(to: empty)
    #expect(discardIfEmpty(empty) == 0)
    #expect(!FileManager.default.fileExists(atPath: empty.path))
    #expect(discardIfEmpty(dir.appendingPathComponent("never.mp4")) == 0, "a missing file is 0 bytes")
    let written = dir.appendingPathComponent("written.mp4")
    try Data([1, 2, 3]).write(to: written)
    #expect(discardIfEmpty(written) == 3)
    #expect(FileManager.default.fileExists(atPath: written.path))
  }
}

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

  /// A real recording's notch copy: as many frames, the same size, codec, and length, and the plain file untouched.
  @Test @MainActor func aRecordingGetsItsNotchCopyAfterwards() async throws {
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
    let plain = try Data(contentsOf: url)
    let mask = NotchMask(
      rect: PixelRect(x: 0, y: 0, width: 64, height: 32), alpha: [UInt8](repeating: 255, count: 64 * 32))
    let copy = try await writeRecordingNotchCopy(
      of: url, mask: mask, record: .object(["applied": .bool(true)]), to: recordingNotchURL(url))
    #expect(try Data(contentsOf: url) == plain)
    let facts = try await inspectVideo(copy.url)
    let plainFacts = try await inspectVideo(url)
    #expect(facts.codec == plainFacts.codec && facts.width == result.plan.size.width)
    #expect(facts.height == result.plan.size.height && abs(facts.seconds - plainFacts.seconds) < 0.1)
    #expect(try await meanGreen(copy.url, in: PixelRect(x: 4, y: 4, width: 56, height: 24)).allSatisfy { $0 < 8 })
  }

  @Test @MainActor func aOnePixelRegionIsRefused() async throws {
    let main = try #require(activeDisplayFacts().first { $0.isMain })
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    // at scale 2 a whole point is 2 px, so only a 1x display makes a 1-pixel side; force one through the rect
    await #expect(throws: AtlasError.self) {
      _ = try await Recorder.start(
        .rect(PixelRect(x: 0, y: 0, width: 1, height: 1)), on: main, settings: resolveSettings(file: nil).settings,
        to: dir.appendingPathComponent("tiny.mp4"))
    }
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
