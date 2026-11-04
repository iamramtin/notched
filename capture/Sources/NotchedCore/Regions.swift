// Capture regions as whole-pixel rectangles of one display, and the frame size a recording can encode. Coordinates
// follow ScreenCaptureKit's: origin at the display's top-left corner, y down. A display's pixel size is its size in
// points times its point-to-pixel scale, so nothing here assumes a resolution or a scale.
import Foundation
import NotchAtlasCore

/// A preset part of one display.
public enum Region: String, CaseIterable, Sendable {
  case full = "full"
  case topHalf = "top-half"
  case bottomHalf = "bottom-half"
  case leftHalf = "left-half"
  case rightHalf = "right-half"
  case topQuarter = "top-quarter"

  public var title: String {
    switch self {
    case .full: return "Full screen"
    case .topHalf: return "Top half"
    case .bottomHalf: return "Bottom half"
    case .leftHalf: return "Left half"
    case .rightHalf: return "Right half"
    case .topQuarter: return "Top quarter"
    }
  }

  /// Accepts the name in any case, with "-", "_", " ", or nothing between the words ("top-half", "TopHalf"), and
  /// "fullscreen" or "full-screen" for full.
  public init?(name: String) {
    let key = name.lowercased().filter(\.isLetter)
    if key == "fullscreen" {
      self = .full
      return
    }
    guard let match = Region.allCases.first(where: { $0.rawValue.filter(\.isLetter) == key }) else { return nil }
    self = match
  }
}

/// The region on a display `width`×`height` pixels. Boundaries round down, so a side's two halves always add up to
/// the whole: on a display 1117 pixels high the top half is 558 rows and the bottom half the other 559.
public func pixelRect(_ region: Region, width w: Int, height h: Int) -> PixelRect {
  switch region {
  case .full: return PixelRect(x: 0, y: 0, width: w, height: h)
  case .topHalf: return PixelRect(x: 0, y: 0, width: w, height: h / 2)
  case .bottomHalf: return PixelRect(x: 0, y: h / 2, width: w, height: h - h / 2)
  case .leftHalf: return PixelRect(x: 0, y: 0, width: w / 2, height: h)
  case .rightHalf: return PixelRect(x: w / 2, y: 0, width: w - w / 2, height: h)
  case .topQuarter: return PixelRect(x: 0, y: 0, width: w, height: h / 4)
  }
}

/// The region in a display's pixels, its edges on whole points: the display's size in points split by
/// `pixelRect`'s rules, then scaled. ScreenCaptureKit rounds a source rectangle to whole points (a 245.5-point top
/// quarter of a 982-point display came back as 246 points squeezed into 491 rows), so regions are cut on whole points
/// and map onto pixels one to one. On a 1512×982-point display at 2x, the top quarter is 245 points, 490 pixels.
public func regionRect(_ region: Region, pointWidth: Int, pointHeight: Int, scale: Double) -> PixelRect {
  wholePoints(pixelRect(region, width: pointWidth, height: pointHeight), scale: scale)
}

/// A rectangle given in whole points, in pixels.
func wholePoints(_ p: PixelRect, scale: Double) -> PixelRect {
  func px(_ v: Int) -> Int { Int((Double(v) * scale).rounded()) }
  return PixelRect(x: px(p.x), y: px(p.y), width: px(p.maxX) - px(p.x), height: px(p.maxY) - px(p.y))
}

/// A rectangle drawn on a display, in points, snapped outward to whole points and cut to the display, in pixels.
/// Nil when nothing of it is on the display.
public func snappedRect(_ drawn: Rect<DisplayPoints>, pointWidth: Int, pointHeight: Int, scale: Double) -> PixelRect? {
  let p = PixelRect.enclosing(drawn).intersection(PixelRect(x: 0, y: 0, width: pointWidth, height: pointHeight))
  guard !p.isEmpty else { return nil }
  return wholePoints(p, scale: scale)
}

/// The same rectangle in points, for a stream's source rectangle.
public func pointRect(_ r: PixelRect, scale: Double) -> Rect<DisplayPoints> {
  Rect(x: Double(r.x) / scale, y: Double(r.y) / scale, width: Double(r.width) / scale, height: Double(r.height) / scale)
}

/// A video codec and the largest frame its widely played level allows, in 16×16 macroblocks.
public enum Codec: String, CaseIterable, Sendable {
  /// H.264 level 5.2: 36,864 macroblocks (4096×2304), which QuickTime, browsers, and chat apps play.
  case h264
  /// HEVC level 6.2: 35,651,584 luma samples (8192×4352), as 139,264 macroblocks.
  case hevc

  public var maxMacroblocks: Int { self == .h264 ? 36_864 : 139_264 }
}

public func macroblocks(_ width: Int, _ height: Int) -> Int { ((width + 15) / 16) * ((height + 15) / 16) }

/// What a recording of a region captures (`source`) and the frame size it encodes.
public struct RecordingSize: Equatable, Sendable {
  public var source: PixelRect
  public var width: Int
  public var height: Int
  /// The frame is smaller than `source`, because `source` is larger than the codec's level allows.
  public var scaled: Bool

  public init(source: PixelRect, width: Int, height: Int, scaled: Bool) {
    self.source = source
    self.width = width
    self.height = height
    self.scaled = scaled
  }
}

/// Even dimensions, which 4:2:0 sampling needs: while the width or height is odd, the region loses its last whole
/// point on that side (one pixel at a scale of 1; at 2x a whole-point region is always even), so the source stays on
/// whole points and pixels map one to one. A region larger than the codec's level allows is scaled down, its aspect
/// ratio kept.
///
///     recordingSize(for: PixelRect(x: 0, y: 0, width: 1513, height: 982), scale: 1)  // source and frame 1512×982
///     recordingSize(for: PixelRect(x: 0, y: 0, width: 5120, height: 2880), scale: 2) // frame 4096×2304, scaled
public func recordingSize(for rect: PixelRect, scale: Double = 1, codec: Codec = .h264) -> RecordingSize {
  var source = rect
  let point = max(1, Int(scale.rounded()))
  // an odd size at an even scale is not on whole points anyway
  let step = point % 2 == 1 ? point : 1
  while source.width % 2 != 0 && source.width > step { source.width -= step }
  while source.height % 2 != 0 && source.height > step { source.height -= step }
  let limit = codec.maxMacroblocks
  if macroblocks(source.width, source.height) <= limit {
    return RecordingSize(source: source, width: source.width, height: source.height, scaled: false)
  }
  let factor = (Double(limit * 256) / Double(source.width * source.height)).squareRoot()
  var width = Int(Double(source.width) * factor) & ~1
  var height = Int(Double(source.height) * factor) & ~1
  while width > 2 && height > 2 && macroblocks(width, height) > limit {
    width -= 2
    height = Int(Double(width) * Double(source.height) / Double(source.width)) & ~1
  }
  return RecordingSize(source: source, width: width, height: height, scaled: true)
}
