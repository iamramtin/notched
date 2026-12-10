// Reported: reads what macOS reports about a display, as the raw inputs of a reported-geometry record. Reads Core
// Graphics, IOKit mode flags, NSScreen, `kern.osversion`, and ProcessInfo. Never changes a display mode, needs no
// permission, and never reads a serial number, identifier of the machine, name of the host or the user, or a path.
import AppKit
import CoreGraphics
import Foundation
import NotchedCore

/// What macOS reported about one display in its active mode, before any stand-in for a value it did not report.
struct DisplayReading {
  /// What NSScreen reported; nil when no screen shows the display.
  struct Screen {
    var backingScale: Double
    var frame: Rect<GlobalPoints>
    var visibleFrame: Rect<GlobalPoints>
    var safeAreaInsets: ReportedGeometry.Insets
    var auxiliaryTopLeftArea: Rect<GlobalPoints>?
    var auxiliaryTopRightArea: Rect<GlobalPoints>?
  }

  var isBuiltIn: Bool
  var modelIdentifier: String
  var displayVendor: Int
  var displayProduct: Int
  var osVersion: String
  var osBuild: String
  var framebufferWidth: Int
  var framebufferHeight: Int
  var pointWidth: Double
  var pointHeight: Double
  var originX: Double
  var refreshRate: Double
  /// The panel's size in the mode IOKit flags as native; nil when it flags none.
  var nativePanel: (width: Int, height: Int)?
  var screen: Screen?

  /// The inputs of a record: only what macOS reported.
  /// - Throws: `display` when macOS reports no native mode or no screen for the display, as nothing is invented in its
  ///   place.
  func recordInputs() throws -> ReportedInputs {
    guard let nativePanel else { throw NotchedError(.display, "macOS reports no native mode for the display") }
    guard let screen else { throw NotchedError(.display, "macOS reports no screen for the display") }
    return inputs(panel: nativePanel, screen: screen)
  }

  /// The inputs of a `DisplayFacts`, which every active display has: the current framebuffer stands in for an
  /// unflagged native mode, and the display's bounds for a missing screen, which then reports no notch.
  func factsInputs() -> ReportedInputs {
    let frame = Rect<GlobalPoints>(x: originX, y: 0, width: pointWidth, height: pointHeight)
    let standIn = Screen(
      backingScale: Double(framebufferWidth) / pointWidth, frame: frame, visibleFrame: frame,
      safeAreaInsets: ReportedGeometry.Insets(top: 0, left: 0, bottom: 0, right: 0), auxiliaryTopLeftArea: nil,
      auxiliaryTopRightArea: nil)
    return inputs(panel: nativePanel ?? (framebufferWidth, framebufferHeight), screen: screen ?? standIn)
  }

  private func inputs(panel: (width: Int, height: Int), screen: Screen) -> ReportedInputs {
    ReportedInputs(
      key: ProfileKey(
        modelIdentifier: isBuiltIn ? modelIdentifier : "external", panelWidth: panel.width, panelHeight: panel.height,
        displayVendor: displayVendor, displayProduct: displayProduct),
      osVersion: osVersion, osBuild: osBuild, framebufferWidth: framebufferWidth, framebufferHeight: framebufferHeight,
      pointWidth: pointWidth,
      pointHeight: pointHeight, backingScale: screen.backingScale, refreshRate: refreshRate, screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame, safeAreaInsets: screen.safeAreaInsets,
      auxiliaryTopLeftArea: screen.auxiliaryTopLeftArea, auxiliaryTopRightArea: screen.auxiliaryTopRightArea)
  }
}

/// What macOS reports about display `id` in its active mode; nil when it is not active.
@MainActor
func readDisplay(_ id: CGDirectDisplayID) -> DisplayReading? {
  guard let mode = CGDisplayCopyDisplayMode(id) else { return nil }
  let bounds = CGDisplayBounds(id)
  let screen = screen(for: id).map { screen -> DisplayReading.Screen in
    let insets = screen.safeAreaInsets
    return DisplayReading.Screen(
      backingScale: screen.backingScaleFactor, frame: globalRect(screen.frame),
      visibleFrame: globalRect(screen.visibleFrame),
      safeAreaInsets: ReportedGeometry.Insets(
        top: insets.top, left: insets.left, bottom: insets.bottom, right: insets.right),
      auxiliaryTopLeftArea: screen.auxiliaryTopLeftArea.map(globalRect),
      auxiliaryTopRightArea: screen.auxiliaryTopRightArea.map(globalRect))
  }
  return DisplayReading(
    isBuiltIn: CGDisplayIsBuiltin(id) != 0, modelIdentifier: hardwareModel(),
    displayVendor: Int(CGDisplayVendorNumber(id)), displayProduct: Int(CGDisplayModelNumber(id)),
    osVersion: operatingSystemVersion(), osBuild: operatingSystemBuild(), framebufferWidth: mode.pixelWidth,
    framebufferHeight: mode.pixelHeight, pointWidth: bounds.width, pointHeight: bounds.height, originX: bounds.minX,
    refreshRate: mode.refreshRate, nativePanel: nativePixels(id), screen: screen)
}

/// The inputs of display `id` in its active mode, for its `DisplayFacts`; nil when it is not active. A value macOS
/// does not report is stood in for here; a record never takes one (`ReportedGeometry.builtIn`).
@MainActor
public func captureReportedInputs(_ id: CGDirectDisplayID) -> ReportedInputs? {
  readDisplay(id)?.factsInputs()
}

extension ReportedGeometry {
  /// The built-in display's record, in its active mode. Throws `display` when no built-in display is active, macOS
  /// reports no native mode or screen for it, or the reported values make no record.
  @MainActor
  public static func builtIn() throws -> ReportedGeometry {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(32, &ids, &count) == .success,
      let id = ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }),
      let reading = readDisplay(id)
    else { throw NotchedError(.display, "no built-in display is active") }
    return try ReportedGeometry(try reading.recordInputs())
  }
}

extension ReportedInputs {
  /// These inputs with `mode`'s pixels, points, and refresh rate, the rest as captured: how a test builds a record for
  /// each mode a display lists, without switching to it.
  func replacingMode(_ mode: CGDisplayMode) -> ReportedInputs {
    var o = self
    o.framebufferWidth = mode.pixelWidth
    o.framebufferHeight = mode.pixelHeight
    o.pointWidth = Double(mode.width)
    o.pointHeight = Double(mode.height)
    o.refreshRate = mode.refreshRate
    return o
  }
}

/// The NSScreen showing display `id`.
@MainActor
func screen(for id: CGDirectDisplayID) -> NSScreen? {
  NSScreen.screens.first {
    ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
  }
}

func globalRect(_ r: NSRect) -> Rect<GlobalPoints> { Rect(x: r.minX, y: r.minY, width: r.width, height: r.height) }

/// The OS version as a record states it: `26.1`, with the patch only when it is not 0.
func operatingSystemVersion() -> String {
  let v = ProcessInfo.processInfo.operatingSystemVersion
  return v.patchVersion == 0
    ? "\(v.majorVersion).\(v.minorVersion)" : "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
}

/// The OS build, such as `25B78`: `kern.osversion`.
func operatingSystemBuild() -> String { kernelOSBuild() ?? "unknown" }

/// The OS build, such as `25B78`, read from `kern.osversion`; nil when it cannot be read or is empty. Reads nothing of
/// the display, so a caller that needs only the build does not need a built-in display.
public func kernelOSBuild() -> String? {
  guard let build = sysctlString("kern.osversion"), !build.isEmpty else { return nil }
  return build
}

func sysctlString(_ name: String) -> String? {
  var size = 0
  guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
  var buffer = [CChar](repeating: 0, count: size)
  guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
  return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
}
