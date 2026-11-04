// Recordings: what a recording of a region captures and encodes, the time shown while it runs, and the notch
// record it reports.
import NotchAtlasCore

/// Recordings are H.264 or HEVC in MP4.
public let recordingExtension = "mp4"

/// A recording to make: the region and frame size, and the settings that shape the stream.
public struct RecordingPlan: Equatable, Sendable {
  public var size: RecordingSize
  public var fps: Int
  public var codec: Codec
  public var cursor: Bool
  /// Seconds after which the recording stops by itself; 0 for no limit.
  public var limit: Double

  public init(size: RecordingSize, fps: Int, codec: Codec, cursor: Bool, limit: Double) {
    self.size = size
    self.fps = fps
    self.codec = codec
    self.cursor = cursor
    self.limit = limit
  }

  /// The plan for recording `rect` (framebuffer pixels at `scale`) with `settings`.
  public init(_ rect: PixelRect, scale: Double, settings: Settings) {
    self.init(
      size: recordingSize(for: rect, scale: scale, codec: settings.codec), fps: settings.fps, codec: settings.codec,
      cursor: settings.recordingCursor, limit: settings.recordingLimit)
  }
}

/// Elapsed time as the status item shows it: "0:07", "12:30", "1:02:03".
public func elapsedText(_ seconds: Double) -> String {
  let s = max(0, Int(seconds))
  let (h, m, r) = (s / 3600, s / 60 % 60, s % 60)
  func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
  return h > 0 ? "\(h):\(two(m)):\(two(r))" : "\(m):\(two(r))"
}

/// The notch record a recording reports. Notch copies are made for screenshots only, so a recording that would get
/// one from its profile says so instead of passing silently.
public func recordingNotchRecord(_ outcome: Result<NotchPlan, NotchRefusal>, mode: DisplayMode) -> JSONValue {
  guard case .success = outcome else { return notchRecord(outcome, mode: mode) }
  return .object([
    "applied": .bool(false), "refusal": .string("recording"),
    "reason": .string("notch copies are made for screenshots only"), "mode": .string(mode.description),
  ])
}
