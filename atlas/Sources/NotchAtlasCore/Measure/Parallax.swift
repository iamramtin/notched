// Parallax. The occluding edge sits a depth d above the pixel plane, so from a camera at position C (panel pixels,
// height z above the plane) the pixel at p is hidden when p + (C_xy − p)·d / z falls inside the edge's orthographic
// outline. The perceived edge is the true edge moved away from the camera by (C_xy − p)·d / z, which is d·tan θ at
// viewing angle θ. Given the camera position, a perceived edge point is corrected back; given several positions, d
// is solved for.
import Foundation

/// A camera centre in panel coordinates: x and y in panel pixels on the pixel plane, z its height above it in panel
/// pixels.
public struct CameraCentre: Equatable, Sendable {
  public var x: Double
  public var y: Double
  public var z: Double
  public init(x: Double, y: Double, z: Double) {
    self.x = x
    self.y = y
    self.z = z
  }
  /// tan θ as a vector: the viewing direction's slope from panel point `p` towards the camera.
  public func slope(at p: Point<PanelPixels>) -> Vector<PanelPixels> { Vector(dx: (x - p.x) / z, dy: (y - p.y) / z) }
}

/// Pinhole intrinsics in photo pixels.
public struct CameraIntrinsics: Equatable, Sendable {
  public var focal: Double
  public var principal: Point<PhotoPixels>
  public init(focal: Double, principal: Point<PhotoPixels>) {
    self.focal = focal
    self.principal = principal
  }
}

/// The camera centre implied by a panel-to-photo homography and the camera's intrinsics: H = K [r1 r2 t] up to scale,
/// so the centre is −Rᵀt. Nil when the homography is degenerate.
public func cameraCentre(_ h: Homography<PanelPixels, PhotoPixels>, intrinsics k: CameraIntrinsics) -> CameraCentre? {
  // K⁻¹ H
  let f = k.focal
  let cx = k.principal.x
  let cy = k.principal.y
  let m = h.m
  var a = [Double](repeating: 0, count: 9)
  for j in 0..<3 {
    a[j] = (m[j] - cx * m[6 + j]) / f
    a[3 + j] = (m[3 + j] - cy * m[6 + j]) / f
    a[6 + j] = m[6 + j]
  }
  let c1 = [a[0], a[3], a[6]]
  let c2 = [a[1], a[4], a[7]]
  let c3 = [a[2], a[5], a[8]]
  func norm(_ v: [Double]) -> Double { (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).squareRoot() }
  let lambda = 2 / (norm(c1) + norm(c2))
  guard lambda.isFinite, lambda != 0 else { return nil }
  var s = lambda
  if c3[2] * s < 0 { s = -s }  // the plane is in front of the camera
  let r1 = c1.map { $0 * s }
  let r2 = c2.map { $0 * s }
  let t = c3.map { $0 * s }
  let r3 = [r1[1] * r2[2] - r1[2] * r2[1], r1[2] * r2[0] - r1[0] * r2[2], r1[0] * r2[1] - r1[1] * r2[0]]
  // centre = −Rᵀ t, R = [r1 r2 r3] as columns
  let x = -(r1[0] * t[0] + r1[1] * t[1] + r1[2] * t[2])
  let y = -(r2[0] * t[0] + r2[1] * t[1] + r2[2] * t[2])
  let z = -(r3[0] * t[0] + r3[1] * t[1] + r3[2] * t[2])
  // panel coordinates are y down; with the camera in front, the centre's z is negative in the plane's frame
  return CameraCentre(x: x, y: y, z: abs(z))
}

/// The orthographic position of a perceived edge point seen from `camera` with the edge at depth `d` (panel pixels).
public func correctParallax(_ p: Point<PanelPixels>, camera: CameraCentre, depth d: Double) -> Point<PanelPixels> {
  // the perceived point q satisfies o = q + (C − q)·d/z
  p + camera.slope(at: p) * d
}

/// The common depth d from the same edge stations seen from several cameras. `offsets[s][i]` is station s's measured
/// edge offset along its normal `normals[s]` in session i, at panel position `points[s]`. Each station has its own
/// orthographic offset; all share d. Least squares: d = −Σ (t − t̄)(δ − δ̄) / Σ (t − t̄)², with t = n · tan θ.
public struct DepthFit: Equatable, Sendable {
  /// Depth in panel pixels.
  public let d: Double
  /// Standard error of d, from the residuals.
  public let sigma: Double
  /// RMS residual of the fit, in panel pixels.
  public let rms: Double
}

public func fitDepth(
  points: [Point<PanelPixels>], normals: [Vector<PanelPixels>], offsets: [[Double]], cameras: [CameraCentre]
) throws -> DepthFit {
  guard cameras.count >= 2, points.count == normals.count, points.count == offsets.count,
    offsets.allSatisfy({ $0.count == cameras.count })
  else { throw MeasureError.input("depth needs two or more camera positions and one offset per station per camera") }
  var sxy = 0.0
  var sxx = 0.0
  var rows: [(t: [Double], dlt: [Double])] = []
  for s in points.indices {
    let t = cameras.map { normals[s].dot($0.slope(at: points[s])) }
    let tm = t.reduce(0, +) / Double(t.count)
    let dm = offsets[s].reduce(0, +) / Double(t.count)
    for i in t.indices {
      sxy += (t[i] - tm) * (offsets[s][i] - dm)
      sxx += (t[i] - tm) * (t[i] - tm)
    }
    rows.append((t.map { $0 - tm }, offsets[s].map { $0 - dm }))
  }
  guard sxx > 1e-12 else { throw MeasureError.evidence("the camera positions do not change the viewing angle") }
  let d = -sxy / sxx
  var sse = 0.0
  var n = 0
  for r in rows {
    for i in r.t.indices {
      let e = r.dlt[i] + d * r.t[i]
      sse += e * e
      n += 1
    }
  }
  let dof = max(1, n - points.count - 1)
  let variance = sse / Double(dof)
  return DepthFit(d: d, sigma: (variance / sxx).squareRoot(), rms: (sse / Double(max(1, n))).squareRoot())
}
