import AVFoundation
import Foundation
import MimeoCapture
import MimeoCore
import NotchedCore
import Testing

/// Writes `frames` frames of mid-grey at 30 fps, as H.264 tagged sRGB-like (BT.709), the way a recording looks.
func greyMovie(_ url: URL, width: Int, height: Int, frames: Int) async throws {
  let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
  let input = AVAssetWriterInput(
    mediaType: .video,
    outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
      AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
      ],
    ])
  let adaptor = AVAssetWriterInputPixelBufferAdaptor(
    assetWriterInput: input,
    sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width,
      kCVPixelBufferHeightKey as String: height,
    ])
  writer.add(input)
  #expect(writer.startWriting())
  writer.startSession(atSourceTime: .zero)
  for i in 0..<frames {
    var pb: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &pb)
    let buffer = try #require(pb)
    CVPixelBufferLockBaseAddress(buffer, [])
    let base = try #require(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
    let bpr = CVPixelBufferGetBytesPerRow(buffer)
    for y in 0..<height { for x in 0..<width * 4 { base[y * bpr + x] = x % 4 == 3 ? 255 : 128 } }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
    #expect(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)))
  }
  input.markAsFinished()
  await writer.finishWriting()
  #expect(writer.status == .completed)
}

/// Every frame's mean green value over `rect`, decoded as BGRA.
func meanGreen(_ url: URL, in rect: PixelRect) async throws -> [Double] {
  let asset = AVURLAsset(url: url)
  let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
  let reader = try AVAssetReader(asset: asset)
  let out = AVAssetReaderTrackOutput(
    track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
  reader.add(out)
  #expect(reader.startReading())
  var means: [Double] = []
  while let sample = out.copyNextSampleBuffer() {
    let buffer = try #require(CMSampleBufferGetImageBuffer(sample))
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    let base = try #require(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
    let bpr = CVPixelBufferGetBytesPerRow(buffer)
    var sum = 0
    for y in rect.y..<rect.maxY { for x in rect.x..<rect.maxX { sum += Int(base[y * bpr + x * 4 + 1]) } }
    CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
    means.append(Double(sum) / Double(rect.width * rect.height))
  }
  return means
}

@Suite struct RecordingNotchCopyTests {
  @Test func aCopyIsDrawnIntoEveryFrameAndKeepsTheFilesShape() async throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let plain = dir.appendingPathComponent("Screen Recording 2026-11-06 at 10.00.00.mp4")
    try await greyMovie(plain, width: 256, height: 128, frames: 30)
    let before = try Data(contentsOf: plain)
    // fully covered at the top left, half covered beside it
    let mask = NotchMask(
      rect: PixelRect(x: 0, y: 0, width: 128, height: 32),
      alpha: (0..<32).flatMap { _ in [UInt8](repeating: 255, count: 64) + [UInt8](repeating: 128, count: 64) })
    let record: JSONValue = .object(["applied": .bool(true), "operation": .string(notchOperation)])
    let copy = recordingNotchURL(plain)
    #expect(copy.lastPathComponent == "Screen Recording 2026-11-06 at 10.00.00.notch.mp4")

    let result = try await writeRecordingNotchCopy(of: plain, mask: mask, record: record, to: copy)
    #expect(result.frames == 30 && result.url == copy && result.bytes > 0)
    #expect(try Data(contentsOf: plain) == before, "the plain file is never changed")
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() == [
        "Screen Recording 2026-11-06 at 10.00.00.mp4", "Screen Recording 2026-11-06 at 10.00.00.notch.mp4",
      ], "no partial file is left")

    let facts = try await inspectVideo(copy)
    let plainFacts = try await inspectVideo(plain)
    #expect(facts.codec == "avc1" && facts.width == 256 && facts.height == 128)
    #expect(abs(facts.seconds - plainFacts.seconds) < 0.05)

    let covered = try await meanGreen(copy, in: PixelRect(x: 8, y: 4, width: 48, height: 24))
    let half = try await meanGreen(copy, in: PixelRect(x: 72, y: 4, width: 48, height: 24))
    let clear = try await meanGreen(copy, in: PixelRect(x: 160, y: 64, width: 64, height: 48))
    #expect(covered.count == 30 && half.count == 30 && clear.count == 30)
    // lossy, so within a few levels: black, half the grey, and the grey untouched
    #expect(covered.allSatisfy { $0 < 8 }, "\(covered.max() ?? -1)")
    #expect(half.allSatisfy { abs($0 - 64) < 8 }, "\(half.min() ?? -1)…\(half.max() ?? -1)")
    #expect(clear.allSatisfy { abs($0 - 128) < 6 }, "\(clear.min() ?? -1)…\(clear.max() ?? -1)")

    let metadata = try await AVURLAsset(url: copy).load(.commonMetadata)
    let description = try #require(
      AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierDescription).first)
    #expect(try await description.load(.stringValue) == String(decoding: try record.canonicalCompact(), as: UTF8.self))
    let format = try #require(try await AVURLAsset(url: copy).loadTracks(withMediaType: .video).first)
    let tags = try #require(try await format.load(.formatDescriptions).first)
    #expect(
      CMFormatDescriptionGetExtension(tags, extensionKey: kCMFormatDescriptionExtension_ColorPrimaries) as? String
        == AVVideoColorPrimaries_ITU_R_709_2, "tagged as the plain file is")
  }

  @Test func aFailureLeavesNoFile() async throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let notAMovie = dir.appendingPathComponent("broken.mp4")
    try Data("not a movie".utf8).write(to: notAMovie)
    let mask = NotchMask(rect: PixelRect(x: 0, y: 0, width: 1, height: 1), alpha: [255])
    await #expect(throws: NotchedError.self) {
      _ = try await writeRecordingNotchCopy(of: notAMovie, mask: mask, record: .null, to: recordingNotchURL(notAMovie))
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["broken.mp4"])
  }
}
