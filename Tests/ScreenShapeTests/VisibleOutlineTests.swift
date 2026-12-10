import Foundation
import Notched
import NotchedCore
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

private func vector(_ path: String) throws -> Profile {
  try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/" + path).path)
}

/// A 3024×1964 panel at 1512×982 pt, 2 panel pixels per point.
private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)
private let reported = Rect<DisplayPoints>(x: 664, y: 0, width: 184, height: 32)

/// Signed area, positive for a loop clockwise as seen with y down.
private func area(_ loop: [CGPoint]) -> Double {
  var sum = 0.0
  for i in loop.indices {
    let a = loop[i]
    let b = loop[(i + 1) % loop.count]
    sum += Double(a.x * b.y - b.x * a.y)
  }
  return sum / 2
}

/// The share of a square of side `r` that a quarter curve with exponent `n` cuts away from its corner.
private func cut(radius r: Double, exponent n: Double) -> Double {
  r * r * (1 - tgamma(1 + 1 / n) * tgamma(1 + 1 / n) / tgamma(1 + 2 / n))
}

private let fullArea = 1512.0 * 982

@Suite struct VisibleOutlineTests {
  /// The corners profile: a notch at x 664 pt, circular 20 pt corners on top, superellipse 28 pt (n = 4) below.
  func cornered() throws -> ScreenShape {
    let p = try vector("schema-0.5/profile-synthetic-corners.json")
    return ScreenShape(
      key: p.key, geometry: geometry, reportedNotch: p.fingerprint.reportedNotch, profiles: [p], allowSeed: true)
  }

  @Test func theOutlineIsOneClockwiseLoopWithNoRepeats() throws {
    let shape = try cornered()
    let loops = shape.visibleOutline()
    #expect(loops.count == 1)
    let loop = try #require(loops.first)
    #expect(loop.count > 500)
    #expect(area(loop) > 0)
    for i in loop.indices { #expect(loop[i] != loop[(i + 1) % loop.count], "vertex \(i) repeats the next") }
    let box = loop.reduce(CGRect(origin: loop[0], size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    #expect(box == CGRect(x: 0, y: 0, width: 1512, height: 982))
  }

  @Test func theCornersAreTheProfilesArcs() throws {
    let loop = try #require(try cornered().visibleOutline().first)
    // top-left: a quarter circle of radius 20 pt about (20, 20)
    let topLeft = loop.filter { $0.x < 20 - 1e-9 && $0.y < 20 - 1e-9 }
    #expect(topLeft.count > 50)
    for p in topLeft { #expect(abs(hypot(p.x - 20, p.y - 20) - 20) < 1e-6) }
    // bottom-left: |dx/28|^4 + |dy/28|^4 = 1 about (28, 954)
    let bottomLeft = loop.filter { $0.x < 28 - 1e-9 && $0.y > 982 - 28 + 1e-9 }
    #expect(bottomLeft.count > 50)
    for p in bottomLeft {
      let v = pow(abs(Double(p.x) - 28) / 28, 4) + pow(abs(Double(p.y) - 954) / 28, 4)
      #expect(abs(v - 1) < 1e-6)
    }
    // the tangent points sit on the edges
    #expect(loop.contains(CGPoint(x: 0, y: 20)) && loop.contains(CGPoint(x: 20, y: 0)))
    #expect(loop.contains(CGPoint(x: 1512, y: 20)) && loop.contains(CGPoint(x: 1492, y: 0)))
    #expect(loop.contains(CGPoint(x: 0, y: 954)) && loop.contains(CGPoint(x: 28, y: 982)))
    #expect(loop.contains(CGPoint(x: 1512, y: 954)) && loop.contains(CGPoint(x: 1484, y: 982)))
  }

  @Test func arcVerticesAreAtMostAQuarterPixelApart() throws {
    let loop = try #require(try cornered().visibleOutline().first)
    // panel pixels are 2 per point, so 0.25 px is 0.125 pt
    for (a, b) in zip(loop, loop.dropFirst()) where a.x < 40 && b.x < 40 && a.y < 40 && b.y < 40 {
      #expect(hypot(a.x - b.x, a.y - b.y) <= 0.125 + 1e-9)
    }
  }

  @Test func theAreaIsTheRectangleLessTheCornersAndTheNotch() throws {
    let shape = try cornered()
    let loop = try #require(shape.visibleOutline().first)
    let notch = abs(try #require(shape.cutoutOutline().first.map(area)))
    let cuts = 2 * cut(radius: 20, exponent: 2) + 2 * cut(radius: 28, exponent: 4)
    #expect(area(loop) < fullArea)
    #expect(abs(area(loop) - (fullArea - cuts - notch)) < 0.5, "\(area(loop)) vs \(fullArea - cuts - notch)")
  }

  @Test func theNotchIsMergedIntoTheTopEdge() throws {
    let shape = try cornered()
    let loop = try #require(shape.visibleOutline().first)
    let notch = try #require(shape.cutoutOutline().first)
    // every vertex of the notch that is off the top edge is a vertex of the visible loop
    let visible = Set(loop.map { "\($0.x),\($0.y)" })
    for p in notch where p.y > 0 { #expect(visible.contains("\(p.x),\(p.y)"), "\(p)") }
    // the top edge is cut between the notch's ends: no vertex on y 0 inside the notch's span, apart from its ends
    let top = loop.filter { $0.y == 0 }.map(\.x)
    let inside = top.filter { $0 > 664 && $0 < 848 }
    #expect(inside.isEmpty, "\(inside.count) top-edge vertices inside the notch")
    #expect(top.contains(664) && top.contains(848))
    #expect(loop.contains { abs($0.y - 32) < 1e-9 && $0.x > 664 && $0.x < 848 })
  }

  @Test func theCutoutOutlineIsUnchanged() throws {
    let plain = try vector("profile-synthetic-seed.json")
    let withCorners = try cornered()
    let seed = ScreenShape(
      key: plain.key, geometry: geometry, reportedNotch: reported, profiles: [plain], allowSeed: true)
    #expect(withCorners.cutoutOutline().count == 1 && seed.cutoutOutline().count == 1)
    #expect(withCorners.cutoutOutline() == seed.cutoutOutline())
  }

  @Test func withoutCornersTheCornersAreSquare() throws {
    let plain = try vector("profile-synthetic-seed.json")
    let shape = ScreenShape(
      key: plain.key, geometry: geometry, reportedNotch: reported, profiles: [plain], allowSeed: true)
    let loop = try #require(shape.visibleOutline().first)
    for corner in [CGPoint(x: 0, y: 0), CGPoint(x: 1512, y: 0), CGPoint(x: 1512, y: 982), CGPoint(x: 0, y: 982)] {
      #expect(loop.contains(corner), "\(corner)")
    }
    let notch = abs(try #require(shape.cutoutOutline().first.map(area)))
    #expect(abs(area(loop) - (fullArea - notch)) < 1e-6)
  }

  @Test func theReportedRectangleHasSquareCornersAndItsNotchCutOut() throws {
    let p = try vector("schema-0.5/profile-synthetic-corners.json")
    // no profile is used (none passed), so the corners are square and the trust says why
    let shape = ScreenShape(key: p.key, geometry: geometry, reportedNotch: reported, profiles: [], allowSeed: true)
    #expect(shape.trust == .systemReported)
    let loop = try #require(shape.visibleOutline().first)
    #expect(
      loop == [
        CGPoint(x: 0, y: 0), CGPoint(x: 664, y: 0), CGPoint(x: 664, y: 32), CGPoint(x: 848, y: 32),
        CGPoint(x: 848, y: 0), CGPoint(x: 1512, y: 0), CGPoint(x: 1512, y: 982), CGPoint(x: 0, y: 982),
      ])
    // a seed that is not allowed does not give its corners either
    let refused = ScreenShape(key: p.key, geometry: geometry, reportedNotch: reported, profiles: [p], allowSeed: false)
    #expect(refused.visibleOutline() == [loop])
  }

  @Test func noCutoutIsTheRoundedRectangleAlone() throws {
    let none = try vector("schema-0.5/profile-synthetic-none.json")
    let shape = ScreenShape(
      key: none.key, geometry: geometry, reportedNotch: nil, profiles: [none], allowSeed: true)
    #expect(shape.cutout == .none && shape.cutoutOutline().isEmpty)
    let loops = shape.visibleOutline()
    #expect(loops.count == 1)
    let loop = try #require(loops.first)
    #expect(abs(area(loop) - (fullArea - 4 * cut(radius: 20, exponent: 2))) < 0.5)
    #expect(loop.first == CGPoint(x: 0, y: 20) && loop.contains(CGPoint(x: 20, y: 0)))
  }

  @Test func noCutoutAndNoProfileIsTheSquareRectangle() throws {
    let shape = ScreenShape(
      key: try vector("schema-0.5/profile-synthetic-none.json").key, geometry: geometry,
      reportedNotch: nil, profiles: [], allowSeed: true)
    #expect(
      shape.visibleOutline() == [
        [
          CGPoint(x: 0, y: 0), CGPoint(x: 1512, y: 0), CGPoint(x: 1512, y: 982), CGPoint(x: 0, y: 982),
        ]
      ])
  }

  @Test func aPublishedModelHasAVisibleOutlineWithSquareCorners() throws {
    let shape = try #require(ScreenShape.model("Mac17,2"))
    let loop = try #require(shape.visibleOutline().first)
    #expect(loop.contains(CGPoint(x: 0, y: 0)) && area(loop) > 0 && area(loop) < fullArea)
  }
}
