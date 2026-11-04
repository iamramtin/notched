// notched-bench: measures ways of recording the built-in display with the notch drawn in, so the way recordings get
// their notch copy can be chosen on evidence. It covers the display with a window that changes every frame, records
// it each way for the same time, and reports frames, CPU, GPU, energy, file size, and whether the notch drawn
// matches the screenshot rule exactly.
//
//   0  plain: SCRecordingOutput, no notch (the baseline)
//   1  live, CPU: SCStream frames drawn into in place, then AVAssetWriter
//   2  live, Core Image: SCStream frames composited by Core Image into new buffers, then AVAssetWriter
//   3  afterwards: the plain file from way 0 read back, drawn into, and written again
//   4  live, both: SCRecordingOutput writing the plain file while each frame is copied, drawn into, and written by
//      AVAssetWriter, so the raw recording is kept as well
//
// Usage: notched-bench [--seconds 10] [--fps 60] [--ways 0,1,2,3,4] [--profile FILE | --vectors DIR] [--json] [--keep]
import AVFoundation
import AppKit
import CoreImage
import NotchAtlasCore
import NotchAtlasMac
import NotchedCapture
import NotchedCore
@preconcurrency import ScreenCaptureKit

// MARK: options

struct Options {
  var seconds = 10.0
  var fps = 60
  var ways = [0, 1, 2, 3, 4]
  var profile: String?
  var vectors = "../atlas/vectors"
  var json = false
  var keep = false
}

func usage(_ message: String) -> Never {
  FileHandle.standardError.write(
    Data(
      """
      notched-bench: \(message)
      usage: notched-bench [--seconds N] [--fps N] [--ways 0,1,2,3,4] [--profile FILE | --vectors DIR] [--json] [--keep]

      """.utf8))
  exit(2)
}

func parseOptions() -> Options {
  var o = Options()
  var args = Array(CommandLine.arguments.dropFirst())
  func value(_ flag: String) -> String {
    guard !args.isEmpty else { usage("\(flag) needs a value") }
    return args.removeFirst()
  }
  while !args.isEmpty {
    let a = args.removeFirst()
    switch a {
    case "--seconds":
      guard let s = Double(value(a)), s >= 2, s <= 600 else { usage("--seconds is 2 to 600") }
      o.seconds = s
    case "--fps":
      guard let f = Int(value(a)), f >= 1, f <= 120 else { usage("--fps is 1 to 120") }
      o.fps = f
    case "--ways":
      let w = value(a).split(separator: ",").compactMap { Int($0) }
      guard !w.isEmpty, w.allSatisfy({ (0...4).contains($0) }) else { usage("--ways lists 0 to 4") }
      o.ways = w
    case "--profile": o.profile = value(a)
    case "--vectors": o.vectors = value(a)
    case "--json": o.json = true
    case "--keep": o.keep = true
    case "-h", "--help": usage("measures ways of recording with the notch drawn in")
    default: usage("unknown option \(a)")
    }
  }
  // way 3 reads way 0's file
  if o.ways.contains(3) && !o.ways.contains(0) { o.ways.insert(0, at: 0) }
  return o
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("notched-bench: \(message)\n".utf8))
  exit(1)
}

// MARK: counters

/// Process CPU, GPU, and energy, and the whole machine's CPU ticks.
struct Usage {
  var cpu: Double = 0  // seconds
  var gpu: Double = 0  // seconds
  var energy: Double = 0  // joules
  var hostBusy: UInt64 = 0
  var hostTotal: UInt64 = 0

  static func now() -> Usage {
    var u = Usage()
    var power = task_power_info_v2()
    var count = mach_msg_type_number_t(MemoryLayout<task_power_info_v2>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &power) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO_V2), $0, &count)
      }
    }
    if kr == KERN_SUCCESS {
      // CPU and GPU times are in Mach absolute-time ticks; energy is in nanojoules
      var base = mach_timebase_info_data_t()
      mach_timebase_info(&base)
      let tick = Double(base.numer) / Double(base.denom) / 1e9
      u.cpu = Double(power.cpu_energy.total_user + power.cpu_energy.total_system) * tick
      u.gpu = Double(power.gpu_energy.task_gpu_utilisation) * tick
      u.energy = Double(power.task_energy) / 1e9
    }
    var load = host_cpu_load_info()
    var n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
    let hr = withUnsafeMutablePointer(to: &load) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
        host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n)
      }
    }
    if hr == KERN_SUCCESS {
      let t = load.cpu_ticks
      u.hostBusy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3)
      u.hostTotal = u.hostBusy + UInt64(t.2)
    }
    return u
  }

  static func - (a: Usage, b: Usage) -> Usage {
    Usage(
      cpu: a.cpu - b.cpu, gpu: a.gpu - b.gpu, energy: a.energy - b.energy, hostBusy: a.hostBusy &- b.hostBusy,
      hostTotal: a.hostTotal &- b.hostTotal)
  }
}

/// Per-frame figures gathered on the stream's queue.
final class FrameLog: @unchecked Sendable {
  private let lock = NSLock()
  private(set) var complete = 0
  private(set) var late = 0
  private(set) var writerDrops = 0
  private(set) var work: [Double] = []
  private(set) var gaps = 0
  private var lastTime: Double?
  private(set) var checked = 0
  private(set) var mismatchedBytes = 0
  private(set) var maxDifference = 0
  private(set) var outsideChanged = 0

  func frame(at time: Double, interval: Double) {
    lock.withLock {
      complete += 1
      if let last = lastTime, time - last > interval * 1.5 { gaps += 1 }
      lastTime = time
    }
  }

  func worked(_ seconds: Double, interval: Double) {
    lock.withLock {
      work.append(seconds)
      if seconds > interval { late += 1 }
    }
  }

  func dropped() { lock.withLock { writerDrops += 1 } }

  func compared(mismatched: Int, maxDifference d: Int, outsideChanged o: Int) {
    lock.withLock {
      checked += 1
      mismatchedBytes += mismatched
      maxDifference = max(maxDifference, d)
      outsideChanged += o
    }
  }

  func percentile(_ p: Double) -> Double {
    lock.withLock {
      guard !work.isEmpty else { return 0 }
      let s = work.sorted()
      return s[min(s.count - 1, Int(Double(s.count - 1) * p))]
    }
  }
}

// MARK: the notch, drawn and checked

/// A frame's mask rows, and 16 rows just below them, copied before drawing so the result can be checked. Rows are
/// stored packed, `width` × 4 bytes each, so frames with different row strides compare alike.
struct Before {
  let mask: [UInt8]
  let below: [UInt8]
}

/// `count` rows from `y0`, packed to `width` × 4 bytes each.
func copyRows(_ base: UnsafeRawPointer, bytesPerRow: Int, width: Int, from y0: Int, count: Int, height: Int)
  -> [UInt8]
{
  var out: [UInt8] = []
  for y in max(0, y0)..<min(height, y0 + count) {
    out += UnsafeRawBufferPointer(start: base + y * bytesPerRow, count: width * 4)
  }
  return out
}

func before(_ base: UnsafeRawPointer, mask: NotchMask, bytesPerRow: Int, width: Int, height: Int) -> Before {
  Before(
    mask: copyRows(
      base, bytesPerRow: bytesPerRow, width: width, from: mask.rect.y, count: mask.rect.height, height: height),
    below: copyRows(base, bytesPerRow: bytesPerRow, width: width, from: mask.rect.maxY, count: 16, height: height))
}

/// Compares a drawn frame with the rule applied to its copy: colour bytes that differ in the mask's rows, the largest
/// difference, and colour bytes changed in the 16 rows below the mask, which nothing should touch.
func check(
  _ before: Before, after base: UnsafeRawPointer, mask: NotchMask, bytesPerRow: Int, width: Int, height: Int,
  log: FrameLog
) {
  var want = before.mask
  let rows = want.count / (width * 4)
  want.withUnsafeMutableBytes { p in
    // the copy starts at the mask's first row
    let shifted = NotchMask(
      rect: PixelRect(x: mask.rect.x, y: 0, width: mask.rect.width, height: mask.rect.height), alpha: mask.alpha)
    shifted.draw(into: p.baseAddress!, bytesPerRow: width * 4, width: width, height: rows)
  }
  let got = copyRows(base, bytesPerRow: bytesPerRow, width: width, from: mask.rect.y, count: rows, height: height)
  var mismatched = 0
  var worst = 0
  for i in 0..<min(want.count, got.count) where i % 4 != 3 {
    let d = abs(Int(want[i]) - Int(got[i]))
    if d > 0 {
      mismatched += 1
      worst = max(worst, d)
    }
  }
  let below = copyRows(base, bytesPerRow: bytesPerRow, width: width, from: mask.rect.maxY, count: 16, height: height)
  var outside = 0
  for i in 0..<min(below.count, before.below.count) where i % 4 != 3 && below[i] != before.below[i] { outside += 1 }
  log.compared(mismatched: mismatched, maxDifference: worst, outsideChanged: outside)
}

// MARK: Core Image

/// The mask as premultiplied black, positioned for Core Image (y up) in a frame `height` pixels tall.
func maskImage(_ m: NotchMask, frameHeight height: Int) -> CIImage {
  var bytes = [UInt8](repeating: 0, count: m.rect.width * m.rect.height * 4)
  for i in 0..<m.alpha.count { bytes[i * 4 + 3] = m.alpha[i] }
  let image = CIImage(
    bitmapData: Data(bytes), bytesPerRow: m.rect.width * 4,
    size: CGSize(width: m.rect.width, height: m.rect.height), format: .BGRA8, colorSpace: nil)
  return image.transformed(by: CGAffineTransform(translationX: CGFloat(m.rect.x), y: CGFloat(height - m.rect.maxY)))
}

// MARK: one live way

/// Records with an SCStream whose frames are drawn into and written by AVAssetWriter (ways 1 and 2), or with
/// SCRecordingOutput (way 0).
final class LiveWay: NSObject, SCStreamOutput, SCStreamDelegate, SCRecordingOutputDelegate, @unchecked Sendable {
  let way: Int
  let mask: NotchMask
  let width: Int
  let height: Int
  let interval: Double
  let log = FrameLog()
  let queue = DispatchQueue(label: "com.iamramtin.notched.bench", qos: .userInteractive)
  var writer: AVAssetWriter?
  var input: AVAssetWriterInput?
  var adaptor: AVAssetWriterInputPixelBufferAdaptor?
  let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])
  lazy var ciMask = maskImage(mask, frameHeight: height)
  private var sessionStarted = false
  private var frameIndex = 0
  var failure: String?

  init(way: Int, mask: NotchMask, width: Int, height: Int, fps: Int) {
    self.way = way
    self.mask = mask
    self.width = width
    self.height = height
    self.interval = 1 / Double(fps)
  }

  func makeWriter(_ url: URL, fps: Int) throws {
    let w = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let i = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [AVVideoExpectedSourceFrameRateKey: fps],
      ])
    i.expectsMediaDataInRealTime = true
    let a = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: i,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
      ])
    w.add(i)
    guard w.startWriting() else { throw AtlasError(.encoder, w.error?.localizedDescription ?? "cannot start writing") }
    writer = w
    input = i
    adaptor = a
  }

  func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .screen, frameStatus(sample) == .complete, let pb = CMSampleBufferGetImageBuffer(sample) else {
      return
    }
    let time = CMSampleBufferGetPresentationTimeStamp(sample)
    log.frame(at: time.seconds, interval: interval)
    guard way != 0, let writer, let input, let adaptor else { return }
    let start = DispatchTime.now().uptimeNanoseconds
    if !sessionStarted {
      writer.startSession(atSourceTime: time)
      sessionStarted = true
    }
    frameIndex += 1
    let sampleThis = frameIndex % 30 == 1
    var out: CVPixelBuffer = pb
    CVPixelBufferLockBaseAddress(pb, [])
    let base = CVPixelBufferGetBaseAddress(pb)!
    let bpr = CVPixelBufferGetBytesPerRow(pb)
    let copy = sampleThis ? before(base, mask: mask, bytesPerRow: bpr, width: width, height: height) : nil
    if way == 1 {
      mask.draw(into: base, bytesPerRow: bpr, width: width, height: height)
      if let copy { check(copy, after: base, mask: mask, bytesPerRow: bpr, width: width, height: height, log: log) }
      CVPixelBufferUnlockBaseAddress(pb, [])
    } else if way == 4 {
      // the stream's buffer also goes to the plain recording, so it is copied before drawing
      var made: CVPixelBuffer?
      if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) }
      guard let target = made else {
        CVPixelBufferUnlockBaseAddress(pb, [])
        log.dropped()
        return
      }
      CVPixelBufferLockBaseAddress(target, [])
      let tbase = CVPixelBufferGetBaseAddress(target)!
      let tbpr = CVPixelBufferGetBytesPerRow(target)
      for y in 0..<height { memcpy(tbase + y * tbpr, base + y * bpr, width * 4) }
      CVPixelBufferUnlockBaseAddress(pb, [])
      mask.draw(into: tbase, bytesPerRow: tbpr, width: width, height: height)
      if let copy { check(copy, after: tbase, mask: mask, bytesPerRow: tbpr, width: width, height: height, log: log) }
      CVPixelBufferUnlockBaseAddress(target, [])
      out = target
    } else {
      CVPixelBufferUnlockBaseAddress(pb, [])
      guard let pool = adaptor.pixelBufferPool else {
        log.dropped()
        return
      }
      var made: CVPixelBuffer?
      CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
      guard let target = made else {
        log.dropped()
        return
      }
      ci.render(
        ciMask.composited(over: CIImage(cvPixelBuffer: pb)), to: target,
        bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: nil)
      out = target
      if let copy {
        CVPixelBufferLockBaseAddress(target, .readOnly)
        check(
          copy, after: CVPixelBufferGetBaseAddress(target)!, mask: mask,
          bytesPerRow: CVPixelBufferGetBytesPerRow(target),
          width: width, height: height, log: log)
        CVPixelBufferUnlockBaseAddress(target, .readOnly)
      }
    }
    if input.isReadyForMoreMediaData {
      if !adaptor.append(out, withPresentationTime: time) { log.dropped() }
    } else {
      log.dropped()
    }
    log.worked(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9, interval: interval)
  }

  func stream(_ stream: SCStream, didStopWithError error: Error) { failure = error.localizedDescription }
  func recordingOutput(_ r: SCRecordingOutput, didFailWithError error: Error) { failure = error.localizedDescription }
}

// MARK: the moving window

/// A borderless window over the whole display, above the menu bar, whose colour and a bar move every frame.
@MainActor
final class Mover {
  let window: NSWindow
  let bar = CALayer()
  var link: CADisplayLink?
  let began = Date()
  let label = NSTextField(labelWithString: "")

  init(screen: NSScreen) {
    window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.level = NSWindow.Level(Int(CGWindowLevelForKey(.statusWindow)) + 1)
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    window.setFrame(screen.frame, display: true)
    let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
    view.wantsLayer = true
    bar.backgroundColor = NSColor.white.cgColor
    bar.frame = CGRect(x: 0, y: 0, width: 40, height: screen.frame.height)
    view.layer?.addSublayer(bar)
    label.font = .monospacedDigitSystemFont(ofSize: 18, weight: .medium)
    label.textColor = .white
    label.frame = CGRect(x: 40, y: screen.frame.height / 2, width: 900, height: 30)
    view.addSubview(label)
    window.contentView = view
    link = view.displayLink(target: self, selector: #selector(step))
    link?.add(to: .main, forMode: .common)
    window.orderFrontRegardless()
  }

  @objc func step(_ link: CADisplayLink) {
    let t = Date().timeIntervalSince(began)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    window.contentView?.layer?.backgroundColor =
      NSColor(hue: t.truncatingRemainder(dividingBy: 4) / 4, saturation: 0.6, brightness: 0.8, alpha: 1).cgColor
    let w = window.frame.width
    bar.frame.origin.x = (t * 600).truncatingRemainder(dividingBy: w)
    CATransaction.commit()
  }

  func close() {
    link?.invalidate()
    window.orderOut(nil)
  }
}

// MARK: running

struct WayResult {
  var way: Int
  var name: String
  var seconds: Double
  var usage: Usage
  var log: FrameLog
  var expected: Int
  var fileFrames: Int
  var bytes: Int
  var notchInFile: Int?
  var failure: String?

  var json: JSONValue {
    let host = usage.hostTotal > 0 ? Double(usage.hostBusy) / Double(usage.hostTotal) * 100 : 0
    func r(_ x: Double, _ places: Double = 1000) -> JSONValue { .number((x * places).rounded() / places) }
    return .object([
      "way": .integer(way), "name": .string(name), "seconds": r(seconds), "expectedFrames": .integer(expected),
      "framesDelivered": .integer(log.complete), "gaps": .integer(log.gaps), "lateFrames": .integer(log.late),
      "writerDrops": .integer(log.writerDrops), "framesInFile": .integer(fileFrames),
      "workP50ms": r(log.percentile(0.5) * 1000), "workP95ms": r(log.percentile(0.95) * 1000),
      "workMaxms": r(log.percentile(1) * 1000), "processCPUs": r(usage.cpu), "processGPUs": r(usage.gpu),
      "processEnergyJ": r(usage.energy), "machineCPUPercent": r(host, 10), "bytes": .integer(bytes),
      "megabitsPerSecond": r(Double(bytes) * 8 / max(seconds, 0.001) / 1e6),
      "framesChecked": .integer(log.checked), "mismatchedBytes": .integer(log.mismatchedBytes),
      "maxDifference": .integer(log.maxDifference), "bytesChangedOutsideNotch": .integer(log.outsideChanged),
      "notchCentreInFile": notchInFile.map { .integer($0) } ?? .null,
      "failure": failure.map { .string($0) } ?? .null,
    ])
  }
}

let wayNames = [
  0: "plain SCRecordingOutput (baseline)", 1: "live, CPU in place", 2: "live, Core Image",
  3: "afterwards, from the plain file", 4: "live, both: plain file kept, copy drawn on the CPU",
]

func countFrames(_ url: URL) async -> Int {
  let asset = AVURLAsset(url: url)
  guard let track = try? await asset.loadTracks(withMediaType: .video).first,
    let reader = try? AVAssetReader(asset: asset)
  else { return 0 }
  let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
  reader.add(out)
  reader.startReading()
  var n = 0
  while let s = out.copyNextSampleBuffer() { n += CMSampleBufferGetNumSamples(s) }
  return n
}

/// The brightest channel of the pixel at (x, y) in the middle frame of a file: near 0 where the notch was drawn.
func centreValue(_ url: URL, x: Int, y: Int) async -> Int? {
  let asset = AVURLAsset(url: url)
  guard let duration = try? await asset.load(.duration) else { return nil }
  let generator = AVAssetImageGenerator(asset: asset)
  generator.requestedTimeToleranceBefore = .zero
  generator.requestedTimeToleranceAfter = .zero
  guard let (image, _) = try? await generator.image(at: CMTime(seconds: duration.seconds / 2, preferredTimescale: 600))
  else { return nil }
  var px = [UInt8](repeating: 0, count: 4)
  let ctx = CGContext(
    data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
  return Int(px[0..<3].max()!)
}

func fileSize(_ url: URL) -> Int {
  (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
}

@MainActor
func live(
  way: Int, filter: SCContentFilter, mask: NotchMask, width: Int, height: Int, options: Options, url: URL,
  centre: (Int, Int)
) async -> WayResult {
  let config = SCStreamConfiguration()
  config.width = width
  config.height = height
  config.scalesToFit = false
  config.captureResolution = .best
  config.showsCursor = false
  config.pixelFormat = kCVPixelFormatType_32BGRA
  config.colorSpaceName = CGColorSpace.sRGB
  config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
  config.queueDepth = 6
  let w = LiveWay(way: way, mask: mask, width: width, height: height, fps: options.fps)
  var result = WayResult(
    way: way, name: wayNames[way]!, seconds: 0, usage: Usage(), log: w.log,
    expected: Int(options.seconds * Double(options.fps)), fileFrames: 0, bytes: 0)
  let stream = SCStream(filter: filter, configuration: config, delegate: w)
  var recording: SCRecordingOutput?
  do {
    try stream.addStreamOutput(w, type: .screen, sampleHandlerQueue: w.queue)
    if way == 0 || way == 4 {
      let oc = SCRecordingOutputConfiguration()
      oc.outputURL = way == 4 ? url.deletingPathExtension().appendingPathExtension("raw.mp4") : url
      oc.outputFileType = .mp4
      oc.videoCodecType = .h264
      let r = SCRecordingOutput(configuration: oc, delegate: w)
      try stream.addRecordingOutput(r)
      recording = r
    }
    if way != 0 { try w.makeWriter(url, fps: options.fps) }
    let u0 = Usage.now()
    let t0 = Date()
    try await stream.startCapture()
    try await Task.sleep(nanoseconds: UInt64(options.seconds * 1e9))
    try await stream.stopCapture()
    if way != 0 {
      if way == 4 { try await Task.sleep(nanoseconds: 500_000_000) }
      await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
        w.queue.async {
          w.input?.markAsFinished()
          w.writer?.finishWriting { c.resume() }
        }
      }
    } else {
      // SCRecordingOutput finishes writing shortly after the stream stops
      try await Task.sleep(nanoseconds: 500_000_000)
    }
    result.seconds = Date().timeIntervalSince(t0)
    result.usage = Usage.now() - u0
    withExtendedLifetime(recording) {}
  } catch {
    result.failure = error.localizedDescription
  }
  if let f = w.failure ?? w.writer?.error?.localizedDescription { result.failure = f }
  // way 4 writes two files: both count
  result.bytes =
    fileSize(url) + (way == 4 ? fileSize(url.deletingPathExtension().appendingPathExtension("raw.mp4")) : 0)
  result.fileFrames = await countFrames(url)
  if way != 0 { result.notchInFile = await centreValue(url, x: centre.0, y: centre.1) }
  return result
}

/// Way 3: reads the plain file, draws the notch into each frame, and writes it again, as fast as it goes.
func afterwards(from source: URL, mask: NotchMask, width: Int, height: Int, fps: Int, to url: URL, centre: (Int, Int))
  async -> WayResult
{
  let log = FrameLog()
  var result = WayResult(
    way: 3, name: wayNames[3]!, seconds: 0, usage: Usage(), log: log, expected: 0, fileFrames: 0, bytes: 0)
  let u0 = Usage.now()
  let t0 = Date()
  do {
    let asset = AVURLAsset(url: source)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
      throw AtlasError(.file, "the plain file has no video")
    }
    let reader = try AVAssetReader(asset: asset)
    let out = AVAssetReaderTrackOutput(
      track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    out.alwaysCopiesSampleData = false
    reader.add(out)
    let w = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [AVVideoExpectedSourceFrameRateKey: fps],
      ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
    w.add(input)
    guard reader.startReading(), w.startWriting() else {
      throw AtlasError(.encoder, (reader.error ?? w.error)?.localizedDescription ?? "cannot start")
    }
    var started = false
    var index = 0
    while let sample = out.copyNextSampleBuffer() {
      guard let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
      let time = CMSampleBufferGetPresentationTimeStamp(sample)
      if !started {
        w.startSession(atSourceTime: time)
        started = true
      }
      let begin = DispatchTime.now().uptimeNanoseconds
      index += 1
      log.frame(at: time.seconds, interval: 1 / Double(fps))
      CVPixelBufferLockBaseAddress(pb, [])
      let base = CVPixelBufferGetBaseAddress(pb)!
      let bpr = CVPixelBufferGetBytesPerRow(pb)
      let copy = index % 30 == 1 ? before(base, mask: mask, bytesPerRow: bpr, width: width, height: height) : nil
      mask.draw(into: base, bytesPerRow: bpr, width: width, height: height)
      if let copy { check(copy, after: base, mask: mask, bytesPerRow: bpr, width: width, height: height, log: log) }
      CVPixelBufferUnlockBaseAddress(pb, [])
      while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
      if !adaptor.append(pb, withPresentationTime: time) { log.dropped() }
      log.worked(Double(DispatchTime.now().uptimeNanoseconds - begin) / 1e9, interval: 1 / Double(fps))
    }
    input.markAsFinished()
    await w.finishWriting()
    if let e = reader.error ?? w.error { throw e }
  } catch {
    result.failure = error.localizedDescription
  }
  result.seconds = Date().timeIntervalSince(t0)
  result.usage = Usage.now() - u0
  result.expected = log.complete
  result.bytes = fileSize(url)
  result.fileFrames = await countFrames(url)
  result.notchInFile = await centreValue(url, x: centre.0, y: centre.1)
  return result
}

/// The profile to draw with: `--profile`, which must be measured or better and for the built-in display, or the
/// atlas's synthetic vector held as measured in memory (never written anywhere) when the panel is the vector's own.
func benchProfile(_ o: Options, display: DisplayFacts) -> Profile {
  if let path = o.profile {
    guard let data = FileManager.default.contents(atPath: path) else { fail("cannot read \(path)") }
    guard let p = (try? validateProfile(bytes: [UInt8](data)))?.profile else { fail("\(path) is not a valid profile") }
    guard p.key == display.key else { fail("\(path) is for another display") }
    guard case .success = authoritative(p) else {
      fail("\(path) is \(p.status.rawValue); measured or better is needed")
    }
    return p
  }
  guard display.key.panelWidth == 3024, display.key.panelHeight == 1964 else {
    fail("the synthetic outline fits a 3024×1964 panel only; pass --profile with this display's measured profile")
  }
  let file = URL(fileURLWithPath: o.vectors).appendingPathComponent("profile-synthetic-seed.json")
  guard let data = FileManager.default.contents(atPath: file.path),
    var m = (try? validateProfile(bytes: [UInt8](data)))?.profile
  else { fail("cannot read \(file.path); run from capture/ or pass --vectors") }
  m.id = "bench-measured"
  m.key = display.key
  m.status = .measured
  m.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
  m.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: "2026-11-04", contributor: "bench")]
  m.evidenceDigest = SHA256.hash(Array("bench".utf8)).prefixed
  do { return try m.sealed() } catch { fail("cannot seal the bench profile: \(error)") }
}

@MainActor
func run(_ o: Options) async {
  guard CGPreflightScreenCaptureAccess() else {
    fail("the terminal running this needs Screen Recording (System Settings › Privacy & Security)")
  }
  guard let display = activeDisplayFacts().first(where: \.isBuiltIn) else { fail("no built-in display is active") }
  guard display.geometry.isNative else { fail("set the built-in display to its default size first") }
  let profile = benchProfile(o, display: display)
  let full = PixelRect(x: 0, y: 0, width: display.geometry.framebufferWidth, height: display.geometry.framebufferHeight)
  let size = recordingSize(for: full, scale: display.geometry.scale)
  guard !size.scaled, size.source == full else { fail("the display is larger than H.264 records unscaled") }
  let plan: NotchPlan
  switch notchPlan(enabled: true, profile: profile, display: display.key, mode: display.mode, capture: full) {
  case .success(let p): plan = p
  case .failure(let r): fail(r.message)
  }
  let mask = NotchMask(plan)
  // the fully covered pixel nearest the mask's middle, where compression can't blend in content from outside
  let mid = (mask.rect.width / 2, mask.rect.height / 2)
  guard
    let solid = mask.alpha.indices.filter({ mask.alpha[$0] == 255 }).min(by: { a, b in
      let da =
        (a % mask.rect.width - mid.0) * (a % mask.rect.width - mid.0) + (a / mask.rect.width - mid.1)
        * (a / mask.rect.width - mid.1)
      let db =
        (b % mask.rect.width - mid.0) * (b % mask.rect.width - mid.0) + (b / mask.rect.width - mid.1)
        * (b / mask.rect.width - mid.1)
      return da < db
    })
  else { fail("the outline covers no pixel fully") }
  let centre = (mask.rect.x + solid % mask.rect.width, mask.rect.y + solid / mask.rect.width)

  let content: SCShareableContent
  do { content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) } catch {
    fail("cannot list displays: \(error.localizedDescription)")
  }
  guard let sc = content.displays.first(where: { $0.displayID == display.displayID }),
    let screen = NSScreen.screens.first(where: {
      ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display.displayID
    })
  else { fail("the built-in display cannot be captured") }
  // the moving window is this process's own, and it is what is recorded
  let filter = SCContentFilter(display: sc, excludingApplications: [], exceptingWindows: [])

  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-bench-\(UUID().uuidString)")
  try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  let mover = Mover(screen: screen)
  NSApp.activate(ignoringOtherApps: true)
  var results: [WayResult] = []
  for way in o.ways.sorted() where way != 3 {
    mover.label.stringValue = "notched-bench: way \(way), \(wayNames[way]!), \(Int(o.seconds)) s. Keep still."
    try? await Task.sleep(nanoseconds: 1_000_000_000)  // settle
    results.append(
      await live(
        way: way, filter: filter, mask: mask, width: full.width, height: full.height, options: o,
        url: dir.appendingPathComponent("way\(way).mp4"), centre: centre))
  }
  mover.close()
  if o.ways.contains(3) {
    results.append(
      await afterwards(
        from: dir.appendingPathComponent("way0.mp4"), mask: mask, width: full.width, height: full.height, fps: o.fps,
        to: dir.appendingPathComponent("way3.mp4"), centre: centre))
  }

  let report: JSONValue = .object([
    "tool": .string("notched-bench \(Notched.version)"),
    "display": .object([
      "key": .string(display.displayKey), "mode": .string(display.mode.description),
      "scale": .number(display.geometry.scale),
    ]),
    "profile": .object(["id": .string(profile.id), "status": .string(profile.status.rawValue)]),
    "fps": .integer(o.fps), "seconds": .number(o.seconds), "maskPixels": .integer(mask.alpha.filter { $0 > 0 }.count),
    "notchCentre": .array([.integer(centre.0), .integer(centre.1)]),
    "files": o.keep ? .string(dir.path) : .null,
    "ways": .array(results.map(\.json)),
  ])
  if !o.keep { try? FileManager.default.removeItem(at: dir) }
  if o.json {
    print(String(decoding: (try? report.canonicalCompact()) ?? [], as: UTF8.self))
  } else {
    printTable(results, options: o, files: o.keep ? dir.path : nil)
  }
  exit(results.contains { $0.failure != nil } ? 1 : 0)
}

func printTable(_ results: [WayResult], options o: Options, files: String?) {
  func f(_ x: Double, _ d: Int = 1) -> String { String(format: "%.\(d)f", x) }
  print("notched-bench: \(Int(o.seconds)) s at \(o.fps) fps per way; the screen changes every frame\n")
  for r in results {
    let host = r.usage.hostTotal > 0 ? Double(r.usage.hostBusy) / Double(r.usage.hostTotal) * 100 : 0
    print("way \(r.way): \(r.name)")
    if let failure = r.failure { print("  FAILED: \(failure)") }
    if r.way == 3 {
      print(
        "  frames    \(r.log.complete) read, \(r.log.writerDrops) refused by the writer, \(r.fileFrames) in the file")
    } else {
      print(
        "  frames    \(r.log.complete) delivered of \(r.expected) expected, \(r.log.gaps) gaps, \(r.log.late) late, \(r.log.writerDrops) dropped by the writer, \(r.fileFrames) in the file"
      )
    }
    if !r.log.work.isEmpty {
      print(
        "  per frame \(f(r.log.percentile(0.5) * 1000, 2)) ms median, \(f(r.log.percentile(0.95) * 1000, 2)) ms 95th, \(f(r.log.percentile(1) * 1000, 2)) ms max"
      )
    }
    print(
      "  cost      \(f(r.usage.cpu, 2)) s CPU, \(f(r.usage.gpu, 2)) s GPU, \(f(r.usage.energy, 1)) J (this process); machine CPU \(f(host))% over \(f(r.seconds)) s"
    )
    print("  file      \(f(Double(r.bytes) / 1e6)) MB, \(f(Double(r.bytes) * 8 / max(r.seconds, 0.001) / 1e6)) Mbit/s")
    if r.log.checked > 0 {
      print(
        "  exactness \(r.log.checked) frames checked: \(r.log.mismatchedBytes) bytes differ (max \(r.log.maxDifference)), \(r.log.outsideChanged) bytes changed below the notch"
      )
    }
    if let v = r.notchInFile { print("  in file   notch centre brightest channel \(v) (0 is black)") }
    print("")
  }
  if let files { print("files kept in \(files)") }
  print(
    "Way 3's time is after recording stops; the others run in real time. Energy and GPU count this process only; the encoder's work shows only in machine CPU."
  )
}

let options = parseOptions()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in await run(options) }
app.run()
