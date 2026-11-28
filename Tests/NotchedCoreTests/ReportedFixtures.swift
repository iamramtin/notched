import Foundation
import NotchedCore

/// Synthetic reported inputs for a built-in 3024×1964 panel (key Test1,1), at its native mode of 1512×982 pt (a 184×32 pt
/// notch at x 664 pt) or at the scaled mode of 2268×1473 px, 1134×736.5 pt (a 138×24 pt notch at x 498 pt). Not what
/// any device reported: the OS version and build are placeholders.
func syntheticReportedInputs(scaled: Bool = false, notch: Bool = true) -> ReportedInputs {
  let (w, h, top, left) = scaled ? (1134.0, 736.5, 24.0, 498.0) : (1512.0, 982.0, 32.0, 664.0)
  let right = scaled ? 498.0 : 664.0
  return ReportedInputs(
    key: ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227),
    osVersion: "0.0", osBuild: "0A0", framebufferWidth: scaled ? 2268 : 3024, framebufferHeight: scaled ? 1473 : 1964,
    pointWidth: w, pointHeight: h, backingScale: 2, refreshRate: 60, screenFrame: Rect(x: 0, y: 0, width: w, height: h),
    visibleFrame: Rect(x: 0, y: 0, width: w, height: h - top),
    safeAreaInsets: ReportedGeometry.Insets(top: notch ? top : 0, left: 0, bottom: 0, right: 0),
    auxiliaryTopLeftArea: notch ? Rect(x: 0, y: h - top, width: left, height: top) : nil,
    auxiliaryTopRightArea: notch ? Rect(x: w - right, y: h - top, width: right, height: top) : nil)
}

/// `document` with the value at `path` replaced, or removed when `value` is nil.
func edited(_ document: JSONValue, _ path: [String], to value: JSONValue?) -> JSONValue {
  guard let head = path.first, var o = document.objectValue else { return value ?? document }
  if path.count == 1 {
    o[head] = value
  } else {
    o[head] = edited(o[head] ?? .null, Array(path.dropFirst()), to: value)
  }
  return .object(o)
}
