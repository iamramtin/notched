// Notch: a display's notch in one value. The outline comes from the most trusted profile measured or better, or is
// the rectangle macOS reports when there is none, and the value knows where it lies on screen. A caller may opt in to
// a seed, such as a hand fit; its status then stays `seed`.
import CoreGraphics
import Foundation
import NotchedCore
import NotchedDesign
import NotchedProfiles

/// A display's notch: its outline in panel pixels, how far to trust it, and where it lies on screen.
///
/// The outline comes from the most trusted profile for the display at `measured` or better. Without one it is the
/// rectangle macOS reports, with status `reported`. A `seed` is never presented as the real outline: a seed for the
/// display is kept apart, in `seed`, unless the caller passes `allowSeed`. Then a seed gives the outline when no
/// measured profile exists, and `status` stays `seed`, so every result still says it is not authoritative.
public struct Notch: Sendable {
  /// The display the notch is on.
  public let display: DisplayFacts
  /// The profile the outline comes from: measured or better, or a seed when `allowSeed` was passed and no measured
  /// profile exists; nil when the outline is the reported rectangle.
  public let profile: Profile?
  /// The most trusted seed for the display, if any. Gives the outline only when `profile` is that seed.
  public let seed: Profile?
  /// The profile's status, or `reported` when the outline is the reported rectangle.
  public let status: ProfileStatus
  /// The outline, in panel pixels: the profile's contour, or the reported rectangle.
  public let outline: DesignPath<PanelPixels>
  /// The outline's bounding rectangle, in panel pixels.
  public let bounds: Rect<PanelPixels>
  /// The profile the design operations work on: `profile`, or the reported rectangle as a profile of status
  /// `reported`.
  let shape: Profile

  /// The notch on `display`, from the most trusted of `profiles` for it; nil when the display reports no notch, or
  /// the outline is empty, as from a profile that was never validated. Profiles for other displays are ignored, and
  /// seeds give the outline only with `allowSeed`, and only when no measured profile exists.
  public init?(display: DisplayFacts, profiles: [Profile], allowSeed: Bool = false) {
    guard let reported = display.fingerprint.reportedNotch, let pointsToPanel = display.geometry.panelToPoints.inverse
    else { return nil }
    let measured = mostTrusted(
      profiles.filter { $0.status.isAuthoritative || (allowSeed && $0.status == .seed) }, for: display.key)
    guard let shape = try? measured ?? reportedProfile(pointsToPanel.apply(reported), display: display),
      let bounds = DesignPath(loops: [shape.polygon]).bounds
    else { return nil }
    self.display = display
    profile = measured
    seed = mostTrusted(profiles.filter { $0.status == .seed }, for: display.key)
    status = shape.status
    self.shape = shape
    outline = DesignPath(loops: [shape.polygon])
    self.bounds = bounds
  }

  /// Notched Measure's and NotchFit's seeds folder, `~/Library/Application Support/Notched Measure/seeds`.
  public static var seedsFolder: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Notched Measure", isDirectory: true).appendingPathComponent("seeds", isDirectory: true)
  }

  /// The valid profiles in `folder` that are current seeds: `<model>-<width>x<height>.previous.json` copies are left
  /// out, since they are the seed a newer one replaced.
  public static func currentSeeds(in folder: URL) -> [Profile] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    return names.sorted().filter { $0.hasSuffix(".json") && !$0.hasSuffix(".previous.json") }.compactMap {
      try? loadProfile(atPath: folder.appendingPathComponent($0).path)
    }.filter { $0.status == .seed }
  }

  /// The notch on the built-in display, from the profiles published with Notched and any valid profiles in
  /// `extraProfiles`; nil when no built-in display is active or it reports no notch.
  ///
  /// With `allowSeed`, the seeds in `seedsFolder` join the profiles, and the most trusted seed gives the outline when
  /// no measured profile exists. The newest seed wins among seeds of equal status.
  @MainActor
  public static func builtIn(extraProfiles: URL? = nil, allowSeed: Bool = false, seedsFolder: URL? = nil) -> Notch? {
    guard let display = activeDisplayFacts().first(where: \.isBuiltIn) else { return nil }
    let extra = extraProfiles.map { validProfiles(in: $0.path) } ?? []
    let seeds = allowSeed ? currentSeeds(in: seedsFolder ?? Self.seedsFolder) : []
    return Notch(display: display, profiles: seeds + extra + BundledProfiles.all, allowSeed: allowSeed)
  }

  /// The outline prepared for `NotchedDesign`: clearance, smooth unions, and fits. Its results carry `status`.
  public func contour() throws -> NotchContour { try NotchContour(profile: shape) }

  /// The outline grown by `distance` panel pixels, or shrunk when negative, clipped to the panel.
  public func offset(_ distance: Double) throws -> DesignPath<PanelPixels> { try contour().offset(distance).path }

  /// The band between the outline grown by `inner` and by `outer` panel pixels (inner < outer), clipped to the
  /// panel: a stroke around the notch. Fill it with the nonzero rule.
  public func ring(_ inner: Double, _ outer: Double) throws -> DesignPath<PanelPixels> {
    try contour().ring(inner: inner, outer: outer).path
  }

  /// `bounds` grown by `padding` panel pixels on each side and cut to the panel: the part of the panel a view over the
  /// notch shows, for `DesignShape(_:frame:)`. Its top edge is the panel's.
  public func frame(padding: Double = 0) -> Rect<PanelPixels> {
    let g = display.geometry
    let x0 = max(0, bounds.minX - padding)
    let y0 = max(0, bounds.minY - padding)
    let x1 = min(Double(g.panelWidth), bounds.maxX + padding)
    let y1 = min(Double(g.panelHeight), bounds.maxY + padding)
    return Rect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
  }

  /// `frame(padding:)` in AppKit global coordinates (origin at the main display's bottom-left, y up): the frame for a
  /// window over the notch, whose content shows exactly that part of the panel.
  public func screenRect(padding: Double = 0) -> CGRect {
    let r = display.geometry.panelToGlobal.apply(frame(padding: padding))
    return CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
  }
}

/// The reported rectangle, cut to the panel, as a valid sealed profile of status `reported`, so the design operations
/// accept it: clockwise as seen on the panel from its top-left corner, its edges sampled closer than the format's
/// largest spacing allows even after rounding to the format's 0.001 px. Its vertices' sigma is 0: the rectangle is
/// exactly what macOS reports, and its status says it is not the real outline.
func reportedProfile(_ rect: Rect<PanelPixels>, display: DisplayFacts) throws -> Profile {
  let w = Double(display.key.panelWidth)
  let h = Double(display.key.panelHeight)
  let x0 = min(max(rect.minX, 0), w)
  let x1 = min(max(rect.maxX, 0), w)
  let y0 = min(max(rect.minY, 0), h)
  let y1 = min(max(rect.maxY, 0), h)
  guard x1 > x0, y1 > y0 else { throw NotchedError(.display, "the reported notch lies outside the panel") }
  let corners = [Point<PanelPixels>(x: x0, y: y0), Point(x: x1, y: y0), Point(x: x1, y: y1), Point(x: x0, y: y1)]
  var contour: [ContourVertex] = []
  for (k, a) in corners.enumerated() {
    let b = corners[(k + 1) % corners.count]
    let steps = max(1, Int((a.distance(to: b) / (maximumContourSpacing - 0.002)).rounded(.up)))
    for i in 0..<steps {
      let t = Double(i) / Double(steps)
      contour.append(
        ContourVertex(x: thousandths(a.x + (b.x - a.x) * t), y: thousandths(a.y + (b.y - a.y) * t), sigma: 0))
    }
  }
  return try Profile(
    id: "reported-" + display.key.modelIdentifier, key: display.key, fingerprint: display.fingerprint,
    contour: contour, status: .reported, scope: .device
  ).sealed()
}

private func thousandths(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
