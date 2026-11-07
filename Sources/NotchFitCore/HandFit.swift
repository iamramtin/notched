// HandFit: the five numbers a person sets, and the limits they keep to. Every value applies to both sides of the
// centre line, which is fixed at the middle of the panel.
import Foundation
import NotchedCore
import NotchedDesign

/// The tool's version, recorded as a hand-fit measurement's version.
public let notchFitVersion = "0.1.0"

/// A hand fit of the notch on one panel. Values are whole pixels as the keys and the pointer set them.
public struct HandFit: Equatable, Sendable {
  public let panelWidth: Int
  public let panelHeight: Int
  /// From the centre line to a side, px.
  public private(set) var halfWidth: Double
  public private(set) var depth: Double
  /// The lower corners' radii, px. Equal while `circular`.
  public private(set) var cornerX: Double
  public private(set) var cornerY: Double
  /// Whether the corner radii are linked into one.
  public private(set) var circular: Bool
  /// The quarter-round shoulder's radius, px; 0 is the minimum.
  public private(set) var shoulder: Double
  /// The lower corners' squareness: 2 is round, larger is squarer, in tenths.
  public private(set) var exponent: Double

  /// The centre line's x, panel px: fixed at the middle of the panel.
  public var centre: Double { Double(panelWidth) / 2 }
  /// The distance between the sides, px.
  public var width: Double { 2 * halfWidth }
  public var left: Double { centre - halfWidth }
  public var right: Double { centre + halfWidth }

  /// The shape the values describe.
  public var shape: NotchShape {
    NotchShape(
      centre: centre, halfWidth: halfWidth, depth: depth, cornerX: cornerX, cornerY: cornerY, shoulder: shoulder,
      exponent: exponent)
  }

  /// A fit with the given box and no corners or shoulders, kept within the limits.
  public init(panelWidth: Int, panelHeight: Int, halfWidth: Double, depth: Double) {
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    self.halfWidth = halfWidth
    self.depth = depth
    cornerX = 0
    cornerY = 0
    circular = true
    shoulder = 0
    exponent = Self.roundExponent
    clamp()
  }

  public static let roundExponent = 2.0
  public static let exponentRange = 2.0...6.0

  // MARK: limits

  /// The widest half-width: the shoulder must stay on the panel.
  public var maximumHalfWidth: Double { (centre - shoulder).rounded(.down) }
  public var maximumDepth: Double { Double(panelHeight) }
  /// The largest x radius: the corner may not pass the centre line.
  public var maximumCornerX: Double { halfWidth }
  /// The largest y radius: below the shoulder's end, as NotchedDesign's fit model requires.
  public var maximumCornerY: Double { depth - shoulder }
  /// The largest radius while circular.
  public var maximumCircularCorner: Double { min(maximumCornerX, maximumCornerY) }
  /// The largest shoulder: half the depth, and clear of the lower corners.
  public var maximumShoulder: Double { max(0, min(depth / 2, depth - cornerY)) }

  /// Brings every value into its limits; the box first, then what hangs from it.
  private mutating func clamp() {
    depth = min(max(depth.rounded(), 1), maximumDepth)
    shoulder = min(max(shoulder.rounded(), 0), depth / 2)
    halfWidth = min(max(halfWidth.rounded(), 1), maximumHalfWidth)
    cornerX = min(max(cornerX.rounded(), 0), maximumCornerX)
    cornerY = min(max(cornerY.rounded(), 0), maximumCornerY)
    if circular {
      let r = min(max(cornerX, cornerY), maximumCircularCorner)
      cornerX = r
      cornerY = r
    }
    shoulder = min(shoulder, maximumShoulder)
  }

  // MARK: setters

  public mutating func setHalfWidth(_ value: Double) {
    halfWidth = value
    clamp()
  }

  public mutating func setDepth(_ value: Double) {
    depth = value
    clamp()
  }

  /// Sets the x radius; while circular, both radii.
  public mutating func setCornerX(_ value: Double) {
    cornerX = value
    if circular { cornerY = value }
    clamp()
  }

  /// Sets the y radius; while circular, both radii.
  public mutating func setCornerY(_ value: Double) {
    cornerY = value
    if circular { cornerX = value }
    clamp()
  }

  /// Sets both radii to one value and links them.
  public mutating func setCircularCorner(_ value: Double) {
    circular = true
    cornerX = value
    cornerY = value
    clamp()
  }

  /// Links the radii into the larger of the two, or unlinks them keeping their values.
  public mutating func toggleCircular() {
    circular.toggle()
    clamp()
  }

  /// Sets the shoulder, stopping at 0 and at `maximumShoulder`.
  public mutating func setShoulder(_ value: Double) {
    shoulder = min(max(value.rounded(), 0), maximumShoulder)
  }

  /// Sets the corners' squareness, in tenths within `exponentRange`.
  public mutating func setExponent(_ value: Double) {
    let tenths = (value * 10).rounded() / 10
    exponent = min(max(tenths, Self.exponentRange.lowerBound), Self.exponentRange.upperBound)
  }

  // MARK: start

  /// The box NotchFit starts from when no seed exists: the reported width and depth, recentred on the panel's centre
  /// line. `reported` is the rectangle macOS reports, in points; `scale` converts to panel px.
  public static func start(
    panelWidth: Int, panelHeight: Int, reported: Rect<DisplayPoints>, scale: Double
  ) -> HandFit {
    HandFit(
      panelWidth: panelWidth, panelHeight: panelHeight, halfWidth: (reported.width * scale / 2).rounded(),
      depth: (reported.maxY * scale).rounded())
  }

  /// The fit an existing seed describes: its two-radius model fitted to the contour, recentred on the panel's centre
  /// line, with circular corners. Nil when the seed's contour does not suit the model.
  public static func start(from seed: Profile) -> HandFit? {
    guard let contour = try? NotchContour(profile: seed), let fit = try? contour.fitModel(.twoRadius) else {
      return nil
    }
    let m = fit.model
    var out = HandFit(
      panelWidth: seed.key.panelWidth, panelHeight: seed.key.panelHeight, halfWidth: ((m.right - m.left) / 2).rounded(),
      depth: m.depth.rounded())
    out.setCircularCorner(m.cornerRadius)
    out.setShoulder(m.shoulderRadius)
    return out
  }

  /// The values with the box set back to `start`'s, and what hangs from it kept within the limits.
  public func resettingBox(to start: HandFit) -> HandFit {
    var out = self
    out.halfWidth = start.halfWidth
    out.depth = start.depth
    out.clamp()
    return out
  }
}
