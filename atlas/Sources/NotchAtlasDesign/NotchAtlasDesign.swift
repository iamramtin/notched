// NotchAtlasDesign: design geometry over a measured contour (offsets, clearance, rings, unions, morphs, fits).
// Foundation only; no windows, timers, or animation curves.
import NotchAtlasCore

/// Module identity.
public enum NotchAtlasDesign {
  /// Version of the core library this module was built against.
  public static let coreVersion = NotchAtlas.version
}

/// The affine map taking rectangle `from` onto rectangle `to`, each axis scaled on its own. With `flipY`, `from`'s
/// top edge lands on `to`'s bottom edge, as when drawing panel pixels (y down) into an AppKit view (y up).
public func mapping<From: CoordinateSpace, To: CoordinateSpace>(
  _ from: Rect<From>, onto to: Rect<To>, flipY: Bool = false
) -> Transform<From, To> {
  let sx = from.width > 0 ? to.width / from.width : 1
  let sy = from.height > 0 ? to.height / from.height : 1
  if flipY {
    return Transform(a: sx, b: 0, c: 0, d: -sy, tx: to.minX - sx * from.minX, ty: to.maxY + sy * from.minY)
  }
  return Transform(a: sx, b: 0, c: 0, d: sy, tx: to.minX - sx * from.minX, ty: to.minY - sy * from.minY)
}
