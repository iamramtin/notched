// Recordings: what a recording of a region captures and encodes, the time shown while it runs, and whether it gets
// a notch copy.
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

/// Decides whether a recording of `size` gets a notch copy: as a screenshot of its source rectangle would, except a
/// recording scaled down to fit the codec, whose frames no longer map one to one onto the panel's pixels. An unscaled
/// recording's frame is its source rectangle, so the plan's mask applies to each frame as it is.
public func recordingNotchPlan(
  enabled: Bool, profile: Profile?, display: ProfileKey, mode: DisplayMode, size: RecordingSize
) -> Result<NotchPlan, NotchRefusal> {
  let plan = notchPlan(enabled: enabled, profile: profile, display: display, mode: mode, capture: size.source)
  guard case .success = plan, size.scaled else { return plan }
  return .failure(.scaledRecording)
}

/// A recording's notch record while its copy is being written (`written` false) and once it is (`written` true).
public func recordingNotchRecord(_ record: JSONValue, written: Bool) -> JSONValue {
  record.merging(["written": .bool(written)])
}

/// The notch record of a recording whose copy failed: no copy, with the reason.
public func failedNotchRecord(_ error: AtlasError, mode: DisplayMode) -> JSONValue {
  .object([
    "applied": .bool(false), "refusal": .string("failed"),
    "reason": .string("the notch copy could not be written: \(error.message)"), "mode": .string(mode.description),
  ])
}

extension JSONValue {
  /// An object with `fields` set over its own; any other value is returned as it is.
  public func merging(_ fields: [String: JSONValue]) -> JSONValue {
    guard case .object(var o) = self else { return self }
    for (k, v) in fields { o[k] = v }
    return .object(o)
  }
}
