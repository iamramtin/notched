// Still captures with ScreenCaptureKit: a whole display, a rectangle of one on whole points, or one window. Mimeo's
// own windows are left out. An image whose size is not the one asked for is an error, never resized.
import AppKit
import MimeoCore
import NotchedCore
import NotchedMac
@preconcurrency import ScreenCaptureKit

/// What to capture.
public enum CaptureTarget: Equatable, Sendable {
  /// The whole display.
  case display
  /// A rectangle of the display, in its pixels, on whole points.
  case rect(PixelRect)
  /// One window, without its shadow.
  case window(CGWindowID)
}

/// A captured still.
public struct Still: @unchecked Sendable {
  public let image: CGImage
  /// Where the image lies on its display, in framebuffer pixels.
  public let rect: PixelRect
  public let display: DisplayFacts
  public let scale: Double

  public init(image: CGImage, rect: PixelRect, display: DisplayFacts, scale: Double) {
    self.image = image
    self.rect = rect
    self.display = display
    self.scale = scale
  }
}

/// Captures `target` on `display`. Permission errors come back as `permission`; anything else as `capture`.
public func captureStill(_ target: CaptureTarget, on display: DisplayFacts, cursor: Bool) async throws -> Still {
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
  let config = SCStreamConfiguration()
  config.showsCursor = cursor
  config.captureResolution = .best
  config.pixelFormat = kCVPixelFormatType_32BGRA
  config.colorSpaceName = CGColorSpace.sRGB
  config.scalesToFit = false
  let filter: SCContentFilter
  var rect: PixelRect
  switch target {
  case .display, .rect:
    filter = SCContentFilter(display: scDisplay, excludingApplications: own, exceptingWindows: [])
    let scale = Double(filter.pointPixelScale)
    let full = PixelRect(
      x: 0, y: 0, width: Int((Double(filter.contentRect.width) * scale).rounded()),
      height: Int((Double(filter.contentRect.height) * scale).rounded()))
    rect = full
    if case .rect(let r) = target {
      rect = r.intersection(full)
      guard !rect.isEmpty else { throw NotchedError(.usage, "the region is not on the display") }
      let p = pointRect(rect, scale: scale)
      config.sourceRect = CGRect(x: p.x, y: p.y, width: p.width, height: p.height)
    }
    config.width = rect.width
    config.height = rect.height
  case .window(let id):
    guard let window = content.windows.first(where: { $0.windowID == id }) else {
      throw NotchedError(.capture, "window \(id) is no longer on screen")
    }
    filter = SCContentFilter(desktopIndependentWindow: window)
    config.ignoreShadowsSingleWindow = true
    let scale = Double(filter.pointPixelScale)
    // the window's frame in the display's top-left points, then pixels
    let f = window.frame
    let d = CGDisplayBounds(display.displayID)
    rect = PixelRect(
      x: Int(((f.minX - d.minX) * scale).rounded()), y: Int(((f.minY - d.minY) * scale).rounded()),
      width: Int((f.width * scale).rounded()), height: Int((f.height * scale).rounded()))
    config.width = rect.width
    config.height = rect.height
  }
  let image: CGImage
  do {
    image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
  } catch {
    throw captureError(error, doing: "capture")
  }
  guard image.width == config.width, image.height == config.height else {
    throw NotchedError(
      .capture, "asked for \(config.width)×\(config.height) px and got \(image.width)×\(image.height); not resized")
  }
  return Still(image: image, rect: rect, display: display, scale: Double(filter.pointPixelScale))
}

/// A ScreenCaptureKit failure as a typed error: Screen Recording refused is `permission`, anything else `capture`.
func captureError(_ error: Error, doing what: String) -> NotchedError {
  if let e = error as? SCStreamError, e.code == .userDeclined {
    return NotchedError(.permission, "Screen Recording is not allowed for Mimeo")
  }
  if (error as NSError).domain == SCStreamErrorDomain,
    (error as NSError).code == SCStreamError.Code.userDeclined.rawValue
  {
    return NotchedError(.permission, "Screen Recording is not allowed for Mimeo")
  }
  return NotchedError(.capture, "could not \(what): \(error.localizedDescription)")
}
