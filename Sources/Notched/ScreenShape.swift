// Notched: one product and one call for apps. `ScreenShape` is a screen's cut-out in points, labelled with how far to
// trust it, from the most trusted published profile or the rectangle macOS reports. This file is the portable part,
// which builds on Linux; ScreenShapeMac.swift adds `NSScreen`, `CGPath`, layers, screenshots, and changes on macOS.
import Foundation
import NotchedCore
import NotchedDesign
import NotchedProfiles

/// A screen's cut-out: its outline in points, how far to trust it, and the profile it comes from.
///
/// Never nil for a real screen: without a profile the outline is the rectangle macOS reports, labelled
/// `systemReported`, and a screen with no cut-out has `cutout == .none` and empty geometry. Geometry is in points, from
/// the screen's top-left corner, y down; pixels appear only in the screenshot calls.
public struct ScreenShape: Sendable, Equatable {
  /// What the screen has cut out of it.
  public enum Cutout: String, Sendable {
    case none, notch, hole
  }

  /// How far the outline can be trusted. Ordered: `systemReported` < `seed` < `measured`, and among measurements the
  /// smaller error is the more trusted.
  public enum Trust: Sendable, Equatable, Comparable {
    /// The rectangle macOS reports: never the real outline.
    case systemReported
    /// A starting point, such as a hand fit: not a measurement.
    case seed
    /// A measured profile, with its largest 95% contour error in panel pixels (0 when it states none).
    case measured(errorPixels: Double)

    public static func < (a: Trust, b: Trust) -> Bool {
      switch (a, b) {
      case (.measured(let x), .measured(let y)): return x > y
      default: return a.rank < b.rank
      }
    }

    private var rank: Int {
      switch self {
      case .systemReported: return 0
      case .seed: return 1
      case .measured: return 2
      }
    }
  }

  public let cutout: Cutout
  public let trust: Trust
  /// The profile the outline comes from; nil for the reported rectangle or no cut-out.
  public let profileID: String?
  /// The digest of that profile, for reproducible screenshots; nil when `profileID` is.
  public let profileDigest: String?
  /// The screen's size in points.
  public let size: CGSize

  let geometry: DisplayGeometry
  let outline: Outline?

  enum Outline: Sendable, Equatable {
    case profile(Profile)
    case rectangle(Rect<PanelPixels>)
  }

  /// The shape of a display with `key` in the mode `geometry`: the most trusted notch profile among `profiles` for
  /// that key at `measured` or better, a seed when `allowSeed` and no measured profile exists, else the rectangle
  /// `reportedNotch` gives; no cut-out when the display reports none.
  package init(
    key: ProfileKey, geometry: DisplayGeometry, reportedNotch: Rect<DisplayPoints>?, profiles: [Profile],
    allowSeed: Bool
  ) {
    self.geometry = geometry
    size = CGSize(width: geometry.pointWidth, height: geometry.pointHeight)
    let notchProfiles = profiles.filter { $0.resolvedCutout.kind == .notch }
    let chosen =
      reportedNotch == nil
      ? nil
      : mostTrusted(
        notchProfiles.filter { $0.status.isAuthoritative || (allowSeed && $0.status == .seed) }, for: key)
    if let chosen, (try? NotchContour(profile: chosen)) != nil {
      outline = .profile(chosen)
      cutout = .notch
      profileID = chosen.id
      profileDigest = chosen.digest
      trust =
        chosen.status == .seed
        ? .seed
        : .measured(
          errorPixels: max(chosen.error.contourMax95Straight ?? 0, chosen.error.contourMax95Corner ?? 0))
      return
    }
    profileID = nil
    profileDigest = nil
    trust = .systemReported
    let panel = Rect<PanelPixels>(x: 0, y: 0, width: Double(geometry.panelWidth), height: Double(geometry.panelHeight))
    if let rect = reportedCutoutRectangle(notch: reportedNotch, geometry: geometry),
      let fitted = try? TopEdgeRectangle(rect, panel: panel)
    {
      outline = .rectangle(fitted.rect)
      cutout = .notch
    } else {
      outline = nil
      cutout = .none
    }
  }

  /// The shape of a model's built-in display from the published profiles and model catalogue, with no screen: for CI,
  /// tests, and Linux. `mode` is the framebuffer size in pixels (default: the panel's own), at 2 pixels per point.
  ///
  /// Nil for an identifier the catalogue and the profiles do not know, and for a model with a notch that no profile
  /// gives the outline of (there is no reported rectangle without a screen). A model the catalogue lists without a
  /// cut-out has `cutout == .none`.
  public static func model(_ id: String, mode: CGSize? = nil, allowSeed: Bool = true) -> ScreenShape? {
    let profiles = BundledProfiles.all.filter { $0.key.modelIdentifier == id && $0.resolvedCutout.kind == .notch }
    let usable = profiles.filter { $0.status.isAuthoritative || (allowSeed && $0.status == .seed) }
    if let best = mostTrusted(usable) {
      let geometry = modelGeometry(panelWidth: best.key.panelWidth, panelHeight: best.key.panelHeight, mode: mode)
      return ScreenShape(
        key: best.key, geometry: geometry, reportedNotch: best.fingerprint.reportedNotch, profiles: usable,
        allowSeed: allowSeed)
    }
    guard let entry = BundledCatalogue.catalogue?.model(id), let panel = entry.panel,
      entry.expectedCutout?.kind == .noCutout
    else { return nil }
    let key = ProfileKey(
      modelIdentifier: id, panelWidth: panel.width, panelHeight: panel.height, displayVendor: 0, displayProduct: 0)
    return ScreenShape(
      key: key, geometry: modelGeometry(panelWidth: panel.width, panelHeight: panel.height, mode: mode),
      reportedNotch: nil, profiles: [], allowSeed: allowSeed)
  }

  private static func modelGeometry(panelWidth: Int, panelHeight: Int, mode: CGSize?) -> DisplayGeometry {
    let width = mode.map { Int($0.width.rounded()) } ?? panelWidth
    let height = mode.map { Int($0.height.rounded()) } ?? panelHeight
    return DisplayGeometry(
      panelWidth: panelWidth, panelHeight: panelHeight, framebufferWidth: width, framebufferHeight: height,
      pointWidth: Double(width) / 2, pointHeight: Double(height) / 2)
  }

  /// Panel pixels per point, horizontally.
  private var pixelsPerPoint: Double { Double(geometry.panelWidth) / geometry.pointWidth }

  private var panel: Rect<PanelPixels> {
    Rect(x: 0, y: 0, width: Double(geometry.panelWidth), height: Double(geometry.panelHeight))
  }

  /// The outline grown by `outset` points (shrunk when negative), in points; nil with no cut-out, or when the offset
  /// cannot be made (such as shrinking past the outline).
  func outlinePath(outset: Double) -> DesignPath<DisplayPoints>? {
    guard let outline else { return nil }
    let distance = outset * pixelsPerPoint
    let path: DesignPath<PanelPixels>?
    switch outline {
    case .profile(let p):
      path = distance == 0 ? DesignPath(loops: [p.polygon]) : try? NotchContour(profile: p).offset(distance).path
    case .rectangle(let r):
      let shape = try? TopEdgeRectangle(r, panel: panel)
      path = distance == 0 ? shape.map { DesignPath(loops: [$0.corners]) } : try? shape?.offset(distance)
    }
    return path?.transformed(by: geometry.panelToPoints)
  }

  /// The band between the outline grown by `inner` and by `outer` points, in points; nil with no cut-out or out of
  /// range. Fill it with the nonzero rule.
  func ringPath(inner: Double, outer: Double) -> DesignPath<DisplayPoints>? {
    guard let outline, inner < outer else { return nil }
    let k = pixelsPerPoint
    let path: DesignPath<PanelPixels>?
    switch outline {
    case .profile(let p): path = try? NotchContour(profile: p).ring(inner: inner * k, outer: outer * k).path
    case .rectangle(let r): path = try? TopEdgeRectangle(r, panel: panel).ring(inner: inner * k, outer: outer * k)
    }
    return path?.transformed(by: geometry.panelToPoints)
  }

  /// The outline grown by `outset` points as closed polygons in points, from the screen's top-left, y down; curves are
  /// flattened. Empty with no cut-out, or when the offset cannot be made.
  public func notchOutline(outset: CGFloat = 0) -> [[CGPoint]] {
    outlinePath(outset: Double(outset)).map(polygons) ?? []
  }

  /// The ring between the outline grown by `inner` and by `outer` points, as closed polygons in points (nonzero fill).
  /// Empty with no cut-out, or when the distances are out of range.
  public func notchRingOutline(inner: CGFloat, outer: CGFloat) -> [[CGPoint]] {
    ringPath(inner: Double(inner), outer: Double(outer)).map(polygons) ?? []
  }

  /// The outline's bounding rectangle in AppKit global coordinates (origin at the main display's bottom-left, y up), for
  /// a window frame; `.zero` with no cut-out.
  public var notchRect: CGRect {
    guard let bounds = outlinePath(outset: 0)?.transformed(by: geometry.pointsToGlobal).bounds else { return .zero }
    return CGRect(x: bounds.x, y: bounds.y, width: bounds.width, height: bounds.height)
  }

  /// The share of each pixel of a screenshot of the whole screen at `width` × `height` pixels that the cut-out hides,
  /// as 8-bit alpha (255 = hidden), row-major from the top-left. All zero with no cut-out.
  public func coverageAlpha(width: Int, height: Int) -> [UInt8] {
    guard width > 0, height > 0 else { return [] }
    var bytes = [UInt8](repeating: 0, count: width * height)
    switch outline {
    case nil: break
    case .profile(let p):
      guard let raster = try? coverageRaster(p, mode: DisplayMode(width: width, height: height)) else { break }
      let b = raster.bounds
      for y in max(0, b.y)..<min(height, b.maxY) {
        for x in max(0, b.x)..<min(width, b.maxX) {
          bytes[y * width + x] = UInt8((raster.value(x: x, y: y) * 255).rounded())
        }
      }
    case .rectangle(let r):
      let sx = Double(width) / Double(geometry.panelWidth)
      let sy = Double(height) / Double(geometry.panelHeight)
      let x0 = r.minX * sx
      let x1 = r.maxX * sx
      let y0 = r.minY * sy
      let y1 = r.maxY * sy
      for y in max(0, Int(y0.rounded(.down)))..<min(height, Int(y1.rounded(.up))) {
        let h = min(y1, Double(y + 1)) - max(y0, Double(y))
        for x in max(0, Int(x0.rounded(.down)))..<min(width, Int(x1.rounded(.up))) {
          let w = min(x1, Double(x + 1)) - max(x0, Double(x))
          if w > 0 && h > 0 { bytes[y * width + x] = UInt8((min(1, w * h) * 255).rounded()) }
        }
      }
    }
    return bytes
  }
}

/// The closed polygons of `path`, cubic curves flattened to 8 segments each.
private func polygons<Space: CoordinateSpace>(_ path: DesignPath<Space>) -> [[CGPoint]] {
  var loops: [[CGPoint]] = []
  var current: [CGPoint] = []
  for element in path.elements {
    switch element {
    case .move(let p):
      if !current.isEmpty { loops.append(current) }
      current = [CGPoint(x: p.x, y: p.y)]
    case .line(let p): current.append(CGPoint(x: p.x, y: p.y))
    case .cubic(let c1, let c2, let p):
      guard let start = current.last else { continue }
      for i in 1...8 {
        let t = Double(i) / 8
        let u = 1 - t
        let x = u * u * u * Double(start.x) + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * p.x
        let y = u * u * u * Double(start.y) + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * p.y
        current.append(CGPoint(x: x, y: y))
      }
    case .close:
      if !current.isEmpty { loops.append(current) }
      current = []
    }
  }
  if !current.isEmpty { loops.append(current) }
  return loops
}
