import CoreGraphics
import Foundation
import NotchedCore
import NotchedDesign
import NotchedMac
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

  /// The fallback is a valid profile of status `reported` whose contour runs within the format's spacing, so every
  /// operation that takes a profile accepts it, and its status travels with every result.
  @Test func theReportedRectangleIsAValidReportedProfile() throws {
    for facts in [
      display(),
      display(framebuffer: (2940, 1912), points: (1470, 956), notch: Rect(x: 643.5, y: 0, width: 183, height: 32)),
    ] {
      let notch = try #require(Notch(display: facts, profiles: []))
      let contour = try notch.contour()
      #expect(contour.status == .reported)
      let report = try validateProfile(contour.profile.json)
      #expect(report.ok, "\(report.problems)")
      #expect(report.profile == contour.profile, "the profile is already in its canonical form")
    }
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
