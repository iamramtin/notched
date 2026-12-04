import CoreGraphics
import Foundation
import NotchedCore
import NotchedDesign
import NotchedMac
import NotchedTestSupport
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The synthetic seed vector: a 368×64 px notch at x 1328 on a 3024×1964 panel, key Test1,1. Not a measurement of any
/// device.
private func syntheticSeed() throws -> Profile {
  try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
}

/// `profile` promoted to `status` in memory, with the fields that status needs, and sealed again. For tests only:
/// the geometry is the synthetic seed's, not a measurement.
private func promoted(_ profile: Profile, to status: ProfileStatus, id: String) throws -> Profile {
  var p = profile
  p.id = id
  p.status = status
  p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
  p.measurements = [
    Measurement(method: .edgeIntegration, version: "0.0.0", date: "2026-11-04", contributor: "test"),
    Measurement(method: .photometry, version: "0.0.0", date: "2026-11-05", contributor: "test"),
  ]
  p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  return try p.sealed()
}

/// A built-in display with the synthetic profile's key: a 3024×1964 panel, by default at its native mode of
/// 1512×982 pt with the main display's origin, reporting a 184×32 pt notch at x 664 pt (1328 px).
private func display(
  framebuffer: (Int, Int) = (3024, 1964), points: (Double, Double) = (1512, 982),
  origin: Point<GlobalPoints> = Point(x: 0, y: 0),
  notch: Rect<DisplayPoints>? = Rect(x: 664, y: 0, width: 184, height: 32), product: Int = 41227
) -> DisplayFacts {
  let geometry = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: framebuffer.0, framebufferHeight: framebuffer.1,
    pointWidth: points.0, pointHeight: points.1, globalOrigin: origin)
  return DisplayFacts(
    displayID: 1, isMain: origin == Point(x: 0, y: 0), isBuiltIn: true, name: "Test display",
    key: ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: product),
    fingerprint: Fingerprint(reportedNotch: notch, scale: geometry.scale), geometry: geometry)
}

private func close(_ a: Rect<PanelPixels>?, _ b: Rect<PanelPixels>, within tolerance: Double) -> Bool {
  guard let a else { return false }
  return abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance && abs(a.width - b.width) <= tolerance
    && abs(a.height - b.height) <= tolerance
}

private func close(_ a: CGRect, _ b: CGRect, within tolerance: Double = 1e-9) -> Bool {
  abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance && abs(a.width - b.width) <= tolerance
    && abs(a.height - b.height) <= tolerance
}

/// Every point of `path`, in order.
private func points(_ path: DesignPath<PanelPixels>) -> [Point<PanelPixels>] {
  path.elements.compactMap {
    switch $0 {
    case .move(let p), .line(let p): return p
    default: return nil
    }
  }
}

/// The reported notch of `display()`, in panel pixels: 184×32 pt at x 664 pt, at 2 px per point.
private let reportedPanelRect = Rect<PanelPixels>(x: 1328, y: 0, width: 368, height: 64)

@Suite struct NotchTests {
  @Test func aMeasuredProfileGivesItsOutline() throws {
    let seed = try syntheticSeed()
    let measured = try promoted(seed, to: .measured, id: "synthetic-measured")
    let notch = try #require(Notch(display: display(), profiles: [seed, measured]))
    #expect(notch.status == .measured)
    #expect(notch.profile?.id == measured.id)
    #expect(notch.seed?.id == seed.id)
    #expect(notch.outline == DesignPath(loops: [measured.polygon]))
    #expect(notch.bounds == Rect(x: 1328, y: 0, width: 368, height: 64))
  }

  @Test func theMostTrustedProfileGivesTheOutline() throws {
    let seed = try syntheticSeed()
    let measured = try promoted(seed, to: .measured, id: "synthetic-measured")
    let corroborated = try promoted(seed, to: .corroborated, id: "synthetic-corroborated")
    for profiles in [[measured, corroborated], [corroborated, measured]] {
      let notch = try #require(Notch(display: display(), profiles: profiles))
      #expect(notch.status == .corroborated)
      #expect(notch.profile?.id == corroborated.id)
    }
  }

  /// A seed is never presented as the real outline: the notch is the reported rectangle, and the seed is kept apart.
  @Test func onlyASeedGivesTheReportedRectangle() throws {
    let seed = try syntheticSeed()
    let notch = try #require(Notch(display: display(), profiles: [seed]))
    #expect(notch.status == .reported)
    #expect(notch.profile == nil)
    #expect(notch.seed?.id == seed.id)
    #expect(notch.bounds == reportedPanelRect)
    #expect(notch.outline != DesignPath(loops: [seed.polygon]))
    let r = reportedPanelRect
    for p in points(notch.outline) {
      let onEdge = p.x == r.minX || p.x == r.maxX || p.y == r.minY || p.y == r.maxY
      #expect(onEdge && p.x >= r.minX && p.x <= r.maxX && p.y >= r.minY && p.y <= r.maxY, "\(p)")
    }
  }

  /// With `allowSeed` a seed gives the outline, and its status says so.
  @Test func aSeedGivesItsOutlineOnlyWhenAllowed() throws {
    let seed = try syntheticSeed()
    let notch = try #require(Notch(display: display(), profiles: [seed], allowSeed: true))
    #expect(notch.status == .seed)
    #expect(notch.profile?.id == seed.id && notch.seed?.id == seed.id)
    #expect(notch.outline == DesignPath(loops: [seed.polygon]))
    #expect(notch.status.isAuthoritative == false)
    #expect(Notch(display: display(), profiles: [seed], allowSeed: false)?.status == .reported)
  }

  /// A measured profile still wins, and the newest seed wins among seeds.
  @Test func aMeasuredProfileBeatsASeedAndTheNewestSeedWins() throws {
    let seed = try syntheticSeed()
    let measured = try promoted(seed, to: .measured, id: "synthetic-measured")
    #expect(Notch(display: display(), profiles: [seed, measured], allowSeed: true)?.status == .measured)
    var newer = seed
    newer.id = "newer-seed"
    newer.measurements = [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "test")]
    newer = try newer.sealed()
    let notch = try #require(Notch(display: display(), profiles: [seed, newer], allowSeed: true))
    #expect(notch.profile?.id == "newer-seed")
  }

  /// Seeds come from the folder, and a `.previous.json` copy is never one of them.
  @Test func currentSeedsLeavePreviousCopiesOut() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("seeds-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let seed = try syntheticSeed()
    try Data(try seed.fileBytes()).write(to: folder.appendingPathComponent("Test1,1-3024x1964.json"))
    var old = seed
    old.id = "old-seed"
    try Data(try old.sealed().fileBytes()).write(to: folder.appendingPathComponent("Test1,1-3024x1964.previous.json"))
    try Data("{}".utf8).write(to: folder.appendingPathComponent("Test1,1-3024x1964.probe.json"))
    #expect(Notch.currentSeeds(in: folder).map(\.id) == [seed.id])
    #expect(Notch.currentSeeds(in: folder.appendingPathComponent("missing")).isEmpty)
  }

  /// A hole fit saved beside the seed is a seed-status profile for the same display, and it is never the display's
  /// notch seed: not in `currentSeeds`, so neither `Notch.seed` nor the outline can take it.
  @Test func currentSeedsLeaveHoleFitsOut() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("seeds-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let seed = try syntheticSeed()
    try Data(try seed.fileBytes()).write(to: folder.appendingPathComponent("Test1,1-3024x1964.json"))
    let hole = try loadProfile(
      atPath: packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-hole.json").path)
    #expect(hole.status == .seed && hole.resolvedCutout.kind == .hole)
    try Data(try hole.fileBytes()).write(to: folder.appendingPathComponent("Test1,1-3024x1964.hole.json"))
    try Data(try hole.fileBytes()).write(to: folder.appendingPathComponent("Test1,1-3024x1964.hole.previous.json"))
    #expect(Notch.currentSeeds(in: folder).map(\.id) == [seed.id])
  }

  /// A profile whose cut-out is a hole is never a notch outline, from any source: not as a measured profile, not as an
  /// allowed seed, and not as `Notch.seed`; a notch profile beside it still gives the outline.
  @Test func aHoleProfileIsNeverANotchOutline() throws {
    var hole = try loadProfile(
      atPath: packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-hole.json").path)
    hole.key = display().key
    let holeSeed = try hole.sealed()
    let holeMeasured = try promoted(hole, to: .measured, id: "hole-measured")
    #expect(holeSeed.resolvedCutout.kind == .hole && holeMeasured.resolvedCutout.kind == .hole)
    let alone = try #require(Notch(display: display(), profiles: [holeMeasured, holeSeed], allowSeed: true))
    #expect(alone.source == .reportedGeometry && alone.status == .reported)
    #expect(alone.profile == nil && alone.seed == nil)
    #expect(alone.bounds == reportedPanelRect)
    let measured = try promoted(try syntheticSeed(), to: .measured, id: "synthetic-measured")
    let both = try #require(Notch(display: display(), profiles: [holeMeasured, measured], allowSeed: true))
    #expect(both.profile?.id == measured.id)
  }

  @Test func noProfileGivesTheReportedRectangle() throws {
    let notch = try #require(Notch(display: display(), profiles: []))
    #expect(notch.status == .reported)
    #expect(notch.profile == nil && notch.seed == nil)
    #expect(notch.bounds == reportedPanelRect)
  }

  /// Profiles for another display are never used, however trusted.
  @Test func anotherDisplaysProfilesAreIgnored() throws {
    let measured = try promoted(try syntheticSeed(), to: .validated, id: "synthetic-validated")
    let notch = try #require(Notch(display: display(product: 41228), profiles: [measured, try syntheticSeed()]))
    #expect(notch.status == .reported)
    #expect(notch.profile == nil && notch.seed == nil)
  }

  @Test func aDisplayWithoutAReportedNotchHasNone() throws {
    let measured = try promoted(try syntheticSeed(), to: .measured, id: "synthetic-measured")
    #expect(Notch(display: display(notch: nil), profiles: [measured]) == nil)
  }

  /// A profile that was never validated may have no contour: the notch is then nil, never a crash.
  @Test func anEmptyOutlineGivesNoNotch() throws {
    var empty = try promoted(try syntheticSeed(), to: .measured, id: "synthetic-empty")
    empty.contour = []
    #expect(Notch(display: display(), profiles: [try empty.sealed()]) == nil)
  }

  /// The fallback is reported geometry, not a profile: its source says so, no profile stands behind it, its status is
  /// `reported`, and its outline is not a contour.
  @Test func theFallbackIsReportedGeometry() throws {
    for facts in [
      display(),
      display(framebuffer: (2940, 1912), points: (1470, 956), notch: Rect(x: 643.5, y: 0, width: 183, height: 32)),
    ] {
      let notch = try #require(Notch(display: facts, profiles: []))
      #expect(notch.source == .reportedGeometry)
      #expect(notch.status == .reported && notch.profile == nil)
      #expect(notch.source.rawValue == "reported-geometry")
      let error = try #require(thrownError { _ = try notch.contour() })
      #expect(error.code == .profile && error.message.contains("reported geometry"), "\(error.message)")
      #expect(notch.outline.elements.count == 5, "four corners and a close")
    }
  }

  /// A profile gives `source` profile, whatever its status.
  @Test func aProfileIsTheSourceOfItsOutline() throws {
    let seed = try syntheticSeed()
    let measured = try promoted(seed, to: .measured, id: "synthetic-measured")
    let notch = try #require(Notch(display: display(), profiles: [measured]))
    #expect(notch.source == .profile && notch.status == .measured)
    #expect(try notch.contour().profile == measured)
    let allowed = try #require(Notch(display: display(), profiles: [seed], allowSeed: true))
    #expect(allowed.source == .profile && allowed.status == .seed)
    let kept = try #require(Notch(display: display(), profiles: [seed]))
    #expect(kept.source == .reportedGeometry && kept.seed?.id == seed.id, "a seed kept apart is not the source")
  }

  @Test func ringsAndOffsetsSurroundTheOutline() throws {
    let measured = try promoted(try syntheticSeed(), to: .measured, id: "synthetic-measured")
    for profiles in [[measured], []] {
      let notch = try #require(Notch(display: display(), profiles: profiles))
      let grown = try notch.offset(8)
      #expect(close(grown.bounds, Rect(x: 1320, y: 0, width: 384, height: 72), within: 0.01), "\(notch.status)")
      let ring = try notch.ring(6, 14)
      #expect(close(ring.bounds, Rect(x: 1314, y: 0, width: 396, height: 78), within: 0.01), "\(notch.status)")
      #expect(ring.fillRule == .nonZero)
      #expect(ring.elements.filter { $0 == .close }.count == 2, "the outer loop, then the inner one reversed")
      let inner = try notch.offset(6)
      #expect(area(innerLoops(ring)) < 0 && abs(area(innerLoops(ring)) + abs(area(loops(inner)))) < 1)
    }
    let notch = try #require(Notch(display: display(), profiles: []))
    #expect(throws: NotchedError.self) { try notch.ring(14, 6) }
  }

  // MARK: frames and screen rectangles: the 3024×1964 panel at 1512×982 pt

  @Test func theFrameIsTheBoundsPaddedAndCutToThePanel() throws {
    let notch = try #require(Notch(display: display(), profiles: []))
    #expect(notch.frame() == reportedPanelRect)
    #expect(notch.frame(padding: 24) == Rect(x: 1304, y: 0, width: 416, height: 88))
    #expect(notch.frame(padding: 2000) == Rect(x: 0, y: 0, width: 3024, height: 1964))
  }

  /// The notch's top edge is the screen's top: AppKit y 982 on the main display at the origin.
  @Test func theScreenRectSitsAtTheTopOfTheMainDisplay() throws {
    let measured = try promoted(try syntheticSeed(), to: .measured, id: "synthetic-measured")
    for profiles in [[measured], []] {
      let notch = try #require(Notch(display: display(), profiles: profiles))
      #expect(notch.screenRect() == CGRect(x: 664, y: 950, width: 184, height: 32))
      #expect(notch.screenRect(padding: 24) == CGRect(x: 652, y: 938, width: 208, height: 44))
      #expect(notch.screenRect(padding: 24).maxY == 982)
      #expect(notch.screenRect(padding: 2000) == CGRect(x: 0, y: 0, width: 1512, height: 982))
    }
  }

  /// On a display that is not at the origin, the rectangle moves with the display's frame.
  @Test func theScreenRectFollowsTheDisplaysOrigin() throws {
    let notch = try #require(Notch(display: display(origin: Point(x: -1512, y: 300)), profiles: []))
    #expect(notch.screenRect() == CGRect(x: -848, y: 1250, width: 184, height: 32))
  }

  /// In a scaled mode, 2268×1473 px at 1134×736.5 pt, a point is 8/3 panel pixels: the reported 138×24 pt notch at
  /// x 498 pt is the same 368×64 px of the panel, and the window frame is in that mode's points.
  @Test func aScaledModeConvertsThroughItsPoints() throws {
    let facts = display(
      framebuffer: (2268, 1473), points: (1134, 736.5), notch: Rect(x: 498, y: 0, width: 138, height: 24))
    let notch = try #require(Notch(display: facts, profiles: []))
    #expect(close(notch.bounds, reportedPanelRect, within: 1e-9), "\(notch.bounds)")
    #expect(close(notch.screenRect(), CGRect(x: 498, y: 712.5, width: 138, height: 24)), "\(notch.screenRect())")
    #expect(close(notch.screenRect(padding: 24), CGRect(x: 489, y: 703.5, width: 156, height: 33)))
  }

  /// More Space on the 3024×1964 panel: 1800×1169 pt on a 3600×2338 framebuffer, larger than the panel and not an
  /// integer multiple of it, so a point is 1.68 panel pixels across and 1964/1169 down. The conversion is exact: a
  /// reported 220×38 pt notch at x 790 pt is 369.6×63.8 px at x 1327.2 px, and the window frame is the same rectangle in
  /// points, its top edge the screen's.
  @Test func aScaledModeLargerThanThePanelConvertsExactly() throws {
    let facts = display(
      framebuffer: (3600, 2338), points: (1800, 1169), notch: Rect(x: 790, y: 0, width: 220, height: 38))
    let notch = try #require(Notch(display: facts, profiles: []))
    let sx = 3024.0 / 1800
    let sy = 1964.0 / 1169
    #expect(
      close(notch.bounds, Rect(x: 790 * sx, y: 0, width: 220 * sx, height: 38 * sy), within: 1e-3), "\(notch.bounds)")
    #expect(close(notch.bounds, Rect(x: 1327.2, y: 0, width: 369.6, height: 63.8434), within: 1e-3), "\(notch.bounds)")
    #expect(
      close(notch.screenRect(), CGRect(x: 790, y: 1131, width: 220, height: 38), within: 1e-3), "\(notch.screenRect())")
    #expect(notch.screenRect().maxY == 1169)
    // the contour is kept to 0.001 px, so the rectangle is exact to 0.001 pt; a padding of 112 panel px is 66.667 pt across and 112 × 1169 / 1964 = 66.667 pt down
    let padded = notch.screenRect(padding: 112)
    #expect(
      close(
        padded, CGRect(x: 790 - 112 / sx, y: 1131 - 112 / sy, width: 220 + 2 * 112 / sx, height: 38 + 112 / sy),
        within: 1e-3))
    #expect(padded.maxY == 1169)
    // the frame and the screen rectangle are one rectangle in two spaces
    let panelToGlobal = facts.geometry.panelToGlobal.apply(notch.frame(padding: 112))
    #expect(
      close(
        CGRect(x: panelToGlobal.x, y: panelToGlobal.y, width: panelToGlobal.width, height: panelToGlobal.height), padded
      ))
  }

  /// What macOS reports in points is rounded; the conversion adds nothing to that. The real notch is 370×64 px at x
  /// 1330, which is 220.238×38.095 pt at x 791.667 pt in this mode. Reporting it to the whole point leaves the notch
  /// up to half a point, 0.84 px, from the reported edge, so a ring 6 px out can sit up to 6.84 px from the hardware
  /// edge, or 5.16 px, with no error in the conversion itself.
  @Test func aRoundedReportMovesTheEdgeByHalfAPointAtMost() throws {
    let sx = 3024.0 / 1800
    let sy = 1964.0 / 1169
    let real = Rect<PanelPixels>(x: 1330, y: 0, width: 370, height: 64)
    for (x, w, h) in [(792.0, 220.0, 38.0), (791.5, 220.5, 38.5)] {
      let facts = display(framebuffer: (3600, 2338), points: (1800, 1169), notch: Rect(x: x, y: 0, width: w, height: h))
      let b = try #require(Notch(display: facts, profiles: [])).bounds
      for (got, want) in [(b.minX, real.minX), (b.maxX, real.maxX), (b.maxY, real.maxY)] {
        #expect(abs(got - want) <= 0.5 * max(sx, sy) + 1e-9, "\(got) against \(want) in \(b)")
      }
    }
  }
}

private func loops(_ path: DesignPath<PanelPixels>) -> [Loop<PanelPixels>] {
  var out: [Loop<PanelPixels>] = []
  for e in path.elements {
    switch e {
    case .move(let p): out.append([p])
    case .line(let p): out[out.count - 1].append(p)
    default: break
    }
  }
  return out
}

/// The ring's second loop: the inner offset, reversed.
private func innerLoops(_ ring: DesignPath<PanelPixels>) -> [Loop<PanelPixels>] { Array(loops(ring).dropFirst()) }
