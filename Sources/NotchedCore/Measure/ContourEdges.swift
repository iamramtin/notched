// Edge integration along the contour normal. A start contour is resampled into stations; at each station a short
// line runs along the outward normal from inside the shape (occluded, dark) to outside (visible, bright). The
// visible fraction, normalised by the line's own dark and bright ends, is integrated along the line: for a step edge
// under any symmetric blur the integral equals the distance from the line's outer end to the edge, so the edge is
// placed to a fraction of a pixel. Unlike integration per row, the line crosses the edge squarely at every point of
// a corner.
import Foundation

/// A field to measure in: the brightness at a panel position, where the shape hides the light.
public typealias PanelField = @Sendable (Point<PanelPixels>) -> Double

public struct EdgeOptions: Equatable, Sendable {
  /// Half-length of each normal line, in panel pixels.
  public var reach: Double = 6
  /// Samples per panel pixel along a line.
  public var samplesPerPixel: Int = 8
  /// Station spacing along the contour, in panel pixels.
  public var spacing: Double = 0.2
  /// Lateral offsets of the parallel lines averaged at each station, in panel pixels along the tangent.
  public var lateral: [Double] = [-0.3, 0, 0.3]
  /// Panel pixels at each line end whose mean sets its dark and bright levels.
  public var endLength: Double = 1.5
  /// Smallest bright-minus-dark difference accepted, in field units.
  public var minimumContrast: Double = 0.05
  /// Passes: each after the first re-centres its lines on the previous result.
  public var passes: Int = 2
  /// Within this distance of a panel border, in panel pixels, lines run parallel to the border.
  public var borderGuard: Double = 1.5

  public init() {}
}

/// One station's measurement.
public struct EdgeStation: Equatable, Sendable {
  /// Where the line crosses the edge.
  public let point: Point<PanelPixels>
  /// Outward unit normal of the start contour at the station.
  public let normal: Vector<PanelPixels>
  /// Spread of the parallel lines' edges, in panel pixels (standard deviation).
  public let spread: Double
  /// The station lies on the panel's border and was not measured.
  public let fixed: Bool

  public init(point: Point<PanelPixels>, normal: Vector<PanelPixels>, spread: Double, fixed: Bool) {
    self.point = point
    self.normal = normal
    self.spread = spread
    self.fixed = fixed
  }
}

/// Points along a closed polyline at equal arc length, at most `spacing` apart.
public func resampleClosed<Space>(_ polygon: [Point<Space>], spacing: Double) -> [Point<Space>] {
  guard !polygon.isEmpty else { return [] }
  var lengths: [Double] = [0]
  for i in polygon.indices { lengths.append(lengths.last! + polygon[i].distance(to: polygon[(i + 1) % polygon.count])) }
  let total = lengths.last!
  let n = max(3, Int((total / spacing).rounded(.up)))
  var out: [Point<Space>] = []
  var seg = 0
  for k in 0..<n {
    let s = total * Double(k) / Double(n)
    while seg < polygon.count - 1 && lengths[seg + 1] < s { seg += 1 }
    let a = polygon[seg]
    let b = polygon[(seg + 1) % polygon.count]
    let len = lengths[seg + 1] - lengths[seg]
    let t = len > 0 ? (s - lengths[seg]) / len : 0
    out.append(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
  }
  return out
}

/// Outward unit normals of a closed clockwise (on screen) polyline, from the chord across `span` neighbours each way.
public func outwardNormals<Space>(_ pts: [Point<Space>], span: Int) -> [Vector<Space>] {
  let n = pts.count
  return pts.indices.map { i in
    let t = (pts[(i + span) % n] - pts[(i - span + n * span) % n]).unit
    return Vector(dx: t.dy, dy: -t.dx)
  }
}

/// Measures `start` (closed, clockwise on screen) in `field`. Each station's line runs along the outward normal, except
/// within `borderGuard` of a panel border: there blur from beyond the border dims the light by distance from it, so
/// the line runs parallel to the border instead, at constant distance, and finds where the edge crosses it. A station
/// whose edge runs along a border, or whose line would leave the panel, is not measured: each run of such stations
/// is rebuilt along the border between its measured neighbours and marked fixed. Parallel lines that would leave the
/// panel are dropped. Each line's dark and bright levels are the means of its end samples, and samples are not
/// clamped, so noise averages out instead of biasing the integral. Throws when a line has too little contrast.
public func measureEdges(
  _ field: PanelField, start: [Point<PanelPixels>], panelWidth: Int, panelHeight: Int,
  options o: EdgeOptions = EdgeOptions()
) throws -> [EdgeStation] {
  var stations = resampleClosed(start, spacing: o.spacing)
  let span = max(1, Int((1.0 / o.spacing).rounded()))
  let normals = outwardNormals(stations, span: span)
  let w = Double(panelWidth)
  let h = Double(panelHeight)
  func leaves(_ p: Point<PanelPixels>, _ d: Vector<PanelPixels>) -> Bool {
    let q = p + d * o.reach
    let r = p + d * (-o.reach)
    return [q, r].contains { $0.x < 0 || $0.y < 0 || $0.x > w || $0.y > h }
  }
  /// The line direction at `p` for normal `n`; nil when the edge runs along a border there.
  func direction(_ p: Point<PanelPixels>, _ n: Vector<PanelPixels>) -> Vector<PanelPixels>? {
    // on the border itself: where the shape meets the border, placed by the rebuild from its measured neighbours
    if min(p.x, p.y, w - p.x, h - p.y) < 0.05 { return nil }
    var d = n
    if p.y < o.borderGuard || h - p.y < o.borderGuard {
      guard abs(n.dx) >= 0.3 else { return nil }
      d = Vector(dx: n.dx < 0 ? -1 : 1, dy: 0)
    }
    if p.x < o.borderGuard || w - p.x < o.borderGuard {
      guard abs(n.dy) >= 0.3, d.dy != 0 || d.dx == n.dx else { return nil }
      d = Vector(dx: 0, dy: n.dy < 0 ? -1 : 1)
    }
    return leaves(p, d) ? nil : d
  }
  let directions = stations.indices.map { direction(stations[$0], normals[$0]) }
  var result: [EdgeStation] = []
  for _ in 0..<max(1, o.passes) {
    result = []
    let count = Int(2 * o.reach * Double(o.samplesPerPixel))
    let ends = max(1, Int(o.endLength * Double(o.samplesPerPixel)))
    for (i, p) in stations.enumerated() {
      let n = normals[i]
      guard let d = directions[i] else {
        result.append(EdgeStation(point: p, normal: n, spread: 0, fixed: true))
        continue
      }
      let across = Vector<PanelPixels>(dx: -d.dy, dy: d.dx)
      var offsets: [Double] = []
      for l in o.lateral {
        let base = p + across * l
        if leaves(base, d) || (d != n && (base.y < 0 || base.x < 0 || base.y > h || base.x > w)) { continue }
        var values: [Double] = []
        values.reserveCapacity(count)
        for k in 0..<count {
          let s = -o.reach + (Double(k) + 0.5) / Double(o.samplesPerPixel)
          values.append(field(base + d * s))
        }
        let dark = values.prefix(ends).reduce(0, +) / Double(ends)
        let bright = values.suffix(ends).reduce(0, +) / Double(ends)
        guard bright - dark > o.minimumContrast else {
          throw MeasureError.flatEdge("contour station \(i) at (\(p.x), \(p.y))")
        }
        let visible = values.reduce(0.0) { $0 + ($1 - dark) / (bright - dark) } / Double(o.samplesPerPixel)
        offsets.append(o.reach - visible)
      }
      guard !offsets.isEmpty else {
        result.append(EdgeStation(point: p, normal: n, spread: 0, fixed: true))
        continue
      }
      let mean = offsets.reduce(0, +) / Double(offsets.count)
      let sd = (offsets.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(offsets.count)).squareRoot()
      result.append(EdgeStation(point: p + d * mean, normal: n, spread: sd, fixed: false))
    }
    result = rebuildBorderRuns(result, panelWidth: w, panelHeight: h)
    stations = result.map(\.point)
  }
  return result
}

/// Each maximal run of fixed stations replaced by points evenly spaced on the straight line between its measured
/// neighbours' projections onto the nearest panel border, so the contour follows the border between measured edges.
func rebuildBorderRuns(_ s: [EdgeStation], panelWidth w: Double, panelHeight h: Double) -> [EdgeStation] {
  let n = s.count
  guard let anchor = s.firstIndex(where: { !$0.fixed }), s.contains(where: \.fixed) else { return s }
  func project(_ p: Point<PanelPixels>) -> Point<PanelPixels> {
    let d = [
      (p.y, Point<PanelPixels>(x: p.x, y: 0)), (h - p.y, Point(x: p.x, y: h)), (p.x, Point(x: 0, y: p.y)),
      (w - p.x, Point(x: w, y: p.y)),
    ]
    return d.min { $0.0 < $1.0 }!.1
  }
  var out = s
  var i = (anchor + 1) % n
  var steps = 0
  while steps < n {
    if s[i].fixed {
      let before = (i - 1 + n) % n
      var end = i
      var len = 0
      while s[end].fixed && len < n {
        end = (end + 1) % n
        len += 1
      }
      let a = project(s[before].point)
      let b = project(s[end].point)
      for k in 0..<len {
        let t = Double(k + 1) / Double(len + 1)
        let idx = (i + k) % n
        out[idx] = EdgeStation(
          point: Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), normal: s[idx].normal, spread: 0,
          fixed: true)
      }
      steps += len
      i = end
    } else {
      steps += 1
      i = (i + 1) % n
    }
  }
  return out
}

/// A photo as a panel field: the photo's luminance at the panel position's image under `h`, after `lens` maps ideal
/// photo positions to where the lens puts them.
public func photoField(_ photo: Luma, homography h: Homography<PanelPixels, PhotoPixels>, lens: RadialDistortion? = nil)
  -> PanelField
{
  { p in
    let q = h.apply(p)
    return photo.sample(lens?.distort(q) ?? q)
  }
}
