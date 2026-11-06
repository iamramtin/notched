// A forward model of a camera photographing a panel partly hidden by an occluder: the evidence a reduction sees, made
// from a known truth, so tests can check that reduction recovers it. Includes the camera's pose (homography and
// centre), occluder depth (parallax), radial distortion, subpixel stripes, a local-dimming gain field, Gaussian blur,
// noise, and a gamma curve that the analysis reverses.
import Foundation

/// A pinhole camera looking at the panel.
public struct SyntheticCamera: Sendable {
  public let homography: Homography<PanelPixels, PhotoPixels>
  public let centre: CameraCentre
  public let intrinsics: CameraIntrinsics
  public let width: Int
  public let height: Int

  /// A camera at `centre` (panel pixels; z its height above the panel) aimed at `target` on the panel, with
  /// `focal` photo pixels of focal length, `roll` radians about its axis, and a `width`×`height` photo.
  public init(
    centre: CameraCentre, target: Point<PanelPixels>, focal: Double, roll: Double = 0, width: Int, height: Int
  ) {
    self.centre = centre
    self.width = width
    self.height = height
    intrinsics = CameraIntrinsics(focal: focal, principal: Point(x: Double(width) / 2, y: Double(height) / 2))
    // world: panel x right, y down, z into the panel; the camera sits at z = −centre.z
    let c = [centre.x, centre.y, -centre.z]
    var fwd = [target.x - c[0], target.y - c[1], 0 - c[2]]
    let fl = (fwd[0] * fwd[0] + fwd[1] * fwd[1] + fwd[2] * fwd[2]).squareRoot()
    fwd = fwd.map { $0 / fl }
    // camera x roughly along panel x, camera y roughly along panel y (image y down)
    func cross(_ a: [Double], _ b: [Double]) -> [Double] {
      [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
    }
    func normalised(_ v: [Double]) -> [Double] {
      let l = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).squareRoot()
      return v.map { $0 / l }
    }
    var right = normalised(cross([0, 1, 0], fwd))
    var down = cross(fwd, right)
    if roll != 0 {
      let (cr, sr) = (cos(roll), sin(roll))
      let r2 = zip(right, down).map { cr * $0 + sr * $1 }
      let d2 = zip(right, down).map { -sr * $0 + cr * $1 }
      right = r2
      down = d2
    }
    // rows of R map world to camera: camera x = right, y = down, z = fwd
    let rot = [right, down, fwd]
    let t = rot.map { -($0[0] * c[0] + $0[1] * c[1] + $0[2] * c[2]) }
    let cx = Double(width) / 2
    let cy = Double(height) / 2
    // H = K [r1 r2 t], r1 and r2 the first two columns of R
    var m = [Double](repeating: 0, count: 9)
    for j in 0..<3 {
      let col = j < 2 ? [rot[0][j], rot[1][j], rot[2][j]] : t
      m[j] = focal * col[0] + cx * col[2]
      m[3 + j] = focal * col[1] + cy * col[2]
      m[6 + j] = col[2]
    }
    let s = m[8]
    homography = Homography(m.map { $0 / s })
  }
}

/// What the panel shows and what hides it.
public struct SyntheticScene: Sendable {
  /// The panel's light at a whole pixel, 0 to 1, before stripes and dimming.
  public var emission: @Sendable (Int, Int) -> Double
  /// The occluder's orthographic outline, panel pixels.
  public var occluder: [Point<PanelPixels>]
  /// The occluder's height above the pixel plane, panel pixels.
  public var depth: Double = 0
  /// Subpixel stripes: lit intervals of a pixel's width, as fractions [start, end).
  public var stripes: [(Double, Double)] = [(0, 0.3), (1.0 / 3, 1.0 / 3 + 0.3), (2.0 / 3, 2.0 / 3 + 0.3)]
  /// Multiplies the light at each panel position: local dimming and vignetting.
  public var gain: @Sendable (Point<PanelPixels>) -> Double = { _ in 1 }

  public init(emission: @escaping @Sendable (Int, Int) -> Double, occluder: [Point<PanelPixels>]) {
    self.emission = emission
    self.occluder = occluder
  }
}

public struct PhotoOptions: Sendable {
  /// Gaussian blur, photo pixels.
  public var blur: Double = 1.5
  /// Noise, fraction of white, added after gamma encoding.
  public var noise: Double = 0.01
  public var gamma: Double = 2.2
  /// Samples per photo pixel along each axis.
  public var supersample: Int = 4
  public var distortion: RadialDistortion?
  public init() {}
}

/// Renders the photo the camera takes of the scene. Deterministic for a given seed.
public func renderPhoto(
  _ scene: SyntheticScene, camera: SyntheticCamera, options o: PhotoOptions = PhotoOptions(), seed: UInt64
)
  -> Luma
{
  let w = camera.width
  let h = camera.height
  guard let inv = camera.homography.inverse else {
    return Luma(pixels: [Float](repeating: 0, count: w * h), width: w, height: h)
  }
  // the occluder at 8 samples per panel pixel, looked up per sample
  let os = 8.0
  let xs = scene.occluder.map(\.x)
  let ys = scene.occluder.map(\.y)
  let box = PixelRect.enclosing(
    Rect<PanelPixels>(
      x: xs.min()! - 1, y: ys.min()! - 1, width: xs.max()! - xs.min()! + 2, height: ys.max()! - ys.min()! + 2))
  let fine = PixelRect(
    x: Int(Double(box.x) * os), y: Int(Double(box.y) * os), width: Int(Double(box.width) * os),
    height: Int(Double(box.height) * os))
  let occ = rasterize(scene.occluder.map { Point<PanelPixels>(x: $0.x * os, y: $0.y * os) }, bounds: fine)
  // bilinear between cell centres: a nearest-cell lookup would quantise edge positions to 1/8 px
  func cell(_ x: Int, _ y: Int) -> Double {
    guard x >= 0, y >= 0, x < fine.width, y < fine.height else { return 0 }
    return occ[y * fine.width + x]
  }
  func hidden(_ p: Point<PanelPixels>) -> Double {
    let o = scene.depth > 0 ? p + camera.centre.slope(at: p) * scene.depth : p
    let fx = o.x * os - Double(fine.x) - 0.5
    let fy = o.y * os - Double(fine.y) - 0.5
    let x0 = Int(fx.rounded(.down))
    let y0 = Int(fy.rounded(.down))
    let tx = fx - Double(x0)
    let ty = fy - Double(y0)
    let top = cell(x0, y0) * (1 - tx) + cell(x0 + 1, y0) * tx
    let bottom = cell(x0, y0 + 1) * (1 - tx) + cell(x0 + 1, y0 + 1) * tx
    return top * (1 - ty) + bottom * ty
  }
  func stripeLit(_ fx: Double) -> Bool { scene.stripes.contains { fx >= $0.0 && fx < $0.1 } }
  var img = [Double](repeating: 0, count: w * h)
  let n = o.supersample
  // stratified jitter: regular sample points would quantise sharp edges to 1/n photo px; jittered ones turn that
  // aliasing into noise, as a sensor's pixel area does
  var jitter = SplitMix64(seed: seed ^ 0x6a17_7e55)
  for v in 0..<h {
    for u in 0..<w {
      var acc = 0.0
      for j in 0..<n {
        for i in 0..<n {
          let ju = jitter.unit()
          let jv = jitter.unit()
          var q = Point<PhotoPixels>(
            x: Double(u) + (Double(i) + ju) / Double(n), y: Double(v) + (Double(j) + jv) / Double(n))
          if let d = o.distortion { q = d.undistort(q, iterations: 6).point }
          let p = inv.apply(q)
          let px = Int(p.x.rounded(.down))
          let py = Int(p.y.rounded(.down))
          let e = scene.emission(px, py)
          guard e > 0, stripeLit(p.x - Double(px)) else { continue }
          acc += e * scene.gain(p) * (1 - hidden(p))
        }
      }
      img[v * w + u] = acc / Double(n * n)
    }
  }
  return finishPhoto(img, width: w, height: h, options: o, seed: seed)
}

/// Blur, gamma-encode, add noise, and decode back to linear, as a camera pipeline the analysis reverses.
func finishPhoto(_ img: [Double], width w: Int, height h: Int, options o: PhotoOptions, seed: UInt64) -> Luma {
  let radius = max(1, Int((3 * o.blur).rounded(.up)))
  let kernel = (-radius...radius).map { exp(-Double($0 * $0) / (2 * o.blur * o.blur)) }
  let norm = kernel.reduce(0, +)
  var tmp = [Double](repeating: 0, count: w * h)
  for v in 0..<h {
    for u in 0..<w {
      var acc = 0.0
      for (k, wgt) in kernel.enumerated() { acc += wgt * img[v * w + min(w - 1, max(0, u + k - radius))] }
      tmp[v * w + u] = acc / norm
    }
  }
  var out = [Float](repeating: 0, count: w * h)
  var rng = SplitMix64(seed: seed)
  for v in 0..<h {
    for u in 0..<w {
      var acc = 0.0
      for (k, wgt) in kernel.enumerated() { acc += wgt * tmp[min(h - 1, max(0, v + k - radius)) * w + u] }
      let encoded = min(1, max(0, pow(acc / norm, 1 / o.gamma) + o.noise * rng.gaussian()))
      out[v * w + u] = Float(pow(encoded, o.gamma))
    }
  }
  return Luma(pixels: out, width: w, height: h)
}

/// A notch-like outline: `width`×`height` px at (`x`, 0), lower corners superellipses of exponent `n` and radius
/// `radius` (n = 2 is a circle; a different `rightRadius` or `rightExponent` makes it asymmetric), traced clockwise on
/// screen with vertices at most 0.25 px apart. Its top edge lies on the panel's top border when `y` is 0. A positive
/// `shoulder` flares each side outwards into the top edge along a concave quarter circle of that radius, so the top
/// edge runs from `x − shoulder` to `x + width + shoulder`.
public func notchOutline(
  x: Double, y: Double = 0, width: Double, height: Double, radius: Double, exponent n: Double = 2,
  rightRadius: Double? = nil, rightExponent: Double? = nil, shoulder: Double = 0
) -> [Point<PanelPixels>] {
  let rr = rightRadius ?? radius
  let rn = rightExponent ?? n
  let s = max(0, shoulder)
  var pts: [Point<PanelPixels>] = [Point(x: x - s, y: y), Point(x: x + width + s, y: y)]
  func arc(cx: Double, cy: Double, from a0: Double, to a1: Double) -> [Point<PanelPixels>] {
    let steps = max(8, Int((s * abs(a1 - a0) / 0.1).rounded(.up)))
    return (0...steps).map { k in
      let a = a0 + (a1 - a0) * Double(k) / Double(steps)
      return Point(x: cx + s * cos(a), y: cy + s * sin(a))
    }
  }
  if s > 0 { pts += arc(cx: x + width + s, cy: y + s, from: -Double.pi / 2, to: -Double.pi) }
  func corner(cx: Double, cy: Double, r: Double, e: Double, from a0: Double, to a1: Double) -> [Point<PanelPixels>] {
    let steps = max(8, Int((r * 2 * Double.pi / 4 / 0.1).rounded(.up)))
    return (0...steps).map { k in
      let a = a0 + (a1 - a0) * Double(k) / Double(steps)
      let c = cos(a)
      let s = sin(a)
      let px = cx + r * (c < 0 ? -1 : 1) * pow(abs(c), 2 / e)
      let py = cy + r * (s < 0 ? -1 : 1) * pow(abs(s), 2 / e)
      return Point(x: px, y: py)
    }
  }
  // right side down to the right corner, around it, along the bottom, around the left corner, up the left side
  pts += corner(cx: x + width - rr, cy: y + height - rr, r: rr, e: rn, from: 0, to: Double.pi / 2)
  pts += corner(cx: x + radius, cy: y + height - radius, r: radius, e: n, from: Double.pi / 2, to: Double.pi)
  if s > 0 { pts += arc(cx: x - s, cy: y + s, from: 0, to: -Double.pi / 2).dropLast() }
  var cleaned: [Point<PanelPixels>] = []
  for p in pts where cleaned.last.map({ $0.distance(to: p) > 1e-9 }) ?? true { cleaned.append(p) }
  return resampleClosed(cleaned, spacing: 0.2)
}
