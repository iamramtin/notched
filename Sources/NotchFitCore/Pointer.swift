// Pointer zones: where the pointer is decides which value a drag sets. Only the current stage's zones are live; the
// rest are inert. A drag snaps to the panel pixel under the pointer, mirrored about the centre line.
import Foundation
import NotchedCore

/// The steps of a hand fit, then the review. A notch is fitted in `box`, `corners`, and `shoulders`; a hole in `place`
/// and `size`. Then comes `panelCorner`, the panel's four corners one after the other, and `review` closes both.
public enum Stage: Int, CaseIterable, Sendable {
  case box, corners, shoulders, review
  /// Optional, after the review: the corners' squareness.
  case detail
  /// A hole: where the box lies.
  case place
  /// A hole: how large the box is.
  case size
  /// After the cut-out's stages: the panel's four outer corners, one turn each (`FitSession.activeCorner`).
  case panelCorner

  public var title: String {
    switch self {
    case .box: "Box"
    case .corners: "Corners"
    case .shoulders: "Shoulders"
    case .review: "Review"
    case .detail: "Detail"
    case .place: "Place"
    case .size: "Size"
    case .panelCorner: "Panel"
    }
  }

  /// The stages a fit of `kind` goes through, in order.
  public static func sequence(for kind: FitKind) -> [Stage] {
    switch kind {
    case .notch: [.box, .corners, .shoulders, .panelCorner, .review, .detail]
    case .hole: [.place, .size, .panelCorner, .review]
    }
  }
}

/// A value the keys or the pointer move.
public enum Target: Equatable, Sendable {
  case width, depth
  /// Both lower-corner radii, linked.
  case cornerRadius
  case cornerX, cornerY
  case shoulder
  /// The lower corners' squareness.
  case squareness
}

/// How far a zone reaches from the outline, panel px.
public let zoneReach = 24.0

extension HandFit {
  /// The side a pointer at `point` is on: left of the split or right of it.
  public func side(at point: Point<PanelPixels>) -> Side { point.x < shape.split ? .left : .right }

  /// The target a pointer at `point` would set in `stage`, or nil where no zone of that stage lies. While the sides
  /// are apart, the zones are the nearer side's.
  public func target(at point: Point<PanelPixels>, stage: Stage) -> Target? {
    guard sides == .apart else {
      return Self.zone(
        dx: abs(point.x - centre), y: point.y, in: shape, circular: circular, stage: stage)
    }
    let halves = shape.halves()
    let half = side(at: point) == .left ? halves.left : halves.right
    return Self.zone(dx: abs(point.x - half.centre), y: point.y, in: half, circular: circular, stage: stage)
  }

  /// The zone of a mirrored notch `shape`, for a point `dx` px from its centre line and `y` px down.
  private static func zone(dx: Double, y: Double, in shape: NotchShape, circular: Bool, stage: Stage) -> Target? {
    let halfWidth = shape.halfWidth
    let depth = shape.depth
    let cornerX = shape.cornerX
    let cornerY = shape.cornerY
    let shoulder = shape.shoulder
    switch stage {
    case .box:
      // distance to the sides (x = ±halfWidth, y within the depth) and to the bottom (y = depth, x within the sides)
      let alongSide = min(max(y, 0), depth)
      let sideDistance = ((dx - halfWidth) * (dx - halfWidth) + (y - alongSide) * (y - alongSide)).squareRoot()
      let alongBottom = min(dx, halfWidth)
      let bottomDistance = ((dx - alongBottom) * (dx - alongBottom) + (y - depth) * (y - depth)).squareRoot()
      guard min(sideDistance, bottomDistance) <= zoneReach else { return nil }
      return sideDistance <= bottomDistance ? .width : .depth
    case .corners:
      let reachX = max(cornerX, zoneReach)
      let reachY = max(cornerY, zoneReach)
      guard dx >= halfWidth - reachX, dx <= halfWidth + zoneReach, y >= depth - reachY, y <= depth + zoneReach else {
        return nil
      }
      return circular ? .cornerRadius : (halfWidth - dx >= depth - y ? .cornerX : .cornerY)
    case .shoulders:
      let reach = max(shoulder, zoneReach)
      guard dx >= halfWidth, dx <= halfWidth + reach, y >= 0, y <= reach else { return nil }
      return .shoulder
    case .review, .detail, .place, .size, .panelCorner:
      return nil
    }
  }

  /// This fit with the pointer's pixel applied to `target`: the pixel under the pointer becomes the dot, so the edge is
  /// the pixel's inner side. Mirrored, it applies to both sides; apart, to the side the pointer is on.
  public func settingTarget(_ target: Target, at point: Point<PanelPixels>) -> HandFit {
    var out = self
    let column = Int(point.x.rounded(.down))
    let row = Int(point.y.rounded(.down))
    guard sides == .apart else {
      // the pixel centre's distance from the centre line, whichever side it is on
      let distance = abs(Double(column) + 0.5 - centre)
      switch target {
      case .width:
        out.setHalfWidth(distance - 0.5)
      case .depth:
        out.setDepth(Double(row))
      case .cornerRadius:
        out.setCircularCorner(max(halfWidth - distance + 0.5, depth - Double(row)))
      case .cornerX:
        out.setCornerX(halfWidth - distance + 0.5)
      case .cornerY:
        out.setCornerY(depth - Double(row))
      case .shoulder:
        out.setShoulder(distance - halfWidth + 0.5)
      case .squareness:
        break
      }
      return out
    }
    let side = side(at: point)
    let own = values(of: side)
    // the pixel centre's distance from the centre line towards its own side
    let distance = side == .left ? centre - (Double(column) + 0.5) : Double(column) + 0.5 - centre
    switch target {
    case .width:
      out.setHalfWidth(distance - 0.5, side: side)
    case .depth:
      out.setDepth(Double(row))
    case .cornerRadius:
      out.setCircularCorner(max(own.halfWidth - distance + 0.5, depth - Double(row)), side: side)
    case .cornerX:
      out.setCornerX(own.halfWidth - distance + 0.5, side: side)
    case .cornerY:
      out.setCornerY(depth - Double(row), side: side)
    case .shoulder:
      out.setShoulder(distance - own.halfWidth + 0.5, side: side)
    case .squareness:
      break
    }
    return out
  }
}
