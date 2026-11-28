// HoleFit: a hand fit of a round hole in the panel (a circle or a stadium) as a box of whole pixels, and the limits it
// keeps to. The box maps exactly to NotchedDesign's HoleModel, which owns the outline and the pixel test.
import Foundation
import NotchedCore
import NotchedDesign

/// One edge of a hole's box.
public enum HoleEdge: Equatable, Sendable {
  case left, right, top, bottom
}

/// A value the keys or the pointer move while fitting a hole.
public enum HoleTarget: Equatable, Sendable {
  /// The whole box, size kept.
  case move
  /// One edge; the opposite edge stays.
  case edge(HoleEdge)
}

/// A hand fit of a hole on one panel. The box's edges are whole pixels; the dots are the pixels just outside each
/// edge, as the notch's are. A box as wide as it is tall is a circle; otherwise a stadium whose long side is the box's.
///
/// Hole fits are tested on synthetic shapes only: no display with a hole was available.
public struct HoleFit: Equatable, Sendable {
  public let panelWidth: Int
  public let panelHeight: Int
  /// Where the box may lie, panel px: the panel clear of its border by default, or less when the window cannot reach
  /// the rest.
  public let region: PixelRect
  /// The box's edges, whole px.
  public private(set) var left: Double
  public private(set) var top: Double
  public private(set) var width: Double
  public private(set) var height: Double
  /// Whether width and height are linked into one diameter.
  public private(set) var circle: Bool

  public var right: Double { left + width }
  public var bottom: Double { top + height }
  public var centre: Point<PanelPixels> { Point(x: left + width / 2, y: top + height / 2) }

  /// The smallest box: a radius of 1 px.
  public static let minimumSize = 2.0

  /// A fit with the given box, kept within the limits. `within` defaults to the panel clear of its border by 1 px.
  public init(
    panelWidth: Int, panelHeight: Int, left: Double, top: Double, width: Double, height: Double,
    within region: PixelRect? = nil
  ) {
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    self.region = region ?? PixelRect(x: 1, y: 1, width: max(0, panelWidth - 2), height: max(0, panelHeight - 2))
    self.left = left
    self.top = top
    self.width = width
    self.height = height
    circle = width == height
    clamp()
  }

  /// The shape the box describes: a circle, or a stadium whose axis is the box's longer side.
  public var model: HoleModel {
    let r = min(width, height) / 2
    let halfLength = abs(width - height) / 2
    if halfLength == 0 { return .circle(centre: centre, radius: r) }
    return .stadium(centre: centre, halfLength: halfLength, radius: r, angle: width > height ? 0 : .pi / 2)
  }

  /// The outline at `step` px; empty only if the limits failed to keep the model valid, which they do not.
  public func outline(step: Double = 0.2) -> [Point<PanelPixels>] { (try? model.outline(step: step)) ?? [] }

  // MARK: limits

  /// The widest the box may be, and the tallest.
  public var maximumWidth: Double { Double(region.width) }
  public var maximumHeight: Double { Double(region.height) }

  private mutating func clamp() {
    let cap = circle ? min(maximumWidth, maximumHeight) : maximumWidth
    width = min(max(width.rounded(), Self.minimumSize), cap)
    height = min(max(height.rounded(), Self.minimumSize), circle ? cap : maximumHeight)
    if circle {
      let d = min(max(width, height), cap)
      width = d
      height = d
    }
    left = min(max(left.rounded(), Double(region.x)), Double(region.x + region.width) - width)
    top = min(max(top.rounded(), Double(region.y)), Double(region.y + region.height) - height)
  }

  // MARK: setters

  /// Moves the box: its left edge to `value`, size kept.
  public mutating func setLeft(_ value: Double) {
    left = value
    clamp()
  }

  /// Moves the box: its top edge to `value`, size kept.
  public mutating func setTop(_ value: Double) {
    top = value
    clamp()
  }

  /// Sets the width, the right edge moving; while linked, the height too.
  public mutating func setWidth(_ value: Double) {
    width = value
    if circle { height = value }
    clamp()
  }

  /// Sets the height, the bottom edge moving; while linked, the width too.
  public mutating func setHeight(_ value: Double) {
    height = value
    if circle { width = value }
    clamp()
  }

  /// Links width and height into the larger of the two, or unlinks them keeping their values.
  public mutating func toggleCircle() {
    circle.toggle()
    clamp()
  }

  /// Puts one edge at `value` (panel x for left and right, y for top and bottom); the opposite edge stays, and the box
  /// keeps at least `minimumSize`. While linked, the other axis takes the same size and keeps its middle.
  public mutating func setEdge(_ edge: HoleEdge, at value: Double) {
    let x = value.rounded()
    let cx = left + width / 2
    let cy = top + height / 2
    switch edge {
    case .left:
      let new = max(Self.minimumSize, right - x)
      let anchor = right
      width = new
      left = anchor - new
      if circle {
        height = new
        top = (cy - new / 2).rounded()
      }
    case .right:
      width = max(Self.minimumSize, x - left)
      if circle {
        height = width
        top = (cy - width / 2).rounded()
      }
    case .top:
      let new = max(Self.minimumSize, bottom - x)
      let anchor = bottom
      height = new
      top = anchor - new
      if circle {
        width = new
        left = (cx - new / 2).rounded()
      }
    case .bottom:
      height = max(Self.minimumSize, x - top)
      if circle {
        width = height
        left = (cx - height / 2).rounded()
      }
    }
    clamp()
  }

  // MARK: start

  /// The hole NotchFit starts from when no seed exists: a circle on the centre line, 8 px below the top edge, as tall
  /// as the reported depth less 16 px (2 px at least), kept within the limits. `reportedDepth` is the reported
  /// cut-out's depth in panel px.
  public static func start(
    panelWidth: Int, panelHeight: Int, reportedDepth: Double, within region: PixelRect? = nil
  ) -> HoleFit {
    let d = max(2, (reportedDepth - 16).rounded())
    return HoleFit(
      panelWidth: panelWidth, panelHeight: panelHeight, left: (Double(panelWidth) / 2 - d / 2).rounded(), top: 8,
      width: d, height: d, within: region)
  }

  /// The hole an existing hole seed describes: the contour's bounds as the box, rounded to whole pixels. Nil when the
  /// seed is not a hole, the box does not fit the limits, or some vertex lies more than 1 px from the circle or
  /// stadium the box describes.
  public static func start(from seed: Profile, within region: PixelRect? = nil) -> HoleFit? {
    guard seed.resolvedCutout.kind == .hole, !seed.contour.isEmpty else { return nil }
    let xs = seed.contour.map(\.x)
    let ys = seed.contour.map(\.y)
    let box = (
      left: xs.min()!.rounded(), top: ys.min()!.rounded(), width: xs.max()!.rounded() - xs.min()!.rounded(),
      height: ys.max()!.rounded() - ys.min()!.rounded()
    )
    let fit = HoleFit(
      panelWidth: seed.key.panelWidth, panelHeight: seed.key.panelHeight, left: box.left, top: box.top,
      width: box.width, height: box.height, within: region)
    guard fit.left == box.left, fit.top == box.top, fit.width == box.width, fit.height == box.height else {
      return nil
    }
    let model = fit.model
    guard seed.polygon.allSatisfy({ abs(model.distance(to: $0)) <= 1 }) else { return nil }
    return fit
  }

  // MARK: pixels

  /// Whether the pixel (`column`, `row`) is inside when its centre is.
  public func containsPixel(column: Int, row: Int) -> Bool {
    model.contains(Point(x: Double(column) + 0.5, y: Double(row) + 0.5))
  }

  /// The pixels outside the hole with a 4-neighbour inside it: the ring one pixel out from the edge.
  public var outerRing: Set<PanelPixel> {
    let model = model
    func inside(_ column: Int, _ row: Int) -> Bool {
      model.contains(Point(x: Double(column) + 0.5, y: Double(row) + 0.5))
    }
    var ring = Set<PanelPixel>()
    let box = model.bounds
    for row in max(0, Int(box.minY.rounded(.down)) - 1)...min(panelHeight - 1, Int(box.maxY.rounded(.up)) + 1) {
      for column in max(0, Int(box.minX.rounded(.down)) - 1)...min(panelWidth - 1, Int(box.maxX.rounded(.up)) + 1) {
        guard !inside(column, row) else { continue }
        if inside(column - 1, row) || inside(column + 1, row) || inside(column, row - 1) || inside(column, row + 1) {
          ring.insert(PanelPixel(column: column, row: row))
        }
      }
    }
    return ring
  }

  /// The dots, ordered clockwise along the outline from its start (the top of a circle): every pixel of the ring.
  public var dots: [PanelPixel] {
    let path = outline(step: 0.25)
    guard path.count > 1 else { return [] }
    return orderedRing(outerRing, along: path)
  }

  // MARK: pointer

  /// The target a pointer at `point` would set in `stage`, or nil where no zone of that stage lies. `place`: the box
  /// moves when the pointer is within `zoneReach` of the hole. `size`: the nearest edge within `zoneReach`.
  public func target(at point: Point<PanelPixels>, stage: Stage) -> HoleTarget? {
    switch stage {
    case .place:
      return model.distance(to: point) <= zoneReach ? .move : nil
    case .size:
      func reach(_ dx: Double, _ dy: Double) -> Double { (dx * dx + dy * dy).squareRoot() }
      let alongY = min(max(point.y, top), bottom)
      let alongX = min(max(point.x, left), right)
      let candidates: [(HoleEdge, Double)] = [
        (.left, reach(point.x - left, point.y - alongY)), (.right, reach(point.x - right, point.y - alongY)),
        (.top, reach(point.x - alongX, point.y - top)), (.bottom, reach(point.x - alongX, point.y - bottom)),
      ]
      let nearest = candidates.min { $0.1 < $1.1 }!
      return nearest.1 <= zoneReach ? .edge(nearest.0) : nil
    default:
      return nil
    }
  }

  /// This fit with the pointer's pixel applied to `target`: the pixel under the pointer becomes the dot, so an edge is
  /// the pixel's inner side. Moving puts the box's middle under the pointer.
  public func settingTarget(_ target: HoleTarget, at point: Point<PanelPixels>) -> HoleFit {
    var out = self
    let column = Double(Int(point.x.rounded(.down)))
    let row = Double(Int(point.y.rounded(.down)))
    switch target {
    case .move:
      out.setLeft(point.x - width / 2)
      out.setTop(point.y - height / 2)
    case .edge(.left): out.setEdge(.left, at: column + 1)
    case .edge(.right): out.setEdge(.right, at: column)
    case .edge(.top): out.setEdge(.top, at: row + 1)
    case .edge(.bottom): out.setEdge(.bottom, at: row)
    }
    return out
  }

  /// The gold mark for `target`: the middle of the edge it moves, or, moving the box, the lower right of the outline at
  /// 45°. The direction points out of the hole.
  public func marks(for target: HoleTarget) -> [TargetMark] {
    let c = centre
    switch target {
    case .edge(.left): return [TargetMark(point: Point(x: left, y: c.y), outward: Vector(dx: -1, dy: 0))]
    case .edge(.right): return [TargetMark(point: Point(x: right, y: c.y), outward: Vector(dx: 1, dy: 0))]
    case .edge(.top): return [TargetMark(point: Point(x: c.x, y: top), outward: Vector(dx: 0, dy: -1))]
    case .edge(.bottom): return [TargetMark(point: Point(x: c.x, y: bottom), outward: Vector(dx: 0, dy: 1))]
    case .move:
      let r = min(width, height) / 2
      let k = 0.5.squareRoot()
      // the semicircle at the lower right: about the centre of a circle, else about the stadium's far end
      let end = Point<PanelPixels>(
        x: width > height ? right - r : c.x, y: height > width ? bottom - r : c.y)
      return [TargetMark(point: Point(x: end.x + r * k, y: end.y + r * k), outward: Vector(dx: k, dy: k))]
    }
  }

  // MARK: picture

  /// RGBA bytes, row-major, for the panel pixels in `window`: the apron in black `apronDistance` px round the hole,
  /// slack grey inside it, and the dots in gold unless `dotsVisible` is false. Pixels beyond the apron are clear.
  public func raster(window: PixelRect, apronDistance: Double, dotsVisible: Bool = true) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: window.width * window.height * 4)
    let model = model
    func put(_ column: Int, _ row: Int, _ colour: [UInt8]) {
      let c = column - window.x
      let r = row - window.y
      guard c >= 0, c < window.width, r >= 0, r < window.height else { return }
      let i = (r * window.width + c) * 4
      out.replaceSubrange(i..<i + 4, with: colour)
    }
    for r in 0..<window.height {
      for c in 0..<window.width {
        let d = model.distance(to: Point(x: Double(window.x + c) + 0.5, y: Double(window.y + r) + 0.5))
        if d <= 0 {
          put(window.x + c, window.y + r, FitColour.slack)
        } else if d <= apronDistance {
          put(window.x + c, window.y + r, FitColour.apron)
        }
      }
    }
    if dotsVisible { for d in dots { put(d.column, d.row, FitColour.dot) } }
    return out
  }
}
