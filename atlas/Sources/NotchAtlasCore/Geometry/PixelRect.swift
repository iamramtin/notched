// Whole-pixel rectangles and the notch rectangle macOS reports.

/// A rectangle in whole pixels, origin top-left.
public struct PixelRect: Equatable, Hashable, Sendable, CustomStringConvertible {
  public var x: Int
  public var y: Int
  public var width: Int
  public var height: Int

  public init(x: Int, y: Int, width: Int, height: Int) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  public var maxX: Int { x + width }
  public var maxY: Int { y + height }
  public var isEmpty: Bool { width <= 0 || height <= 0 }
  public var description: String { "\(width)×\(height) px at (\(x), \(y))" }

  /// The smallest whole-pixel rectangle holding `r`: edges round outward.
  public static func enclosing<Space>(_ r: Rect<Space>) -> PixelRect {
    let x0 = Int(r.minX.rounded(.down))
    let y0 = Int(r.minY.rounded(.down))
    let x1 = Int(r.maxX.rounded(.up))
    let y1 = Int(r.maxY.rounded(.up))
    return PixelRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
  }

  public func intersection(_ o: PixelRect) -> PixelRect {
    let x0 = max(x, o.x)
    let y0 = max(y, o.y)
    let x1 = min(maxX, o.maxX)
    let y1 = min(maxY, o.maxY)
    return PixelRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
  }
}

/// The notch's rectangle in global AppKit coordinates (origin bottom-left, y up), from what NSScreen reports: the
/// widths of the menu bar areas left and right of it (auxiliaryTopLeftArea, auxiliaryTopRightArea), which run from the
/// screen's edges to the notch, and the top safe-area inset, its height. Only the areas' widths are used, so either
/// coordinate convention AppKit gives them in works. Nil on a display without a notch.
public func reportedNotchRect(
  screenFrame: Rect<GlobalPoints>, safeTop: Double, leftArea: Rect<GlobalPoints>?, rightArea: Rect<GlobalPoints>?
) -> Rect<GlobalPoints>? {
  guard let leftArea, let rightArea, safeTop > 0 else { return nil }
  let width = screenFrame.width - leftArea.width - rightArea.width
  guard width > 0 else { return nil }
  return Rect(x: screenFrame.minX + leftArea.width, y: screenFrame.maxY - safeTop, width: width, height: safeTop)
}

/// A global AppKit rectangle as whole pixels of the display whose frame is `screenFrame`, origin at its top-left:
/// the flip from y up to y down, edges rounded outward.
public func localPixelRect(_ rect: Rect<GlobalPoints>, screenFrame: Rect<GlobalPoints>, scale: Double) -> PixelRect {
  let left = ((rect.minX - screenFrame.minX) * scale).rounded(.down)
  let right = ((rect.maxX - screenFrame.minX) * scale).rounded(.up)
  let top = ((screenFrame.maxY - rect.maxY) * scale).rounded(.down)
  let bottom = ((screenFrame.maxY - rect.minY) * scale).rounded(.up)
  return PixelRect(x: Int(left), y: Int(top), width: Int(right - left), height: Int(bottom - top))
}
