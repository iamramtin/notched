// PanelCornerFit: a hand fit of the panel's four outer corners. Each corner is one circular arc whose radius a person
// sets in whole pixels against the bezel, or is skipped. The model is the simplest that gives the outline a profile's
// corner needs: radius only, so an arc has no squareness and no separate x and y radii. A skipped corner is written as
// `{"measured": false}`: nothing is guessed for it.
import Foundation
import NotchedCore

/// The corners of a panel, each a circle of a whole-pixel radius or skipped.
public struct PanelCornerFit: Equatable, Sendable {
  public let panelWidth: Int
  public let panelHeight: Int
  /// The radius of each corner that is set, px. A corner absent here is skipped.
  public private(set) var radii: [PanelCornerName: Double]

  /// Where a skipped corner's radius starts on its first grow key: a start to move from, not a claim about any panel.
  public static let startRadius = 16.0
  /// The largest radius: far larger than any panel's real corner, and small enough that two corners never meet.
  public static let maximumRadius = 200.0
  /// The longest gap between two outline vertices, px. The schema's limit is 0.25.
  public static let spacing = 0.2

  public init(panelWidth: Int, panelHeight: Int, radii: [PanelCornerName: Double] = [:]) {
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    self.radii = [:]
    for (name, radius) in radii { setRadius(radius, of: name) }
  }

  /// The radius of `corner`, or nil when it is skipped.
  public func radius(of corner: PanelCornerName) -> Double? { radii[corner] }

  /// Whether any corner is set.
  public var anySet: Bool { !radii.isEmpty }

  /// Sets `corner`'s radius to `value`, rounded to a whole pixel and kept within `1...maximumRadius`. A value under
  /// 1 px skips the corner.
  public mutating func setRadius(_ value: Double, of corner: PanelCornerName) {
    let r = value.rounded()
    if r < 1 {
      radii[corner] = nil
    } else {
      radii[corner] = min(r, min(Self.maximumRadius, Double(min(panelWidth, panelHeight)) / 2))
    }
  }

  /// Moves `corner`'s radius by `delta`; a skipped corner that grows starts at `startRadius`, and one that shrinks
  /// stays skipped.
  public mutating func adjust(_ corner: PanelCornerName, by delta: Double) {
    guard let current = radii[corner] else {
      if delta > 0 { setRadius(Self.startRadius, of: corner) }
      return
    }
    setRadius(current + delta, of: corner)
  }

  /// Skips `corner`.
  public mutating func skip(_ corner: PanelCornerName) { radii[corner] = nil }

  // MARK: outline

  /// The outline of `corner` in panel pixels, in clockwise order from one panel edge to the other, spaced at most
  /// `spacing` apart; nil when the corner is skipped.
  public func outline(of corner: PanelCornerName) -> [Point<PanelPixels>]? {
    guard let r = radii[corner] else { return nil }
    let w = Double(panelWidth)
    let h = Double(panelHeight)
    // the top-left arc, from the left edge (0, r) to the top edge (r, 0), about the centre (r, r)
    let n = max(1, Int((Double.pi * r / 2 / Self.spacing).rounded(.up)))
    let arc = (0...n).map { i -> Point<PanelPixels> in
      let t = Double.pi / 2 * Double(i) / Double(n)
      return Point(x: r - r * cos(t), y: r - r * sin(t))
    }
    switch corner {
    case .topLeft: return arc
    case .topRight: return arc.reversed().map { Point(x: w - $0.x, y: $0.y) }
    case .bottomRight: return arc.map { Point(x: w - $0.x, y: h - $0.y) }
    case .bottomLeft: return arc.reversed().map { Point(x: $0.x, y: h - $0.y) }
    }
  }

  /// The corners as a profile states them, or nil when no corner is set: a set corner is a measured corner of method
  /// `hand-fit` and status `seed` with its outline at thousandths, a skipped one is not measured.
  public var corners: PanelCorners? {
    guard anySet else { return nil }
    func state(_ name: PanelCornerName) -> PanelCorner {
      guard let outline = outline(of: name) else { return .notMeasured }
      return .measured(
        MeasuredCorner(
          outline: outline.map { ContourVertex(x: thousandths($0.x), y: thousandths($0.y), sigma: nil) },
          method: .handFit, status: .seed))
    }
    return PanelCorners(
      topLeft: state(.topLeft), topRight: state(.topRight), bottomRight: state(.bottomRight),
      bottomLeft: state(.bottomLeft))
  }

  // MARK: dots

  /// Whether the pixel at (`column`, `row`) is cut off by the arc of `corner`: inside the corner's square and with its
  /// centre outside the circle.
  private func isCut(_ corner: PanelCornerName, column: Int, row: Int) -> Bool {
    guard let r = radii[corner], column >= 0, column < panelWidth, row >= 0, row < panelHeight else { return false }
    // fold the corner onto the top-left
    let x: Double
    let y: Double
    switch corner {
    case .topLeft:
      x = Double(column) + 0.5
      y = Double(row) + 0.5
    case .topRight:
      x = Double(panelWidth - column) - 0.5
      y = Double(row) + 0.5
    case .bottomRight:
      x = Double(panelWidth - column) - 0.5
      y = Double(panelHeight - row) - 0.5
    case .bottomLeft:
      x = Double(column) + 0.5
      y = Double(panelHeight - row) - 0.5
    }
    guard x < r, y < r else { return false }
    return (x - r) * (x - r) + (y - r) * (y - r) > r * r
  }

  /// The dots of `corner`: every visible pixel in the corner's square with a 4-neighbour that the arc cuts off, as the
  /// dots of a notch are the pixels just outside its edge. Row-major; empty when the corner is skipped.
  public func dots(of corner: PanelCornerName) -> [PanelPixel] {
    guard let r = radii[corner] else { return [] }
    let size = Int(r.rounded(.up))
    let columns = corner == .topLeft || corner == .bottomLeft ? 0..<size : (panelWidth - size)..<panelWidth
    let rows = corner == .topLeft || corner == .topRight ? 0..<size : (panelHeight - size)..<panelHeight
    var out: [PanelPixel] = []
    for row in rows {
      for column in columns where !isCut(corner, column: column, row: row) {
        let near =
          isCut(corner, column: column - 1, row: row) || isCut(corner, column: column + 1, row: row)
          || isCut(corner, column: column, row: row - 1) || isCut(corner, column: column, row: row + 1)
        if near { out.append(PanelPixel(column: column, row: row)) }
      }
    }
    return out
  }

  /// The dots of every set corner.
  public var allDots: [PanelCornerName: [PanelPixel]] {
    var out: [PanelCornerName: [PanelPixel]] = [:]
    for name in PanelCornerName.allCases where radii[name] != nil { out[name] = dots(of: name) }
    return out
  }

  // MARK: start

  /// The corners a seed states, as far as this model draws them: a measured corner whose outline is the arc of a
  /// whole-pixel radius, vertex for vertex, comes back with that radius; any other corner starts skipped.
  public static func start(from seed: Profile) -> PanelCornerFit {
    var fit = PanelCornerFit(panelWidth: seed.key.panelWidth, panelHeight: seed.key.panelHeight)
    guard let stated = seed.corners else { return fit }
    for name in PanelCornerName.allCases {
      guard let measured = stated[name].measuredCorner, !measured.outline.isEmpty else { continue }
      let xs = measured.outline.map(\.x)
      let ys = measured.outline.map(\.y)
      let w = Double(seed.key.panelWidth)
      let h = Double(seed.key.panelHeight)
      // the radius is how far the arc reaches in from the panel's edges
      let reachX = name == .topLeft || name == .bottomLeft ? xs.max()! : w - xs.min()!
      let reachY = name == .topLeft || name == .topRight ? ys.max()! : h - ys.min()!
      guard abs(reachX - reachY) < 0.002, abs(reachX - reachX.rounded()) < 0.002 else { continue }
      var candidate = fit
      candidate.setRadius(reachX, of: name)
      guard let drawn = candidate.outline(of: name), drawn.count == measured.outline.count,
        zip(drawn, measured.outline).allSatisfy({
          abs(thousandths($0.x) - $1.x) < 1e-9 && abs(thousandths($0.y) - $1.y) < 1e-9
        })
      else { continue }
      fit = candidate
    }
    return fit
  }
}

extension PanelCornerName {
  /// The corner's name for a person: `top left`.
  public var spoken: String {
    switch self {
    case .topLeft: "top left"
    case .topRight: "top right"
    case .bottomRight: "bottom right"
    case .bottomLeft: "bottom left"
    }
  }

  /// Two letters for a chip: `TL`.
  public var abbreviation: String {
    switch self {
    case .topLeft: "TL"
    case .topRight: "TR"
    case .bottomRight: "BR"
    case .bottomLeft: "BL"
    }
  }

  /// The corner after this one, in the order the stages take them, or nil after the last.
  public var next: PanelCornerName? {
    let all = PanelCornerName.allCases
    return all.firstIndex(of: self).flatMap { $0 + 1 < all.count ? all[$0 + 1] : nil }
  }

  /// The corner before this one, or nil before the first.
  public var previous: PanelCornerName? {
    let all = PanelCornerName.allCases
    return all.firstIndex(of: self).flatMap { $0 > 0 ? all[$0 - 1] : nil }
  }
}

// MARK: picture

extension PanelCornerFit {
  /// The picture of `corner`'s dots: RGBA bytes, row-major, premultiplied, over the square of panel pixels `window`
  /// that holds them; nil when the corner is skipped. The active corner's dots are the fit's dot colour; the others are
  /// dimmed. `dotsVisible` false leaves the picture clear, for the blink.
  public func picture(
    of corner: PanelCornerName, active: Bool, dotsVisible: Bool = true
  ) -> (window: PixelRect, rgba: [UInt8])? {
    guard let r = radii[corner] else { return nil }
    let size = Int(r.rounded(.up))
    let window = PixelRect(
      x: corner == .topLeft || corner == .bottomLeft ? 0 : panelWidth - size,
      y: corner == .topLeft || corner == .topRight ? 0 : panelHeight - size, width: size, height: size)
    var rgba = [UInt8](repeating: 0, count: size * size * 4)
    guard dotsVisible else { return (window, rgba) }
    let alpha = active ? 255 : 110
    for d in dots(of: corner) {
      let i = ((d.row - window.y) * size + (d.column - window.x)) * 4
      for c in 0..<3 { rgba[i + c] = UInt8((Int(FitColour.dot[c]) * alpha + 127) / 255) }
      rgba[i + 3] = UInt8(alpha)
    }
    return (window, rgba)
  }
}
