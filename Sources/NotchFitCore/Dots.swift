// The outline's dots: panel pixels just outside the fitted edge, every other one along it.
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
  /// The pixels outside the cut-out with a 4-neighbour inside it: the ring one pixel out from the edge. Not mirrored
  /// down to every other pixel; see `dots`.
  public var outerRing: Set<PanelPixel> {
    let shape = shape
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

  /// The dots, ordered clockwise along the outline from the top of the right side: every other pixel of the ring.
  ///
  /// The right half is ordered by where each pixel's centre projects on the outline and every second pixel kept,
  /// starting with the first; the left half is its mirror image, so the set is symmetric about the centre line for any
  /// parity. Pixels on the panel's edge rows are kept as they fall; a pixel above the panel does not exist.
  public var dots: [PanelPixel] {
    let path = shape.rightHalfPath
    let ring = outerRing.filter { Double($0.column) + 0.5 >= centre }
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
    let ordered = ring.map { (pixel: $0, at: position($0)) }.sorted {
      ($0.at, $0.pixel.row, $0.pixel.column) < ($1.at, $1.pixel.row, $1.pixel.column)
    }.map(\.pixel)
    let right = ordered.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
    var left: [PanelPixel] = []
    for p in right.reversed() {
      let mirror = PanelPixel(column: panelWidth - 1 - p.column, row: p.row)
      if mirror != p { left.append(mirror) }
    }
    return right + left
  }
}
