// ScreenShape with a hole: a stadium on the top edge (island-style, kind `hole`, attachment `top-edge`) and a circle
// inside the panel (hole-punch, attachment `interior`), from the schema 0.5 vectors. Outline, ring, visible area,
// coverage, and the safe area under the top edge, each against the shape the profile states.
import Foundation
import Notched
import NotchedCore
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

private func holeVector(_ name: String) throws -> Profile {
  try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/schema-0.5/profile-synthetic-\(name).json").path)
}

/// A 3024×1964 panel at 1512×982 pt, 2 panel pixels per point.
private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)

private func area(_ loop: [CGPoint]) -> Double {
  var sum = 0.0
  for i in loop.indices {
    let a = loop[i]
    let b = loop[(i + 1) % loop.count]
    sum += Double(a.x * b.y - b.x * a.y)
  }
  return sum / 2
}

private func bounds(_ loops: [[CGPoint]]) -> CGRect {
  let all = loops.flatMap { $0 }
  return all.reduce(CGRect(origin: all[0], size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
}

struct HoleCase: CustomStringConvertible, Sendable {
  let name: String
  /// The hole's bounds in points, and its area in points².
  let box: CGRect
  let areaPoints: Double
  let attachment: CutoutAttachment
  var description: String { name }
  func shape(reported: Rect<DisplayPoints>? = nil) throws -> ScreenShape {
    let p = try holeVector(name)
    return ScreenShape(key: p.key, geometry: geometry, reportedNotch: reported, profiles: [p], allowSeed: true)
  }
}

let holeScreenCases = [
  HoleCase(
    name: "island", box: CGRect(x: 722, y: 0, width: 68, height: 18), areaPoints: (100 * 36 + Double.pi * 324) / 4,
    attachment: .topEdge),
  HoleCase(
    name: "hole-punch", box: CGRect(x: 733, y: 11, width: 14, height: 14), areaPoints: Double.pi * 196 / 4,
    attachment: .interior),
]

@Suite struct HoleScreenShapeTests {
  @Test(arguments: holeScreenCases) func aHoleProfileIsUsedWhetherOrNotMacOSReportsARectangle(_ c: HoleCase) throws {
    for reported in [nil, Rect<DisplayPoints>(x: 722, y: 0, width: 68, height: 18)] {
      let shape = try c.shape(reported: reported)
      #expect(shape.cutout == .hole && shape.hasCutout && shape.trust == .seed)
      #expect(shape.profileID == "synthetic-\(c.name)" && shape.profileDigest?.hasPrefix("sha256:") == true)
    }
    // a seed is kept out when seeds are not allowed, and the screen is left with nothing stated
    let p = try holeVector(c.name)
    let strict = ScreenShape(key: p.key, geometry: geometry, reportedNotch: nil, profiles: [p], allowSeed: false)
    #expect(strict.cutout == .none && strict.cutoutOutline().isEmpty)
  }

  @Test(arguments: holeScreenCases) func theOutlineIsTheProfilesContourInPoints(_ c: HoleCase) throws {
    let shape = try c.shape()
    let loops = shape.cutoutOutline()
    #expect(loops.count == 1)
    let box = bounds(loops)
    #expect(abs(box.minX - c.box.minX) < 0.01 && abs(box.minY - c.box.minY) < 0.01)
    #expect(abs(box.width - c.box.width) < 0.01 && abs(box.height - c.box.height) < 0.01)
    #expect(abs(area(loops[0]) - c.areaPoints) < 0.2, "area \(area(loops[0])) against \(c.areaPoints)")
    // grown by 2 pt: the area of the hole grown by that much, and shrunk by 1 pt, smaller
    let grown = shape.cutoutOutline(outset: 2)
    #expect(grown.count == 1 && area(grown[0]) > c.areaPoints + 10)
    let shrunk = shape.cutoutOutline(outset: -1)
    #expect(shrunk.count == 1 && area(shrunk[0]) < c.areaPoints - 5)
    // past the radius there is nothing left
    #expect(shape.cutoutOutline(outset: -50).isEmpty)
    // the AppKit rectangle: y up from the bottom of the 982 pt screen
    let rect = shape.cutoutRect
    #expect(abs(rect.minX - c.box.minX) < 0.01 && abs(rect.maxY - (982 - c.box.minY)) < 0.01)
    #expect(abs(rect.height - c.box.height) < 0.01)
  }

  @Test(arguments: holeScreenCases) func theRingLiesBetweenTheTwoOffsets(_ c: HoleCase) throws {
    let shape = try c.shape()
    let ring = shape.cutoutRingOutline(inner: 2, outer: 6)
    #expect(!ring.isEmpty)
    let outer = area(shape.cutoutOutline(outset: 6)[0])
    let inner = area(shape.cutoutOutline(outset: 2)[0])
    #expect(abs(ring.reduce(0) { $0 + area($1) } - (outer - inner)) < 1)
    #expect(shape.cutoutRingOutline(inner: 6, outer: 2).isEmpty)
  }

  /// A hole inside the panel is a second, counterclockwise loop: left out under the nonzero and even-odd rules. A hole
  /// on the top edge is merged into the top edge, one loop, with no second loop and no run along the edge.
  @Test(arguments: holeScreenCases) func theVisibleAreaHasTheHoleCutOut(_ c: HoleCase) throws {
    let shape = try c.shape()
    let loops = shape.visibleOutline()
    let full = 1512.0 * 982
    switch c.attachment {
    case .interior:
      #expect(loops.count == 2)
      #expect(abs(area(loops[0]) - full) < 1e-6 && abs(area(loops[1]) + c.areaPoints) < 0.2)
      #expect(bounds([loops[0]]) == CGRect(x: 0, y: 0, width: 1512, height: 982))
    case .topEdge:
      #expect(loops.count == 1)
      #expect(abs(area(loops[0]) - (full - c.areaPoints)) < 0.2, "area \(area(loops[0]))")
      #expect(bounds(loops) == CGRect(x: 0, y: 0, width: 1512, height: 982))
      let loop = loops[0]
      // the stadium's lowest point, 18 pt down, is a vertex of the visible outline; no vertex repeats the next
      #expect(loop.contains { abs($0.y - 18) < 1e-6 && abs($0.x - 756) < 0.2 })
      for i in loop.indices { #expect(loop[i] != loop[(i + 1) % loop.count], "vertex \(i) repeats the next") }
      // the top edge is the screen's, left to right, with the hole's ends on it
      let top = loop.filter { $0.y == 0 }.map(\.x)
      #expect(top.contains(0) && top.contains(1512) && top.contains { abs($0 - 731) < 0.01 })
      #expect(top.contains { abs($0 - 781) < 0.01 })
      // the loop never crosses itself: no top-edge vertex lies between the hole's ends, where the stadium's top side is
      #expect(!loop.contains { $0.y == 0 && $0.x > 731.01 && $0.x < 780.99 })
    }
  }

  @Test(arguments: holeScreenCases) func theSafeAreaUnderTheTopEdgeIsTheHolesBottomOnlyWhenItTouchesIt(_ c: HoleCase)
    throws
  {
    let shape = try c.shape()
    #expect(abs(shape.safeAreaTop - (c.attachment == .topEdge ? 18 : 0)) < 0.01, "\(shape.safeAreaTop)")
  }

  @Test(arguments: holeScreenCases) func coverageAddsUpToTheHolesAreaAtEveryScale(_ c: HoleCase) throws {
    let shape = try c.shape()
    let native = shape.coverageAlpha(width: 3024, height: 1964)
    #expect(native.count == 3024 * 1964)
    let sum = native.reduce(0) { $0 + Double($1) } / 255
    #expect(abs(sum - c.areaPoints * 4) < c.areaPoints * 4 * 0.01, "\(sum)")
    // hidden inside, clear outside: the box's centre, and a pixel well away
    let cx = Int(c.box.midX * 2)
    let cy = Int(c.box.midY * 2)
    #expect(native[cy * 3024 + cx] == 255 && native[500 * 3024 + 500] == 0)
    // a screenshot at half the panel's pixels: a quarter of the area
    let half = shape.coverageAlpha(width: 1512, height: 982).reduce(0) { $0 + Double($1) } / 255
    #expect(abs(half - c.areaPoints) < c.areaPoints * 0.02, "\(half)")
    // the island's first row is hidden along the top edge, the hole-punch has no pixel on it
    let firstRow = native[1480..<1544].map { $0 }
    #expect(c.attachment == .topEdge ? firstRow.allSatisfy { $0 > 128 } : firstRow.allSatisfy { $0 == 0 })
  }

  @Test func aNotchAndAHoleOnOneKeyAreBothCandidatesAndTheNotchIsPickedByTrustOrder() throws {
    let notch = try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
    // the island on the notch's key, so that both profiles are candidates and the order of trust is what decides
    var island = try holeVector("island")
    island.key = notch.key
    let hole = try island.sealed()
    #expect(hole.key == notch.key && hole.id != notch.id)
    // both are seeds, so the notch is chosen by the date tie-break of the most trusted, not by a rule favouring notches
    let shape = ScreenShape(
      key: notch.key, geometry: geometry, reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32),
      profiles: [notch, hole], allowSeed: true)
    #expect(shape.cutout == .notch && shape.profileID == notch.id)
  }

  @Test func aNotchOfAttachmentInteriorIsASecondLoopLikeAnyInteriorCutout() throws {
    var p = try holeVector("hole-punch")
    p.cutout = .notch(.interior)
    let shape = ScreenShape(
      key: p.key, geometry: geometry, reportedNotch: Rect(x: 733, y: 11, width: 14, height: 14),
      profiles: [try p.sealed()], allowSeed: true)
    #expect(shape.cutout == .notch)
    let loops = shape.visibleOutline()
    #expect(loops.count == 2)
    #expect(area(loops[1]) < 0)
  }
}
