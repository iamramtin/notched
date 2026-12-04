// Fixtures carried over from the original row-mask implementation's test suite, unchanged in behaviour, so its assertions check the ported code
// against the same inputs.
import Foundation
import NotchedCore

func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> PixelRect { PixelRect(x: x, y: y, width: w, height: h) }

/// A 3×40×30 mask with whole, half-pixel, and partial-row spans.
let tinyMask = RowMask(
  model: "Test1,1", panelWidth: 40, panelHeight: 30, rows: [[10, 30], [10.5, 29.5], [12, 28, 0.5]], source: "test",
  updated: "")

/// The reported rectangle `rect` with lower corners rounded at `radius` px (the original approximate mask). Test input only:
/// a reported rectangle is never used as geometry.
func circleCornerMask(model: String, panelWidth: Int, panelHeight: Int, rect: PixelRect, radius: Double) -> RowMask {
  var rows: [[Double]] = []
  for y in 0..<rect.height {
    let fromBottom = Double(rect.height) - (Double(y) + 0.5)
    var inset = 0.0
    if fromBottom < radius {
      let dy = radius - fromBottom
      inset = radius - (radius * radius - dy * dy).squareRoot()
    }
    rows.append([Double(rect.x) + inset, Double(rect.x + rect.width) - inset])
  }
  return RowMask(
    model: model, panelWidth: panelWidth, panelHeight: panelHeight, rows: rows,
    source: "the notch macOS reports, corners approximate", updated: "", confidence: "approximate")
}

/// A mask like the saved one on the 14-inch panel: `height` rows from x `left` to `right`, straight.
func straightMask(
  left: Double = 1328, right: Double = 1696, height: Int = 64, panelWidth: Int = 3024, panelHeight: Int = 1964
) -> RowMask {
  RowMask(
    model: "Mac17,2", panelWidth: panelWidth, panelHeight: panelHeight,
    rows: Array(repeating: [left, right], count: height), source: "test", updated: "")
}

/// The notch macOS reported on a Mac17,2 on 2026-11-02: auxiliary menu bar areas ending at 665 pt and starting at
/// 850 pt, so x 1330 to 1700 px, height 32 pt = 64 px.
let reportedNotchOnMac17 = rect(1330, 0, 370, 64)

/// Ground truth: a corner of superellipse exponent `n` and radius `r` (n = 2 is a circle) on straight sides at
/// `left` and `right`, `height` rows; `shiftRight` moves the right side for every row. Each row's edge is the average
/// over its height, as a mask row's span is.
func cornerTruth(
  exponent n: Double, radius r: Double, height: Int, shiftRight: Double = 0, left: Double = 100, right: Double = 468
) -> RowMask {
  var rows: [[Double]] = []
  for y in 0..<height {
    var inset = 0.0
    for k in 0..<50 {
      let fromBottom = Double(height) - (Double(y) + (Double(k) + 0.5) / 50)
      if fromBottom < r { inset += (r - pow(pow(r, n) - pow(r - fromBottom, n), 1 / n)) / 50 }
    }
    rows.append([left + inset, right - inset + shiftRight])
  }
  return RowMask(model: "Test1,1", panelWidth: 3024, panelHeight: 1964, rows: rows, source: "truth", updated: "")
}

/// The simulated eye: a pixel shows when any part of it lies outside the truth.
func eyeSees(_ truth: RowMask, _ q: ProbeQuestion) -> Bool {
  guard q.row < truth.rows.count else { return true }
  switch q.side {
  case .left, .right: return coverage(truth.rows[q.row], x: q.column) < 1
  case .bottom: return (truth.rows[q.row].count > 2 ? truth.rows[q.row][2] : 1) < 1
  }
}

/// Runs a probe to the end with the simulated eye; returns questions per edge (bottom counted once).
func runProbe(_ probe: inout Probe, truth: RowMask) -> [String: Int] {
  var per: [String: Int] = [:]
  var n = 0
  while let q = probe.question, n < 2000 {
    per[q.side == .bottom ? "bottom" : "\(q.row) \(q.side.rawValue)", default: 0] += 1
    probe.answer(visible: eyeSees(truth, q))
    n += 1
  }
  return per
}

func shiftedMask(_ mask: RowMask, left: Double, right: Double) -> RowMask {
  var out = mask
  out.rows = mask.rows.map { [$0[0] + left, $0[1] + right] + $0.dropFirst(2) }
  return out
}

func worstEdgeError(_ got: RowMask, _ truth: RowMask, rows: [Int]) -> Double {
  rows.reduce(0) { worst, y in
    max(worst, abs(got.rows[y][0] - truth.rows[y][0]), abs(got.rows[y][1] - truth.rows[y][1]))
  }
}

func panelArea(_ mask: RowMask) -> Double {
  mask.rows.reduce(0) { total, span in
    guard span.count >= 2 else { return total }
    return total + max(0, span[1] - span[0]) * (span.count > 2 ? min(1, max(0, span[2])) : 1)
  }
}

func alphaAt(_ fm: FramebufferMask, _ x: Int, _ y: Int) -> UInt8 {
  let i = x - fm.bounds.x
  guard i >= 0, i < fm.bounds.width, y >= 0, y < fm.bounds.height else { return 0 }
  return fm.alpha[y * fm.bounds.width + i]
}

/// The Mac17,2 row-mask file, when `NOTCHED_ROW_MASK` names it. It is not in the repository.
let savedRowMask: RowMask? = {
  guard let path = ProcessInfo.processInfo.environment["NOTCHED_ROW_MASK"],
    let data = FileManager.default.contents(atPath: path)
  else { return nil }
  return RowMask.decodeJSON(Array(data))
}()

// MARK: Synthetic camera

/// The notch the synthetic photos show: x 100 to 300, a superellipse corner of radius 18, the right side 0.3 px out.
let camTruth = cornerTruth(exponent: 4, radius: 18, height: 64, shiftRight: 0.3, left: 100, right: 300)
let camBounds = PixelRect(x: 100, y: 0, width: 200, height: 64)
let camLayout = rowTargetLayout(bounds: camBounds, rows: 64, panelWidth: 500)
let camCrop = (x: 60, width: 280, height: 144)
let camPhotoScale = 6.0
/// Panel pixel to photo pixel: 6 per pixel, a 3° tilt (a shear), and 2% keystone, from the crop's corner.
let camHomography = Homography<PanelPixels, PhotoPixels>([
  camPhotoScale, 0.05, camPhotoScale * -Double(camCrop.x) + 40,
  0.02, camPhotoScale, 30.0,
  0.00007, 0.00002, 1,
])

/// The mean of the subpixel stripes over [a, b): each third of a pixel is lit for its first 90%.
func subpixelStripeLit(_ a: Double, _ b: Double) -> Double {
  func integral(_ x: Double) -> Double {
    let third = (3 * x).rounded(.down)
    return third / 3 * 0.9 + min((3 * x - third), 0.9) / 3
  }
  return (integral(b) - integral(a)) / (b - a)
}

func camPanelLight(_ x: Double, _ y: Double, hide: Int? = nil) -> Double {
  let px = Int(x.rounded(.down))
  let py = Int(y.rounded(.down))
  let f = camLayout.field
  let inField = px >= f.x && px < f.x + f.width && py >= 0 && py < f.height
  var inFiducial = false
  for (i, c) in camLayout.fiducials.enumerated() where hide != i {
    if abs(x - c.x) < 4 && abs(y - c.y) < 4 { inFiducial = true }
  }
  guard inField || inFiducial else { return 0 }
  let lit = subpixelStripeLit(x - 1.0 / 12, x + 1.0 / 12)
  let covered = py < camTruth.rows.count ? coverage(camTruth.rows[py], x: px) : 0
  return lit * (1 - covered)
}

struct Lcg {
  var state: UInt64
  mutating func next() -> Double {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return (Double(state >> 11) + 0.5) / Double(1 << 53)
  }
  mutating func gauss() -> Double {
    let u = next()
    let v = next()
    return (-2 * log(u)).squareRoot() * cos(2 * Double.pi * v)
  }
}

/// A synthetic photo: the panel warped by `camHomography`, blurred (σ 1.5 photo px), with noise (σ 1% of white) and a
/// 2.2 gamma encoding, which the analysis reverses. `hide` blacks out one fiducial.
func camPhoto(seed: UInt64, hide: Int? = nil) -> Luma {
  let w = Int(camPhotoScale * Double(camCrop.width)) + 40
  let h = Int(camPhotoScale * Double(camCrop.height)) + 30
  let inv = camHomography.inverse!
  var img = [Double](repeating: 0, count: w * h)
  for v in 0..<h {
    for u in 0..<w {
      let p = inv.apply(Point<PhotoPixels>(x: Double(u) + 0.5, y: Double(v) + 0.5))
      img[v * w + u] = camPanelLight(p.x, p.y, hide: hide)
    }
  }
  let sigma = 1.5
  let radius = 6
  let kernel = (-radius...radius).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
  let norm = kernel.reduce(0, +)
  var tmp = [Double](repeating: 0, count: w * h)
  for v in 0..<h {
    for u in 0..<w {
      var acc = 0.0
      for (k, wgt) in kernel.enumerated() { acc += wgt / norm * img[v * w + min(w - 1, max(0, u + k - radius))] }
      tmp[v * w + u] = acc
    }
  }
  var out = [Float](repeating: 0, count: w * h)
  var rng = Lcg(state: seed)
  for v in 0..<h {
    for u in 0..<w {
      var acc = 0.0
      for (k, wgt) in kernel.enumerated() { acc += wgt / norm * tmp[min(h - 1, max(0, v + k - radius)) * w + u] }
      let encoded = min(1, max(0, pow(acc, 1 / 2.2) + 0.01 * rng.gauss()))
      out[v * w + u] = Float(pow(encoded, 2.2))
    }
  }
  return Luma(pixels: out, width: w, height: h)
}
