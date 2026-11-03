// Radial lens distortion, two coefficients. Applied, when present, between the ideal (pinhole) image positions the
// homography gives and the positions the photo holds. Fitting the coefficients from a checkerboard photo is separate.

/// `p_d = c + (p_u − c)(1 + k1 r² + k2 r⁴)`, with `r = |p_u − c| / scale`.
public struct RadialDistortion: Equatable, Sendable {
  public var k1: Double
  public var k2: Double
  public var centre: Point<PhotoPixels>
  /// The radius that normalises r, in photo pixels; usually the focal length or the half-diagonal.
  public var scale: Double

  public init(k1: Double, k2: Double, centre: Point<PhotoPixels>, scale: Double) {
    self.k1 = k1
    self.k2 = k2
    self.centre = centre
    self.scale = scale
  }

  /// Where the lens puts the ideal position `p`.
  public func distort(_ p: Point<PhotoPixels>) -> Point<PhotoPixels> {
    let dx = p.x - centre.x
    let dy = p.y - centre.y
    let r2 = (dx * dx + dy * dy) / (scale * scale)
    let f = 1 + k1 * r2 + k2 * r2 * r2
    return Point(x: centre.x + dx * f, y: centre.y + dy * f)
  }

  /// The ideal position the lens put at `p`, by fixed-point iteration, and its residual in photo pixels.
  public func undistort(_ p: Point<PhotoPixels>, iterations: Int = 20) -> (point: Point<PhotoPixels>, residual: Double)
  {
    var u = p
    for _ in 0..<iterations {
      let d = distort(u)
      u = Point(x: u.x + (p.x - d.x), y: u.y + (p.y - d.y))
    }
    return (u, distort(u).distance(to: p))
  }
}
