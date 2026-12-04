// The outline's dots: every panel pixel just outside the fitted edge.
import Foundation
import NotchedCore

/// One panel pixel.
public struct PanelPixel: Hashable, Sendable {
  public var column: Int
  public var row: Int
  public init(column: Int, row: Int) {
    self.column = column
    self.row = row
  }
}

extension HandFit {
  /// The pixels outside the cut-out with a 4-neighbour inside it: the ring one pixel out from the edge.
  public var outerRing: Set<PanelPixel> {
    let shape = shape
    guard shape.isMirrored else { return apartRing(shape) }
    var ring = Set<PanelPixel>()
    let first = Int((centre - 0.5).rounded(.up)) - 1
    let last = Int((right + shoulder).rounded(.up)) + 1
    let bottom = Int(depth.rounded(.up)) + 1
    for row in 0...min(bottom, panelHeight - 1) {
      for column in max(0, first)...min(last, panelWidth - 1) {
        guard !shape.containsPixel(column: column, row: row) else { continue }
        let near =
          shape.containsPixel(column: column - 1, row: row) || shape.containsPixel(column: column + 1, row: row)
          || shape.containsPixel(column: column, row: row - 1) || shape.containsPixel(column: column, row: row + 1)
        if near {
          ring.insert(PanelPixel(column: column, row: row))
          ring.insert(PanelPixel(column: panelWidth - 1 - column, row: row))
        }
      }
    }
    return ring
  }

  /// The dots, ordered clockwise along the outline from the top of the right side: every pixel of the ring.
  ///
  /// The right half is ordered by where each pixel's centre projects on the outline; the left half is its mirror image.
  /// A pixel above the panel does not exist, so the ring starts at row 0.
  public var dots: [PanelPixel] {
    guard shape.isMirrored else { return apartDots(shape) }
    let path = shape.rightHalfPath
    let ring = outerRing.filter { Double($0.column) + 0.5 >= centre }
    let ordered = orderedRing(ring, along: path)
    let right = ordered
    var left: [PanelPixel] = []
    for p in right.reversed() {
      let mirror = PanelPixel(column: panelWidth - 1 - p.column, row: p.row)
      if mirror != p { left.append(mirror) }
    }
    return right + left
  }
}

extension HandFit {
  /// The ring of a notch whose sides differ: no mirror image to lean on, so every column is tested.
  private func apartRing(_ shape: NotchShape) -> Set<PanelPixel> {
    let first = max(0, Int((shape.left - shape.leftSide.shoulder).rounded(.down)) - 1)
    let last = min(panelWidth - 1, Int((shape.right + shape.shoulder).rounded(.up)) + 1)
    let bottom = min(Int(depth.rounded(.up)) + 1, panelHeight - 1)
    return ring(columns: first...last, rows: 0...bottom) { shape.containsPixel(column: $0, row: $1) }
  }

  /// The dots of a notch whose sides differ, clockwise from the top of the right side. Each pixel is ordered by where
  /// its centre projects on the whole outline. The outline starts at the left end of the top edge, which has no dots
  /// (no pixel lies above the panel), so the ring still begins with the right side's top and ends with the left's.
  private func apartDots(_ shape: NotchShape) -> [PanelPixel] {
    orderedRing(outerRing, along: shape.contour(step: 0.25))
  }
}

/// `ring` ordered by the arc length at the point of `path` nearest each pixel's centre; ties by row, then column.
func orderedRing(_ ring: Set<PanelPixel>, along path: [Point<PanelPixels>]) -> [PanelPixel] {
  var arc = [Double](repeating: 0, count: path.count)
  for i in 1..<path.count { arc[i] = arc[i - 1] + path[i].distance(to: path[i - 1]) }
  func position(_ p: PanelPixel) -> Double {
    let c = Point<PanelPixels>(x: Double(p.column) + 0.5, y: Double(p.row) + 0.5)
    var best = 0
    var bestDistance = Double.infinity
    for (i, q) in path.enumerated() {
      let d = (q.x - c.x) * (q.x - c.x) + (q.y - c.y) * (q.y - c.y)
      if d < bestDistance {
        bestDistance = d
        best = i
      }
    }
    return arc[best]
  }
  return ring.map { (pixel: $0, at: position($0)) }.sorted {
    ($0.at, $0.pixel.row, $0.pixel.column) < ($1.at, $1.pixel.row, $1.pixel.column)
  }.map(\.pixel)
}

/// The pixels in `columns` and `rows` that are outside a region and have a 4-neighbour inside it, where `inside`
/// tells whether a pixel (column, row) is inside.
func ring(columns: ClosedRange<Int>, rows: ClosedRange<Int>, inside: (Int, Int) -> Bool) -> Set<PanelPixel> {
  var ring = Set<PanelPixel>()
  for row in rows {
    for column in columns {
      guard !inside(column, row) else { continue }
      if inside(column - 1, row) || inside(column + 1, row) || inside(column, row - 1) || inside(column, row + 1) {
        ring.insert(PanelPixel(column: column, row: row))
      }
    }
  }
  return ring
}
