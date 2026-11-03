// Linear luminance images, segmentation (Otsu, connected bright regions), and smoothing.
import Foundation

/// Linear luminance, row 0 at the top. Pixel (i, j) covers [i, i+1) × [j, j+1).
public struct Luma: Equatable, Sendable {
  public let pixels: [Float]
  public let width: Int
  public let height: Int

  public init(pixels: [Float], width: Int, height: Int) {
    precondition(pixels.count == width * height, "pixel count \(pixels.count) is not \(width)×\(height)")
    self.pixels = pixels
    self.width = width
    self.height = height
  }

  /// The pixel at (x, y), clamped to the image.
  public func at(_ x: Int, _ y: Int) -> Float {
    pixels[min(height - 1, max(0, y)) * width + min(width - 1, max(0, x))]
  }

  /// Bilinear, pixel (i, j) centred on (i + 0.5, j + 0.5).
  public func sample(_ x: Double, _ y: Double) -> Double {
    let fx = min(Double(width) - 1, max(0, x - 0.5))
    let fy = min(Double(height) - 1, max(0, y - 0.5))
    let x0 = Int(fx)
    let y0 = Int(fy)
    let tx = fx - Double(x0)
    let ty = fy - Double(y0)
    let top = Double(at(x0, y0)) * (1 - tx) + Double(at(x0 + 1, y0)) * tx
    let bottom = Double(at(x0, y0 + 1)) * (1 - tx) + Double(at(x0 + 1, y0 + 1)) * tx
    return top * (1 - ty) + bottom * ty
  }

  public func sample(_ p: Point<PhotoPixels>) -> Double { sample(p.x, p.y) }
}

/// Otsu's threshold over a 256-bin histogram of the luminance.
public func otsuThreshold(_ values: [Float]) -> Float {
  guard let lo = values.min(), let hi = values.max(), hi > lo else { return 0.5 }
  var hist = [Double](repeating: 0, count: 256)
  for v in values { hist[min(255, Int((v - lo) / (hi - lo) * 255))] += 1 }
  let total = Double(values.count)
  let sumAll = hist.enumerated().reduce(0.0) { $0 + Double($1.offset) * $1.element }
  var sumBelow = 0.0
  var weightBelow = 0.0
  var best = (score: -1.0, bin: 0)
  for t in 0..<255 {
    weightBelow += hist[t]
    sumBelow += Double(t) * hist[t]
    let weightAbove = total - weightBelow
    guard weightBelow > 0, weightAbove > 0 else { continue }
    let meanBelow = sumBelow / weightBelow
    let meanAbove = (sumAll - sumBelow) / weightAbove
    let between = weightBelow * weightAbove * (meanBelow - meanAbove) * (meanBelow - meanAbove)
    if between > best.score { best = (between, t) }
  }
  return lo + (Float(best.bin) + 0.5) / 255 * (hi - lo)
}

/// A 4-connected bright region: its area, luminance-weighted centroid, and bounding box.
public struct Blob: Equatable, Sendable {
  public let area: Int
  public let centre: Point<PhotoPixels>
  public let box: PixelRect
}

public func brightBlobs(_ luma: Luma, threshold: Float) -> [Blob] {
  var seen = [Bool](repeating: false, count: luma.pixels.count)
  var blobs: [Blob] = []
  for start in luma.pixels.indices where !seen[start] && luma.pixels[start] > threshold {
    var stack = [start]
    seen[start] = true
    var area = 0
    var weight = 0.0
    var sx = 0.0
    var sy = 0.0
    var minX = Int.max
    var minY = Int.max
    var maxX = Int.min
    var maxY = Int.min
    while let i = stack.popLast() {
      let x = i % luma.width
      let y = i / luma.width
      let w = Double(luma.pixels[i])
      area += 1
      weight += w
      sx += w * (Double(x) + 0.5)
      sy += w * (Double(y) + 0.5)
      minX = min(minX, x)
      maxX = max(maxX, x)
      minY = min(minY, y)
      maxY = max(maxY, y)
      for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
      where nx >= 0 && ny >= 0 && nx < luma.width && ny < luma.height {
        let j = ny * luma.width + nx
        if !seen[j] && luma.pixels[j] > threshold {
          seen[j] = true
          stack.append(j)
        }
      }
    }
    blobs.append(
      Blob(
        area: area, centre: Point(x: sx / weight, y: sy / weight),
        box: PixelRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)))
  }
  return blobs
}

/// The mean of each pixel's (2r+1)-square neighbourhood, separable. Removes a panel's subpixel stripes before the photo
/// is segmented: they would cut a white field into pieces at the threshold.
public func smoothed(_ luma: Luma, radius r: Int) -> Luma {
  let w = luma.width
  let h = luma.height
  var tmp = [Float](repeating: 0, count: w * h)
  for y in 0..<h {
    for x in 0..<w {
      var acc: Float = 0
      for k in -r...r { acc += luma.pixels[y * w + min(w - 1, max(0, x + k))] }
      tmp[y * w + x] = acc / Float(2 * r + 1)
    }
  }
  var out = [Float](repeating: 0, count: w * h)
  for y in 0..<h {
    for x in 0..<w {
      var acc: Float = 0
      for k in -r...r { acc += tmp[min(h - 1, max(0, y + k)) * w + x] }
      out[y * w + x] = acc / Float(2 * r + 1)
    }
  }
  return Luma(pixels: out, width: w, height: h)
}

/// The median; 0 for an empty list.
func median(_ v: [Double]) -> Double {
  let s = v.sorted()
  return s.isEmpty ? 0 : s[s.count / 2]
}
