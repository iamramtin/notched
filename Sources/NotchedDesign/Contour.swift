// NotchContour: a profile's contour prepared for design work. It carries the profile (and so its status), the region
// the design operations work on, and a smoothing spline through the contour for arc length, tangent, normal, and
// curvature. Named segments come from the spline's curvature, by the definition in NotchedCore's
// ContourCurvature.
import Foundation
import NotchedCore

/// A profile's contour with its smoothing spline and segments. Every result derived from it names the profile by id
/// and digest, and carries its status: a `seed` stays a seed through every design operation.
public struct NotchContour: Sendable {
  public static let defaultSmoothing = ContourCurvature.defaultSmoothing
  public static let defaultCurvatureThreshold = ContourCurvature.defaultThreshold
  public static let defaultExtension = 64.0

  public let profile: Profile
  public var status: ProfileStatus { profile.status }
  /// The panel, in panel pixels.
  public let panel: Rect<PanelPixels>
  /// The x range of the contour's run along the panel's top edge, or nil when it does not touch the edge.
  public let topEdge: ClosedRange<Double>?
  /// The contour's vertices off the panel's top edge, in contour order, from the right end of the top edge to its
  /// left end; all of them when the contour does not touch the edge.
  public let curve: [Point<PanelPixels>]
  /// Whether the spline is periodic: the contour does not touch the panel's top edge.
  public var isClosed: Bool { topEdge == nil }
  /// Whether `region` is the contour alone, closed on itself: the contour does not touch the top edge, or the cut-out
  /// is a hole, whose region is not continued above the panel.
  var isClosedRegion: Bool { topEdge == nil || profile.resolvedCutout.kind == .hole }
  /// The curve's lowest and highest y, px. On a contour that meets the top edge the lower bound is 0.
  public var verticalExtent: ClosedRange<Double> {
    let ys = curve.map(\.y)
    return (ys.min() ?? 0)...(ys.max() ?? 0)
  }
  /// The region the design operations work on: a notch, continued `extensionHeight` px above the panel's top edge,
  /// since the housing continues there, so inner offsets run up to the panel's edge. A hole is its own closed region,
  /// also when it lies on the top edge (attachment `top-edge`): an inner offset shrinks it on every side. Results are
  /// clipped to the panel.
  public let region: Loop<PanelPixels>
  public let extensionHeight: Double
  /// The length scale the spline averages over, px: features shorter than it are attenuated by half or more.
  public let smoothingLength: Double
  public let curvatureThreshold: Double
  /// The spline and segments: the same definition the sample plan and the error figures use.
  public let shape: ContourCurvature
  public var residual: SplineResidual { shape.residual }
  public var segments: [CurveSegment] { shape.segments }
  /// The spline's parameter range: the arc length of the contour's own polyline off the top edge.
  public var length: Double { shape.length }

  let boundary: Boundary

  /// Prepares `profile`, which must be sealed.
  /// - Parameters:
  ///   - smoothing: the smoothing spline's length scale, px.
  ///   - curvatureThreshold: |curvature| above which a stretch counts as a corner or shoulder, px⁻¹.
  ///   - extensionHeight: how far the region continues above the panel; inner offsets must stay smaller.
  public init(
    profile: Profile, smoothing: Double = defaultSmoothing, curvatureThreshold: Double = defaultCurvatureThreshold,
    extensionHeight: Double = defaultExtension
  ) throws {
    try requireContour(profile)
    guard try profile.computedDigest() == profile.digest else {
      throw NotchedError(.profile, "profile \(profile.id): digest does not match its content; seal it before deriving")
    }
    guard smoothing > 0, curvatureThreshold > 0, extensionHeight > 0 else {
      throw NotchedError(.usage, "smoothing, curvature threshold, and extension must be positive")
    }
    self.profile = profile
    panel = Rect(x: 0, y: 0, width: Double(profile.key.panelWidth), height: Double(profile.key.panelHeight))
    smoothingLength = smoothing
    self.curvatureThreshold = curvatureThreshold
    self.extensionHeight = extensionHeight
    let pts = profile.polygon
    guard pts.count >= 4 else { throw NotchedError(.profile, "the contour has fewer than four vertices") }

    shape = try ContourCurvature(pts, smoothing: smoothing, threshold: curvatureThreshold)
    let top = shape.topEdge
    topEdge = top
    curve = shape.curve
    var region = shape.curve
    if let top, profile.resolvedCutout.kind != .hole {
      region.append(Point(x: top.lowerBound, y: -extensionHeight))
      region.append(Point(x: top.upperBound, y: -extensionHeight))
    }
    self.region = region
    boundary = Boundary(loops: [region])
  }

  // MARK: differential geometry

  public func point(at s: Double) -> Point<PanelPixels> { shape.point(at: s) }
  /// The unit tangent, in contour order.
  public func tangent(at s: Double) -> Vector<PanelPixels> { shape.tangent(at: s) }
  /// The unit normal pointing out of the cut-out.
  public func normal(at s: Double) -> Vector<PanelPixels> { shape.normal(at: s) }
  /// Curvature, px⁻¹: positive where the cut-out is convex, negative where concave.
  public func curvature(at s: Double) -> Double { shape.curvature(at: s) }
  /// The spline's arc length between two parameters.
  public func arcLength(from a: Double, to b: Double) -> Double { shape.arcLength(from: a, to: b) }

  /// The derivation record for a result of `operation` from this contour.
  func derivation(_ operation: String, _ parameters: [String: JSONValue]) -> Derivation {
    var p = parameters
    p["smoothing"] = .number(smoothingLength)
    p["extension"] = .number(extensionHeight)
    return Derivation(profile: profile, operation: operation, parameters: p)
  }
}
