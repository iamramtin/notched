// Exact area coverage of a polygon on a pixel grid: each pixel gets the area of its unit square inside the polygon,
// computed analytically by signed-area accumulation (the method of font-rs), not by supersampling.

/// Coverage of `polygon` (closed, any orientation, non-self-intersecting) over the pixels of `bounds`, row-major,
/// each value in 0...1. Coordinates are in the grid's own units: pixel (i, j) is the square [i, i+1) × [j, j+1).
public func rasterize<Space>(_ polygon: [Point<Space>], bounds: PixelRect) -> [Double] {
  guard bounds.width > 0, bounds.height > 0, polygon.count >= 3 else {
    return [Double](repeating: 0, count: max(0, bounds.width) * max(0, bounds.height))
  }
  // accumulate over a domain that holds the polygon's full horizontal extent, so no area is lost to clipping;
  // rows outside `bounds` are skipped, since each row accumulates on its own
  let xs = polygon.map(\.x)
  let x0 = min(bounds.x, Int(xs.min()!.rounded(.down)) - 1)
  let x1 = max(bounds.maxX, Int(xs.max()!.rounded(.up)) + 2)
  let width = x1 - x0
  var acc = [Double](repeating: 0, count: width * bounds.height + 2)
  for i in polygon.indices {
    let a = polygon[i]
    let b = polygon[(i + 1) % polygon.count]
    line(
      ax: a.x - Double(x0), ay: a.y - Double(bounds.y), bx: b.x - Double(x0), by: b.y - Double(bounds.y),
      width: width, height: bounds.height, into: &acc)
  }
  var out = [Double](repeating: 0, count: bounds.width * bounds.height)
  for row in 0..<bounds.height {
    var sum = 0.0
    let start = row * width
    for col in 0..<width {
      sum += acc[start + col]
      let x = x0 + col
      if x >= bounds.x && x < bounds.maxX {
        out[row * bounds.width + (x - bounds.x)] = min(1, abs(sum))
      }
    }
  }
  return out
}

/// Adds one edge's signed area to the accumulation buffer (`width` columns per row, `height` rows).
private func line(
  ax: Double, ay: Double, bx: Double, by: Double, width: Int, height: Int, into acc: inout [Double]
) {
  if ay == by { return }
  let (dir, p0x, p0y, p1x, p1y) = ay < by ? (1.0, ax, ay, bx, by) : (-1.0, bx, by, ax, ay)
  let dxdy = (p1x - p0x) / (p1y - p0y)
  var x = p0x
  var yStart = Int(p0y.rounded(.down))
  if yStart < 0 {
    x -= p0y * dxdy
    yStart = 0
  }
  let yEnd = min(height, Int(p1y.rounded(.up)))
  if yStart >= yEnd { return }
  for y in yStart..<yEnd {
    let lineStart = y * width
    let dy = min(Double(y + 1), p1y) - max(Double(y), p0y)
    let xNext = x + dxdy * dy
    let d = dy * dir
    let (xa, xb) = x < xNext ? (x, xNext) : (xNext, x)
    let xaFloor = xa.rounded(.down)
    let xai = Int(xaFloor)
    let xbCeil = xb.rounded(.up)
    let xbi = Int(xbCeil)
    if xbi <= xai + 1 {
      let xmf = 0.5 * (x + xNext) - xaFloor
      acc[lineStart + xai] += d - d * xmf
      acc[lineStart + xai + 1] += d * xmf
    } else {
      let s = 1 / (xb - xa)
      let xaf = xa - xaFloor
      let a0 = 0.5 * s * (1 - xaf) * (1 - xaf)
      let xbf = xb - xbCeil + 1
      let am = 0.5 * s * xbf * xbf
      acc[lineStart + xai] += d * a0
      if xbi == xai + 2 {
        acc[lineStart + xai + 1] += d * (1 - a0 - am)
      } else {
        let a1 = s * (1.5 - xaf)
        acc[lineStart + xai + 1] += d * (a1 - a0)
        for xi in (xai + 2)..<(xbi - 1) { acc[lineStart + xi] += d * s }
        let a2 = a1 + Double(xbi - xai - 3) * s
        acc[lineStart + xbi - 1] += d * (1 - a2 - am)
      }
      acc[lineStart + xbi] += d * am
    }
    x = xNext
  }
}
