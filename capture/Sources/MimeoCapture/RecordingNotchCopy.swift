// The notch copy of a recording, made after it stops: the plain file read back frame by frame, black drawn over each
// frame by the same mask a screenshot gets, and written again beside it as `name.notch.mp4`, with the plain file's
// codec, frame times, colour tags, and about its bit rate. The plain file is never changed, and recording itself
// pays nothing for the copy.
import AVFoundation
import MimeoCore
import NotchedCore

/// Where a recording's notch copy goes: `name.mp4` → `name.notch.mp4`.
public func recordingNotchURL(_ url: URL) -> URL {
  url.deletingPathExtension().appendingPathExtension("notch").appendingPathExtension(recordingExtension)
}

/// What writing a notch copy produced.
public struct RecordingNotchCopy: Sendable {
  public let url: URL
  public let frames: Int
  public let bytes: Int
}

/// Writes the notch copy of the recording at `source` to `destination`: every frame with `mask` drawn in, and
/// `record` (the notch record, as compact JSON) as the file's description metadata. The file appears at
/// `destination` only once it is complete; a failure leaves nothing there.
public func writeRecordingNotchCopy(
  of source: URL, mask: NotchMask, record: JSONValue, to destination: URL
) async throws -> RecordingNotchCopy {
  do {
    return try await writeCopy(of: source, mask: mask, record: record, to: destination)
  } catch let e as NotchedError {
    throw e
  } catch {
    throw NotchedError(.file, "cannot make \(destination.lastPathComponent): \(error.localizedDescription)")
  }
}

private func writeCopy(
  of source: URL, mask: NotchMask, record: JSONValue, to destination: URL
) async throws -> RecordingNotchCopy {
  let asset = AVURLAsset(url: source)
  guard let track = try await asset.loadTracks(withMediaType: .video).first else {
    throw NotchedError(.file, "\(source.lastPathComponent) has no video track")
  }
  let (size, formats, rate, dataRate, range) = try await track.load(
    .naturalSize, .formatDescriptions, .nominalFrameRate, .estimatedDataRate, .timeRange)
  let width = Int(size.width)
  let height = Int(size.height)
  guard let format = formats.first else { throw NotchedError(.file, "\(source.lastPathComponent) has no video format") }
  let codec = try videoCodec(of: format)

  var compression: [String: Any] = [:]
  if rate > 0 { compression[AVVideoExpectedSourceFrameRateKey] = Int(rate.rounded()) }
  if dataRate > 0 { compression[AVVideoAverageBitRateKey] = Int(dataRate) }
  var video: [String: Any] = [
    AVVideoCodecKey: codec, AVVideoWidthKey: width, AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: compression,
  ]
  if let colour = colourProperties(of: format) { video[AVVideoColorPropertiesKey] = colour }

  // written under a hidden name, then moved into place, so a half-written copy never looks like a finished one
  let partial = destination.deletingLastPathComponent().appendingPathComponent(
    ".\(destination.deletingPathExtension().lastPathComponent).partial.\(recordingExtension)")
  try? FileManager.default.removeItem(at: partial)
  var frames = 0
  do {
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    output.alwaysCopiesSampleData = false
    reader.add(output)
    let writer = try AVAssetWriter(outputURL: partial, fileType: .mp4)
    let description = AVMutableMetadataItem()
    description.identifier = .commonIdentifierDescription
    description.value = String(decoding: try record.canonicalCompact(), as: UTF8.self) as NSString
    writer.metadata = [description]
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: video)
    input.transform = try await track.load(.preferredTransform)
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
    writer.add(input)
    guard reader.startReading() else {
      throw NotchedError(
        .encoder, "cannot read \(source.lastPathComponent): \(reader.error?.localizedDescription ?? "")")
    }
    guard writer.startWriting() else {
      throw NotchedError(.encoder, "cannot write the notch copy: \(writer.error?.localizedDescription ?? "")")
    }
    var started = false
    while let sample = output.copyNextSampleBuffer() {
      guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
      let time = CMSampleBufferGetPresentationTimeStamp(sample)
      if !started {
        writer.startSession(atSourceTime: time)
        started = true
      }
      CVPixelBufferLockBaseAddress(buffer, [])
      if let base = CVPixelBufferGetBaseAddress(buffer) {
        mask.draw(
          into: base, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), width: CVPixelBufferGetWidth(buffer),
          height: CVPixelBufferGetHeight(buffer))
      }
      CVPixelBufferUnlockBaseAddress(buffer, [])
      while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
      guard adaptor.append(buffer, withPresentationTime: time) else {
        throw NotchedError(
          .encoder, "the notch copy stopped at frame \(frames + 1): \(writer.error?.localizedDescription ?? "")")
      }
      frames += 1
    }
    if reader.status == .failed {
      throw NotchedError(
        .encoder, "cannot read \(source.lastPathComponent): \(reader.error?.localizedDescription ?? "")")
    }
    guard frames > 0 else { throw NotchedError(.file, "\(source.lastPathComponent) has no frames") }
    input.markAsFinished()
    // the plain file's last frame lasts until Stop: frames come only when the screen changes, so end there too
    if range.end.isNumeric { writer.endSession(atSourceTime: range.end) }
    await writer.finishWriting()
    guard writer.status == .completed else {
      throw NotchedError(.encoder, "the notch copy wasn't finished: \(writer.error?.localizedDescription ?? "")")
    }
    try? FileManager.default.removeItem(at: destination)
    try FileManager.default.moveItem(at: partial, to: destination)
  } catch {
    try? FileManager.default.removeItem(at: partial)
    throw error
  }
  let bytes = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.intValue ?? 0
  return RecordingNotchCopy(url: destination, frames: frames, bytes: bytes)
}

/// The writer's codec for a recording's format: H.264 or HEVC, as Mimeo records.
private func videoCodec(of format: CMFormatDescription) throws -> AVVideoCodecType {
  switch CMFormatDescriptionGetMediaSubType(format) {
  case kCMVideoCodecType_H264: return .h264
  case kCMVideoCodecType_HEVC, kCMVideoCodecType_HEVCWithAlpha: return .hevc
  default: throw NotchedError(.encoder, "the recording is neither H.264 nor HEVC")
  }
}

/// The source's colour primaries, transfer function, and matrix, so the copy is tagged as the plain file is; nil when
/// the source doesn't carry all three.
private func colourProperties(of format: CMFormatDescription) -> [String: Any]? {
  func tag(_ key: CFString) -> String? { CMFormatDescriptionGetExtension(format, extensionKey: key) as? String }
  guard
    let primaries = tag(kCMFormatDescriptionExtension_ColorPrimaries),
    let transfer = tag(kCMFormatDescriptionExtension_TransferFunction),
    let matrix = tag(kCMFormatDescriptionExtension_YCbCrMatrix)
  else { return nil }
  return [
    AVVideoColorPrimariesKey: primaries, AVVideoTransferFunctionKey: transfer, AVVideoYCbCrMatrixKey: matrix,
  ]
}
