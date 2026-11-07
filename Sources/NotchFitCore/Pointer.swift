// Pointer zones: where the pointer is decides which value a drag sets. Only the current stage's zones are live; the
// rest are inert. A drag snaps to the panel pixel under the pointer, mirrored about the centre line.
import Foundation
import NotchedCore

/// The three steps of a hand fit, then the review.
public enum Stage: Int, CaseIterable, Sendable {
  case box, corners, shoulders, review
  /// Optional, after the review: the corners' squareness.
  case detail

  public var title: String {
    switch self {
    case .box: "Box"
    case .corners: "Corners"
    case .shoulders: "Shoulders"
    case .review: "Review"
    case .detail: "Detail"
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
  /// The target a pointer at `point` would set in `stage`, or nil where no zone of that stage lies.
  public func target(at point: Point<PanelPixels>, stage: Stage) -> Target? {
    let dx = abs(point.x - centre)
    let y = point.y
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
    case .review, .detail:
      return nil
    }
  }

  /// This fit with the pointer's pixel applied to `target`, mirrored: the pixel under the pointer becomes the dot, so
  /// the edge is the pixel's inner side.
  public func settingTarget(_ target: Target, at point: Point<PanelPixels>) -> HandFit {
    var out = self
    let column = Int(point.x.rounded(.down))
    let row = Int(point.y.rounded(.down))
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
}
