// Recordings with ScreenCaptureKit: an SCStream of a display or a rectangle of one on whole points, written by
// SCRecordingOutput as H.264 or HEVC in MP4. Mimeo's own windows are left out.
import AVFoundation
import MimeoCore
import NotchedCore
import NotchedMac
@preconcurrency import ScreenCaptureKit

/// Resolves once, with a result; waiters after that get it at once.
final class Signal: @unchecked Sendable {
  private let lock = NSLock()
  private var result: Result<Void, NotchedError>?
  private var waiters: [CheckedContinuation<Void, Error>] = []

  /// The first call wins; later ones do nothing.
  func resolve(_ r: Result<Void, NotchedError>) {
    lock.lock()
    guard result == nil else {
      lock.unlock()
      return
    }
    result = r
    let w = waiters
    waiters = []
    lock.unlock()
    for c in w { c.resume(with: r.mapError { $0 as Error }) }
  }

  /// Returns once resolved, throwing its error; after `timeout` seconds it resolves as a timeout.
  func wait(timeout: Double, what: String) async throws {
    let timer = Task {
      try? await Task.sleep(nanoseconds: UInt64(max(0, timeout) * 1e9))
      if !Task.isCancelled { self.resolve(.failure(NotchedError(.timeout, "timed out waiting for \(what)"))) }
    }
    defer { timer.cancel() }
    try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
      lock.lock()
      if let r = result {
        lock.unlock()
        c.resume(with: r.mapError { $0 as Error })
        return
      }
      waiters.append(c)
      lock.unlock()
    }
  }
}

/// What a finished recording produced.
public struct RecordingResult: Sendable {
  public let url: URL
  public let plan: RecordingPlan
  public let seconds: Double
  /// Frames ScreenCaptureKit delivered with new content.
  public let frames: Int
  public let bytes: Int
  /// Why the recording ended before Stop, when it did: the file holds what was written until then.
  public let interruption: NotchedError?

  public var json: JSONValue {
    .object([
      "path": .string(url.path), "width": .integer(plan.size.width), "height": .integer(plan.size.height),
      "rect": .array([
        .integer(plan.size.source.x), .integer(plan.size.source.y), .integer(plan.size.source.width),
        .integer(plan.size.source.height),
      ]),
      "scaled": .bool(plan.size.scaled), "codec": .string(plan.codec.rawValue), "fps": .integer(plan.fps),
      "seconds": .number((seconds * 1000).rounded() / 1000), "frames": .integer(frames), "bytes": .integer(bytes),
      "interrupted": interruption.map {
        .object(["error": .string($0.code.rawValue), "message": .string($0.message)])
      } ?? .null,
    ])
  }
}

/// A recording in progress. Start one with `Recorder.start`; `stop` ends it and returns the file. When the stream
/// ends by itself (a failure, or the display going away), `ended` is called with the error, and `stop` then returns
/// what was written or throws it.
public final class Recorder: NSObject, SCStreamDelegate, SCStreamOutput, SCRecordingOutputDelegate,
  @unchecked Sendable
{
  public let plan: RecordingPlan
  public let url: URL
  private let queue = DispatchQueue(label: "com.iamramtin.mimeo.frames")
  private let started = Signal()
  private let finished = Signal()
  private let lock = NSLock()
  private var count = 0
  private var began: Date?
  private var ended: (@Sendable (NotchedError) -> Void)?
  private var failure: NotchedError?
  private var stream: SCStream?
  private var output: SCRecordingOutput?

  private init(plan: RecordingPlan, url: URL, ended: (@Sendable (NotchedError) -> Void)?) {
    self.plan = plan
    self.url = url
    self.ended = ended
  }

  /// Seconds since the first frame was written.
  public var elapsed: Double {
    lock.lock()
    defer { lock.unlock() }
    return began.map { Date().timeIntervalSince($0) } ?? 0
  }

  /// Why the stream ended by itself, if it has.
  public var endedEarly: NotchedError? { lock.withLock { failure } }

  /// Frames with new content so far.
  public var frames: Int {
    lock.lock()
    defer { lock.unlock() }
    return count
  }

  /// Starts recording `target` (the display, or a rectangle of it) on `display` to `url`, returning once the first
  /// frame is being written.
  public static func start(
    _ target: CaptureTarget, on display: DisplayFacts, settings: Settings, to url: URL,
    ended: (@Sendable (NotchedError) -> Void)? = nil
  ) async throws -> Recorder {
    let content: SCShareableContent
    do {
      content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    } catch {
      throw captureError(error, doing: "list what can be captured")
    }
    guard let scDisplay = content.displays.first(where: { $0.displayID == display.displayID }) else {
      throw NotchedError(.display, "display \(display.displayID) cannot be captured")
    }
    let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
    let filter = SCContentFilter(display: scDisplay, excludingApplications: own, exceptingWindows: [])
    let scale = Double(filter.pointPixelScale)
    let full = PixelRect(
      x: 0, y: 0, width: Int((Double(filter.contentRect.width) * scale).rounded()),
      height: Int((Double(filter.contentRect.height) * scale).rounded()))
    let rect: PixelRect
    switch target {
    case .display: rect = full
    case .rect(let r): rect = r.intersection(full)
    case .window: throw NotchedError(.usage, "windows are captured as screenshots only")
    }
    guard !rect.isEmpty else { throw NotchedError(.usage, "the region is not on the display") }
    let plan = RecordingPlan(rect, scale: scale, settings: settings)
    // 4:2:0 video needs even sides; a 1-pixel side can't be trimmed to one
    guard plan.size.width >= 2, plan.size.height >= 2, plan.size.width % 2 == 0, plan.size.height % 2 == 0 else {
      throw NotchedError(.usage, "the region is too small to record: at least 2×2 px")
    }

    let config = SCStreamConfiguration()
    let p = pointRect(plan.size.source, scale: scale)
    config.sourceRect = CGRect(x: p.x, y: p.y, width: p.width, height: p.height)
    config.width = plan.size.width
    config.height = plan.size.height
    config.scalesToFit = plan.size.scaled
    config.preservesAspectRatio = true
    config.captureResolution = .best
    config.showsCursor = plan.cursor
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.colorSpaceName = CGColorSpace.sRGB
    config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, min(plan.fps, 120))))
    config.queueDepth = 6
    config.capturesAudio = false

    let outputConfig = SCRecordingOutputConfiguration()
    let codec: AVVideoCodecType = plan.codec == .hevc ? .hevc : .h264
    guard outputConfig.availableOutputFileTypes.contains(.mp4) else {
      throw NotchedError(
        .encoder,
        "ScreenCaptureKit offers no MP4 output here (offers: \(outputConfig.availableOutputFileTypes.map(\.rawValue).joined(separator: ", ")))"
      )
    }
    guard outputConfig.availableVideoCodecTypes.contains(codec) else {
      throw NotchedError(
        .encoder,
        "ScreenCaptureKit offers no \(plan.codec.rawValue) encoder here (offers: \(outputConfig.availableVideoCodecTypes.map(\.rawValue).joined(separator: ", ")))"
      )
    }
    outputConfig.outputURL = url
    outputConfig.outputFileType = .mp4
    outputConfig.videoCodecType = codec
    do {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    } catch {
      throw NotchedError(.file, "cannot create \(url.deletingLastPathComponent().path): \(error.localizedDescription)")
    }

    let recorder = Recorder(plan: plan, url: url, ended: ended)
    let output = SCRecordingOutput(configuration: outputConfig, delegate: recorder)
    let stream = SCStream(filter: filter, configuration: config, delegate: recorder)
    recorder.stream = stream
    recorder.output = output
    do {
      try stream.addStreamOutput(recorder, type: .screen, sampleHandlerQueue: recorder.queue)
      try stream.addRecordingOutput(output)
      try await stream.startCapture()
    } catch {
      throw captureError(error, doing: "start recording")
    }
    do {
      try await recorder.started.wait(timeout: 10, what: "the recording to start")
    } catch {
      try? await stream.stopCapture()
      // whatever the output opened before failing to start holds no recording
      try? FileManager.default.removeItem(at: url)
      throw error
    }
    return recorder
  }

  /// Stops the recording and returns the file once it is written. After the stream ended by itself, the file
  /// written until then is returned with the reason in `interruption`; only a recording with no file throws.
  public func stop() async throws -> RecordingResult {
    let seconds = elapsed
    let (stream, early) = lock.withLock {
      ended = nil
      return (self.stream, failure)
    }
    try? await stream?.stopCapture()  // already stopped after a failure
    var problem = early
    do {
      // the recording output may still be closing the file after the stream failed
      try await finished.wait(timeout: early == nil ? 20 : 5, what: "the recording to be written")
    } catch let e as NotchedError {
      problem = problem ?? e
    }
    let bytes = discardIfEmpty(url)
    guard bytes > 0 else { throw problem ?? NotchedError(.capture, "no recording at \(url.path)") }
    return RecordingResult(
      url: url, plan: plan, seconds: seconds, frames: frames, bytes: bytes, interruption: problem)
  }

  /// The stream ended by itself: start fails if it hasn't returned yet; the file's own finish (or a timeout in
  /// `stop`) settles what was written.
  private func end(_ e: NotchedError) {
    started.resolve(.failure(e))
    lock.withLock { if failure == nil { failure = e } }
    lock.lock()
    let call = ended
    ended = nil
    lock.unlock()
    call?(e)
  }

  // MARK: ScreenCaptureKit callbacks, on its own queues

  public func stream(
    _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard type == .screen, frameStatus(sampleBuffer) == .complete else { return }
    lock.lock()
    count += 1
    lock.unlock()
  }

  public func stream(_ stream: SCStream, didStopWithError error: Error) {
    end(captureError(error, doing: "record"))
  }

  public func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
    lock.lock()
    began = Date()
    lock.unlock()
    started.resolve(.success(()))
  }

  public func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
    let e = NotchedError(.encoder, "the recording failed: \(error.localizedDescription)")
    end(e)
    finished.resolve(.failure(e))
  }

  public func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
    finished.resolve(.success(()))
  }
}

/// The size of the file a recording wrote, with an empty one removed: a 0-byte file is no recording, and left
/// behind it would be reported as one. A missing file counts as 0.
public func discardIfEmpty(_ url: URL) -> Int {
  let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
  if bytes == 0 { try? FileManager.default.removeItem(at: url) }
  return bytes
}

/// A frame's status: complete frames carry new content; idle ones repeat the last.
public func frameStatus(_ sample: CMSampleBuffer) -> SCFrameStatus? {
  guard
    let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
      as? [[SCStreamFrameInfo: Any]],
    let raw = attachments.first?[.status] as? Int
  else { return nil }
  return SCFrameStatus(rawValue: raw)
}

/// What a video file holds, read back from the file.
public struct VideoFacts: Sendable {
  public let codec: String
  public let width: Int
  public let height: Int
  public let seconds: Double
}

/// Reads a video file's codec (as its four-character code), frame size, and duration.
public func inspectVideo(_ url: URL) async throws -> VideoFacts {
  let asset = AVURLAsset(url: url)
  guard let track = try await asset.loadTracks(withMediaType: .video).first else {
    throw NotchedError(.file, "\(url.lastPathComponent) has no video track")
  }
  let (size, formats) = try await track.load(.naturalSize, .formatDescriptions)
  let duration = try await asset.load(.duration)
  let code = formats.first.map { CMFormatDescriptionGetMediaSubType($0) } ?? 0
  let codec = String(decoding: [24, 16, 8, 0].map { UInt8((code >> UInt32($0)) & 0xff) }, as: UTF8.self)
  return VideoFacts(codec: codec, width: Int(size.width), height: Int(size.height), seconds: duration.seconds)
}
