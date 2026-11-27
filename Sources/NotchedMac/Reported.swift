// Reported: reads what macOS reports about a display, as the raw inputs of a reported-geometry record. Reads Core
// Graphics, IOKit mode flags, NSScreen, `kern.osversion`, and ProcessInfo. Never changes a display mode, needs no
// permission, and never reads a serial number, identifier of the machine, name of the host or the user, or a path.
import AppKit
import CoreGraphics
import Foundation
import NotchedCore

/// The inputs of display `id` in its active mode; nil when it is not active. The one reader behind `DisplayFacts` and
/// `ReportedGeometry`, so the notch and the record cannot disagree.
@MainActor
public func captureReportedInputs(_ id: CGDirectDisplayID) -> ReportedInputs? {
  guard let mode = CGDisplayCopyDisplayMode(id) else { return nil }
  let bounds = CGDisplayBounds(id)
  let native = nativePixels(id) ?? (mode.pixelWidth, mode.pixelHeight)
  let builtIn = CGDisplayIsBuiltin(id) != 0
  let key = ProfileKey(
    modelIdentifier: builtIn ? hardwareModel() : "external", panelWidth: native.0, panelHeight: native.1,
    displayVendor: Int(CGDisplayVendorNumber(id)), displayProduct: Int(CGDisplayModelNumber(id)))
  guard let screen = screen(for: id) else {
    // no screen: the display's bounds stand in for its frame, and nothing is reported about a notch
    let frame = Rect<GlobalPoints>(x: bounds.minX, y: 0, width: bounds.width, height: bounds.height)
    return ReportedInputs(
      key: key, osVersion: operatingSystemVersion(), osBuild: operatingSystemBuild(), pixelWidth: mode.pixelWidth,
      pixelHeight: mode.pixelHeight, pointWidth: bounds.width, pointHeight: bounds.height,
      backingScale: Double(mode.pixelWidth) / bounds.width, refreshRate: mode.refreshRate, screenFrame: frame,
      visibleFrame: frame, safeAreaInsets: ReportedGeometry.Insets(top: 0, left: 0, bottom: 0, right: 0),
      auxiliaryTopLeftArea: nil, auxiliaryTopRightArea: nil)
  }
  let insets = screen.safeAreaInsets
  return ReportedInputs(
    key: key, osVersion: operatingSystemVersion(), osBuild: operatingSystemBuild(), pixelWidth: mode.pixelWidth,
    pixelHeight: mode.pixelHeight, pointWidth: bounds.width, pointHeight: bounds.height,
    backingScale: screen.backingScaleFactor, refreshRate: mode.refreshRate, screenFrame: globalRect(screen.frame),
    visibleFrame: globalRect(screen.visibleFrame),
    safeAreaInsets: ReportedGeometry.Insets(
      top: insets.top, left: insets.left, bottom: insets.bottom, right: insets.right),
    auxiliaryTopLeftArea: screen.auxiliaryTopLeftArea.map(globalRect),
    auxiliaryTopRightArea: screen.auxiliaryTopRightArea.map(globalRect))
}

extension ReportedGeometry {
  /// The built-in display's record, in its active mode. Throws `display` when no built-in display is active, or the
  /// reported values make no record.
  @MainActor
  public static func builtIn() throws -> ReportedGeometry {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(32, &ids, &count) == .success,
      let id = ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }),
      let inputs = captureReportedInputs(id)
    else { throw NotchedError(.display, "no built-in display is active") }
    return try ReportedGeometry(inputs)
  }
}

extension ReportedInputs {
  /// These inputs with `mode`'s pixels, points, and refresh rate, the rest as captured: how a test builds a record for
  /// each mode a display lists, without switching to it.
  func replacingMode(_ mode: CGDisplayMode) -> ReportedInputs {
    var o = self
    o.pixelWidth = mode.pixelWidth
    o.pixelHeight = mode.pixelHeight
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
func operatingSystemBuild() -> String { sysctlString("kern.osversion") ?? "unknown" }

func sysctlString(_ name: String) -> String? {
  var size = 0
  guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
  var buffer = [CChar](repeating: 0, count: size)
  guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
  return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
}
