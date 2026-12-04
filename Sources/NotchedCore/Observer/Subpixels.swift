// The panel's subpixels: each pixel is three vertical stripes, red, green, and blue in a stated order, each lit only
// over an aperture inside a black matrix. The observer judges light, so what an edge hides is the luminance-weighted
// share of the apertures behind it, not the share of the pixel's area. A hardware edge one third of the way into a
// pixel from the left hides the leftmost stripe, which is red (about 23% of the light) on an RGB panel, not a third.
//
// Unverified unless a panel description says a photo verified the stripe order (`PanelSubpixelLayout`); the aperture
// sizes and that the display's colour profile drives the panel's own primaries with no mixing stay assumed. The
// session header records the layout a session assumed; the panel description, not the header's `verified` flag,
// decides the status (`observerStatusCaps`).
import Foundation

public struct SubpixelLayout: Equatable, Sendable {
  public enum Order: String, Sendable, CaseIterable {
    /// Red, green, blue from left to right.
    case rgb = "RGB"
    case bgr = "BGR"
  }

  public var order: Order
  /// Luminance weights of the red, green, and blue channels, summing to 1.
  public var weights: [Double]
  /// The lit share of each stripe's width, and of the pixel's height; the rest is black matrix.
  public var apertureWidth: Double
  public var apertureHeight: Double
  /// Written by every session as false and ignored by the status rules: a panel description states verification.
  public var verified: Bool

  public init(order: Order, weights: [Double], apertureWidth: Double, apertureHeight: Double, verified: Bool) {
    self.order = order
    self.weights = weights
    self.apertureWidth = apertureWidth
    self.apertureHeight = apertureHeight
    self.verified = verified
  }

  /// The layout sessions assume: RGB vertical stripes, Display P3 luminance weights, apertures 80% of each stripe's
  /// width and 90% of the pixel's height. Unverified unless a panel description says a photo verified the order.
  public static let assumed = SubpixelLayout(
    order: .rgb, weights: [0.228_974_6, 0.691_738_5, 0.079_286_9], apertureWidth: 0.8, apertureHeight: 0.9,
    verified: false)

  /// The pixel as one evenly lit square: shares of light equal shares of area.
  public static let uniform = SubpixelLayout(
    order: .rgb, weights: [1.0 / 3, 1.0 / 3, 1.0 / 3], apertureWidth: 1, apertureHeight: 1, verified: false)

  /// The name a panel description gives this stripe order: `rgb-stripe` or `bgr-stripe`; nil for the evenly lit pixel
  /// (apertures filling the pixel), which has no stripes to name. Read from the apertures, not by comparing with
  /// `uniform`, because a log writes its weights to three decimals.
  var panelLayoutName: String? {
    if apertureWidth >= 1 && apertureHeight >= 1 { return nil }
    return order == .rgb ? PanelSubpixelLayout.rgbStripe : PanelSubpixelLayout.bgrStripe
  }

  /// The stripe position (0 leftmost) of channel `c` (0 red, 1 green, 2 blue).
  public func position(_ c: Int) -> Int { order == .rgb ? c : 2 - c }

  /// Channel `c`'s lit rectangle in pixel (i, j).
  public func aperture(_ c: Int, _ i: Int, _ j: Int) -> Rect<PanelPixels> {
    let q = Double(position(c))
    let w = apertureWidth / 3
    let h = apertureHeight
    return Rect(
      x: Double(i) + (q + 0.5) / 3 - w / 2, y: Double(j) + 0.5 - h / 2, width: w, height: h)
  }

  var json: JSONValue {
    .object([
      "order": .string(order.rawValue), "weights": .array(weights.map(JSONValue.number)),
      "apertureWidth": .number(apertureWidth), "apertureHeight": .number(apertureHeight), "verified": .bool(verified),
    ])
  }

  static func decode(_ v: JSONValue) throws -> SubpixelLayout {
    guard let order = v["order"]?.stringValue.flatMap(Order.init(rawValue:)),
      let w = v["weights"]?.arrayValue?.compactMap(\.doubleValue), w.count == 3,
      let aw = v["apertureWidth"]?.doubleValue, let ah = v["apertureHeight"]?.doubleValue,
      let verified = v["verified"]?.boolValue, aw > 0, aw <= 1, ah > 0, ah <= 1
    else { throw NotchedError(.file, "trial log: bad subpixel layout") }
    return SubpixelLayout(order: order, weights: w, apertureWidth: aw, apertureHeight: ah, verified: verified)
  }
}

/// The area of `polygon` inside `r`, by clipping.
func areaInside(_ polygon: [Point<PanelPixels>], _ r: Rect<PanelPixels>) -> Double {
  abs(signedArea(clipPolygon(polygon, to: r)))
}

/// The light a set of pixels emits past an occluder: for each pixel, each channel's level times its luminance
/// weight times the share of its aperture the occluder leaves open. `levels` holds red, green, and blue per pixel of
/// `bounds`, row-major. A full white pixel with nothing over it emits 1.
public func emittedLight(
  _ levels: [[Double]], bounds: PixelRect, layout: SubpixelLayout, occluder: [Point<PanelPixels>]? = nil
) -> Double {
  // the occluder cut to the bounds once, so each aperture clips a small polygon
  let box = Rect<PanelPixels>(
    x: Double(bounds.x) - 1, y: Double(bounds.y) - 1, width: Double(bounds.width) + 2, height: Double(bounds.height) + 2
  )
  let local = occluder.map { clipPolygon($0, to: box) }
  var total = 0.0
  for j in 0..<bounds.height {
    for i in 0..<bounds.width {
      let lv = levels[j * bounds.width + i]
      for c in 0..<3 where lv[c] > 0 {
        var open = 1.0
        if let local, !local.isEmpty {
          let a = layout.aperture(c, bounds.x + i, bounds.y + j)
          open = 1 - areaInside(local, a) / (a.width * a.height)
        }
        total += layout.weights[c] * lv[c] * open
      }
    }
  }
  return total
}

/// `polygon` cut to the rectangle (Sutherland–Hodgman); empty when nothing is left.
public func clipPolygon(_ polygon: [Point<PanelPixels>], to r: Rect<PanelPixels>) -> [Point<PanelPixels>] {
  var pts = polygon
  let planes: [(Point<PanelPixels>) -> Double] = [
    { $0.x - r.minX }, { r.maxX - $0.x }, { $0.y - r.minY }, { r.maxY - $0.y },
  ]
  for inside in planes {
    guard !pts.isEmpty else { break }
    var out: [Point<PanelPixels>] = []
    for i in pts.indices {
      let a = pts[i]
      let b = pts[(i + 1) % pts.count]
      let da = inside(a)
      let db = inside(b)
      if da >= 0 { out.append(a) }
      if (da >= 0) != (db >= 0) {
        let t = da / (da - db)
        out.append(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
      }
    }
    pts = out
  }
  return pts.count >= 3 ? pts : []
}
