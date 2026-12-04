// ReportedInputs: the raw values a reader captures about one display in one mode, in AppKit's own form, before any
// derivation. The record (`ReportedGeometry`) and the macOS notch both derive from these through the functions here, so
// the two cannot disagree on where the reported notch lies.

/// The values a reader captures: what macOS reports about one display, in one mode, on one OS build. AppKit's own
/// form: frames in global points (origin at the main display's bottom-left, y up). No field can hold a name, a serial
/// number, or a path.
public struct ReportedInputs: Equatable, Sendable {
  public var key: ProfileKey
  public var osVersion: String
  public var osBuild: String
  /// The mode's framebuffer size, pixels.
  public var framebufferWidth: Int
  public var framebufferHeight: Int
  /// The mode's size, points.
  public var pointWidth: Double
  public var pointHeight: Double
  /// `NSScreen.backingScaleFactor`.
  public var backingScale: Double
  /// The mode's refresh rate, Hz; 0 when macOS reports none.
  public var refreshRate: Double
  public var screenFrame: Rect<GlobalPoints>
  public var visibleFrame: Rect<GlobalPoints>
  public var safeAreaInsets: ReportedGeometry.Insets
  public var auxiliaryTopLeftArea: Rect<GlobalPoints>?
  public var auxiliaryTopRightArea: Rect<GlobalPoints>?

  public init(
    key: ProfileKey, osVersion: String, osBuild: String, framebufferWidth: Int, framebufferHeight: Int,
    pointWidth: Double,
    pointHeight: Double, backingScale: Double, refreshRate: Double, screenFrame: Rect<GlobalPoints>,
    visibleFrame: Rect<GlobalPoints>, safeAreaInsets: ReportedGeometry.Insets,
    auxiliaryTopLeftArea: Rect<GlobalPoints>?, auxiliaryTopRightArea: Rect<GlobalPoints>?
  ) {
    self.key = key
    self.osVersion = osVersion
    self.osBuild = osBuild
    self.framebufferWidth = framebufferWidth
    self.framebufferHeight = framebufferHeight
    self.pointWidth = pointWidth
    self.pointHeight = pointHeight
    self.backingScale = backingScale
    self.refreshRate = refreshRate
    self.screenFrame = screenFrame
    self.visibleFrame = visibleFrame
    self.safeAreaInsets = safeAreaInsets
    self.auxiliaryTopLeftArea = auxiliaryTopLeftArea
    self.auxiliaryTopRightArea = auxiliaryTopRightArea
  }

  /// The display in this mode: the one place the panel's, the framebuffer's, and the points' spaces are tied together.
  public var geometry: DisplayGeometry {
    DisplayGeometry(
      panelWidth: key.panelWidth, panelHeight: key.panelHeight, framebufferWidth: framebufferWidth,
      framebufferHeight: framebufferHeight, pointWidth: pointWidth, pointHeight: pointHeight,
      globalOrigin: Point(x: screenFrame.minX, y: screenFrame.minY))
  }

  /// The rectangle macOS reports for the notch, in points from the display's top-left, y down; nil when it reports
  /// none.
  public var reportedNotch: Rect<DisplayPoints>? {
    guard
      let global = reportedNotchRect(
        screenFrame: screenFrame, safeTop: safeAreaInsets.top, leftArea: auxiliaryTopLeftArea,
        rightArea: auxiliaryTopRightArea)
    else { return nil }
    return Rect(
      x: global.minX - screenFrame.minX, y: screenFrame.maxY - global.maxY, width: global.width, height: global.height)
  }
}

/// The reported notch in panel pixels: `notch` (display points) through `geometry`, cut to the panel, each edge at the
/// resolution of a record (0.001 px). Nil when there is no notch, or nothing of it lies on the panel. The conversion
/// `Notch` and a record's `cutoutRectangle` share.
public func reportedCutoutRectangle(notch: Rect<DisplayPoints>?, geometry: DisplayGeometry) -> Rect<PanelPixels>? {
  guard let notch, let pointsToPanel = geometry.panelToPoints.inverse else { return nil }
  let r = pointsToPanel.apply(notch)
  let w = Double(geometry.panelWidth)
  let h = Double(geometry.panelHeight)
  func edge(_ v: Double, _ limit: Double) -> Double { JSONValue.fixed(min(max(v, 0), limit)) }
  let x0 = edge(r.minX, w)
  let x1 = edge(r.maxX, w)
  let y0 = edge(r.minY, h)
  let y1 = edge(r.maxY, h)
  guard x1 > x0, y1 > y0 else { return nil }
  return Rect(x: x0, y: y0, width: JSONValue.fixed(x1 - x0), height: JSONValue.fixed(y1 - y0))
}
