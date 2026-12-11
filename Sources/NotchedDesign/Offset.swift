// Offsets, rings, and smooth unions of a cut-out. Offsets have two independent implementations: the polygon offset
// (PolygonOffset.swift) and the iso-contour of the exact signed distance field (Field.swift). Both work on the
// contour's region, continued above the panel, and clip the result to the panel.
import Foundation
import NotchedCore

public enum OffsetMethod: String, Sendable, CaseIterable {
  /// The polygon offset by winding numbers, arcs flattened to a tolerance.
  case polygon
  /// The iso-contour of the signed distance field, by marching squares.
  case distanceField = "distance-field"
}

/// The cut-out grown (positive distance) or shrunk (negative), clipped to the panel.
public struct OffsetShape: Sendable {
  public let distance: Double
  public let method: OffsetMethod
  /// Closed loops, region on the left: outer loops have positive area.
  public let loops: [Loop<PanelPixels>]
  /// The largest |signed distance to the cut-out − distance| over the result's vertices and edge midpoints off the
  /// panel's border: how far the result departs from the exact offset.
  public let maxDeviation: Double
  public let status: ProfileStatus
  public let derivation: Derivation
  public var path: DesignPath<PanelPixels> { DesignPath(loops: loops) }
}

/// The band between two offsets.
public struct RingShape: Sendable {
  public let inner: Double
  public let outer: Double
  /// The outer offset's loops, then the inner offset's loops reversed: fill with the nonzero rule.
  public let loops: [Loop<PanelPixels>]
  public let maxDeviation: Double
  public let status: ProfileStatus
  public let derivation: Derivation
  public var path: DesignPath<PanelPixels> { DesignPath(loops: loops) }
}

/// A shape made from the cut-out's field: a smooth union, or any other combination.
public struct FieldShape: Sendable {
  public let loops: [Loop<PanelPixels>]
  /// The iso-contour's estimate of its departure from the field's zero set.
  public let maxDeviation: Double
  public let status: ProfileStatus
  public let derivation: Derivation
  public var path: DesignPath<PanelPixels> { DesignPath(loops: loops) }
}

/// Throws `usage` for a distance that is not finite or whose inner offset would leave the region's `extensionHeight`
/// extension above the panel.
func requireOffsets(_ distances: [Double], within extensionHeight: Double) throws {
  for d in distances where !(d.isFinite && d > -(extensionHeight - 1)) {
    throw NotchedError(
      .usage, "offset \(d) px: inner offsets must stay within the region's \(extensionHeight) px extension")
  }
}

/// The polygon offset of `region` by `distance` px, each loop clipped to `panel`, empty loops dropped. The one
/// implementation behind every polygon offset: a contour's and a top-edge rectangle's.
func polygonOffsetLoops(
  region: Loop<PanelPixels>, panel: Rect<PanelPixels>, distance: Double, tolerance: Double
) throws -> [Loop<PanelPixels>] {
  try polygonOffset([region], by: distance, arcTolerance: tolerance).map { clip($0, to: panel) }.filter {
    !$0.isEmpty
  }
}

extension NotchContour {
  /// The cut-out's region (continued above the panel) as an exact signed distance field.
  public var field: any ShapeField { PolygonShape(loops: [region], name: "cut-out") }

  /// Throws `usage` for an inward offset of a contour that is closed (a hole) at or past its inscribed radius, where
  /// the offset contour would vanish or turn inside out.
  func requireInteriorOffsets(_ distances: [Double]) throws {
    guard isClosedRegion, let deepest = distances.min(), deepest < 0 else { return }
    let radius = inscribedRadius
    guard -deepest < radius else {
      throw NotchedError(
        .usage,
        "offset \(deepest) px: cut-out \(profile.id) has an inscribed radius of \(String(format: "%.3f", radius)) px; "
          + "an inward offset must stay under it")
    }
  }

  /// The radius of the largest circle inside a closed contour, px: the deepest point of the signed distance field,
  /// found on a coarse grid of the region's bounds and refined by a shrinking pattern search from the best cells.
  /// Never above the true radius.
  var inscribedRadius: Double {
    let bounds = regionBounds
    let n = 64
    var cells: [(depth: Double, x: Double, y: Double)] = []
    for j in 0...n {
      for i in 0...n {
        let x = bounds.minX + bounds.width * Double(i) / Double(n)
        let y = bounds.minY + bounds.height * Double(j) / Double(n)
        cells.append((-boundary.signedDistance(x, y).distance, x, y))
      }
    }
    cells.sort { ($0.depth, $0.x, $0.y) > ($1.depth, $1.x, $1.y) }
    var best = 0.0
    for start in cells.prefix(8) {
      var (x, y, depth) = (start.x, start.y, start.depth)
      var step = max(bounds.width, bounds.height) / Double(n)
      while step > 1e-9 {
        var moved = false
        for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
          let d = -boundary.signedDistance(x + dx * step, y + dy * step).distance
          if d > depth {
            (x, y, depth) = (x + dx * step, y + dy * step, d)
            moved = true
            break
          }
        }
        if !moved { step /= 2 }
      }
      best = max(best, depth)
    }
    return best
  }

  /// The cut-out offset by `distance` px.
  /// - Parameters:
  ///   - tolerance: for the polygon method, the largest gap between a flattened arc and the true arc, px.
  ///   - spacing: for the distance-field method, the grid spacing, px.
  public func offset(
    _ distance: Double, method: OffsetMethod = .polygon, tolerance: Double = 0.001, spacing: Double = 0.25
  ) throws -> OffsetShape {
    try offsets([distance], method: method, tolerance: tolerance, spacing: spacing)[0]
  }

  /// Several offsets; the distance-field method samples the field once for all of them.
  public func offsets(
    _ distances: [Double], method: OffsetMethod = .polygon, tolerance: Double = 0.001, spacing: Double = 0.25
  ) throws -> [OffsetShape] {
    guard tolerance > 0, spacing > 0 else { throw NotchedError(.usage, "tolerance and spacing must be positive") }
    try requireInteriorOffsets(distances)
    try requireOffsets(distances, within: extensionHeight)
    switch method {
    case .polygon:
      return try distances.map { d in
        let loops = try polygonOffsetLoops(region: region, panel: panel, distance: d, tolerance: tolerance)
        return OffsetShape(
          distance: d, method: .polygon, loops: loops, maxDeviation: offsetDeviation(loops, d), status: status,
          derivation: derivation("offset-polygon/1", ["distance": .number(d), "tolerance": .number(tolerance)]))
      }
    case .distanceField:
      guard let reach = distances.map({ max(0, $0) }).max() else { return [] }
      // the grid stops a few cells past the panel, so the cut it makes there is clipped away
      let grid = Grid(covering: panelWindow(expand(regionBounds, by: reach + spacing), spacing), spacing: spacing)
      var signed = [Double](repeating: 0, count: grid.nx * grid.ny)
      for j in 0..<grid.ny {
        for i in 0..<grid.nx { signed[j * grid.nx + i] = boundary.signedDistance(grid.x(i), grid.y(j)).distance }
      }
      return distances.map { d in
        let f: (Double, Double) -> Double = { x, y in self.boundary.signedDistance(x, y).distance - d }
        let iso = marchingSquares(
          f, gradient: { x, y in gradient(f, x, y) }, grid: grid, values: signed.map { $0 - d })
        let loops = iso.loops.map { clip($0, to: panel) }.filter { !$0.isEmpty }
        return OffsetShape(
          distance: d, method: .distanceField, loops: loops, maxDeviation: offsetDeviation(loops, d),
          status: status,
          derivation: derivation("offset-distance-field/1", ["distance": .number(d), "spacing": .number(spacing)]))
      }
    }
  }

  /// The band between the offsets `inner` and `outer` (inner < outer), such as a stroke around the cut-out.
  public func ring(
    inner: Double, outer: Double, method: OffsetMethod = .polygon, tolerance: Double = 0.001, spacing: Double = 0.25
  ) throws -> RingShape {
    guard inner < outer else { throw NotchedError(.usage, "a ring needs inner < outer") }
    let shapes = try offsets([outer, inner], method: method, tolerance: tolerance, spacing: spacing)
    return RingShape(
      inner: inner, outer: outer, loops: shapes[0].loops + shapes[1].loops.map { Array($0.reversed()) },
      maxDeviation: max(shapes[0].maxDeviation, shapes[1].maxDeviation), status: status,
      derivation: derivation(
        "ring/1",
        [
          "inner": .number(inner), "outer": .number(outer), "method": .string(method.rawValue),
          "tolerance": .number(tolerance), "spacing": .number(spacing),
        ]))
  }

  /// The cut-out joined to `shape`, the seam blended by the polynomial smooth minimum of radius `radius` px, grown by
  /// `offset`, and clipped to the panel.
  public func smoothUnion(
    with shape: any ShapeField, radius: Double, offset: Double = 0, spacing: Double = 0.25
  ) throws -> FieldShape {
    let iso = try panelContour(Grown(SmoothUnion(field, shape, radius: radius), by: offset), spacing: spacing)
    return FieldShape(
      loops: iso.loops, maxDeviation: iso.maxDeviation, status: status,
      derivation: derivation(
        "smooth-union/1",
        ["shape": shape.json, "radius": .number(radius), "offset": .number(offset), "spacing": .number(spacing)]))
  }

  /// `r` cut to the panel widened by four grid spacings.
  func panelWindow(_ r: Rect<PanelPixels>, _ spacing: Double) -> Rect<PanelPixels> {
    let p = expand(panel, by: 4 * spacing)
    let x0 = max(r.minX, p.minX)
    let y0 = max(r.minY, p.minY)
    return Rect(x: x0, y: y0, width: max(0, min(r.maxX, p.maxX) - x0), height: max(0, min(r.maxY, p.maxY) - y0))
  }

  /// The zero set of `field` within the panel: contoured a few cells past the panel's edge, then clipped to it, so
  /// shapes meeting the edge at a shallow angle keep their thin wedges.
  func panelContour(_ field: any ShapeField, spacing: Double) throws -> IsoContour {
    guard spacing > 0 else { throw NotchedError(.usage, "spacing must be positive") }
    let window = panelWindow(field.bounds, spacing)
    guard window.width * window.height / (spacing * spacing) < 5e7 else {
      throw NotchedError(.usage, "the shape is too large to sample at \(spacing) px")
    }
    let grid = Grid(covering: window, spacing: spacing)
    var values = [Double](repeating: 0, count: grid.nx * grid.ny)
    for j in 0..<grid.ny {
      for i in 0..<grid.nx { values[j * grid.nx + i] = field.value(grid.x(i), grid.y(j)) }
    }
    let iso = marchingSquares(field.value, gradient: { field.gradient($0, $1) }, grid: grid, values: values)
    let loops = iso.loops.map { clip($0, to: panel) }.filter { !$0.isEmpty }
    // the deviation estimate, over what survives the clip
    var worst = 0.0
    for loop in loops {
      for k in loop.indices {
        let a = loop[k]
        let b = loop[(k + 1) % loop.count]
        let mx = (a.x + b.x) / 2
        let my = (a.y + b.y) / 2
        guard !onBorder(Point<PanelPixels>(x: mx, y: my), panel, tolerance: 1e-7) else { continue }
        let g = field.gradient(mx, my)
        worst = max(worst, abs(field.value(mx, my)) / max(hypot(g.0, g.1), 1e-6))
      }
    }
    return IsoContour(loops: loops, maxDeviation: worst)
  }

  var regionBounds: Rect<PanelPixels> {
    let xs = region.map(\.x)
    let ys = region.map(\.y)
    return Rect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
  }

  /// The largest |signed distance − d| at the loops' vertices and edge midpoints, leaving out the panel's border.
  func offsetDeviation(_ loops: [Loop<PanelPixels>], _ d: Double) -> Double {
    var worst = 0.0
    for loop in loops {
      for k in loop.indices {
        let a = loop[k]
        let b = loop[(k + 1) % loop.count]
        let m = Point<PanelPixels>(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        for p in [a, m] where !onBorder(p, panel, tolerance: 1e-7) {
          worst = max(worst, abs(boundary.signedDistance(p.x, p.y).distance - d))
        }
      }
    }
    return worst
  }
}
