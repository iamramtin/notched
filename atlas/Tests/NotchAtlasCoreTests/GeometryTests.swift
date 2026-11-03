import Foundation
import NotchAtlasCore
import Testing

@Suite struct RasterizerTests {
  @Test func unitSquareOffsetByAQuarter() {
    let sq: [Point<PanelPixels>] = [
      Point(x: 0.25, y: 0.25), Point(x: 1.25, y: 0.25), Point(x: 1.25, y: 1.25), Point(x: 0.25, y: 1.25),
    ]
    let r = rasterize(sq, bounds: PixelRect(x: 0, y: 0, width: 2, height: 2))
    let want = [0.5625, 0.1875, 0.1875, 0.0625]
    for (a, b) in zip(r, want) { #expect(abs(a - b) < 1e-12) }
  }

  @Test func orientationDoesNotMatter() {
    let tri: [Point<PanelPixels>] = [Point(x: 0.3, y: 0.1), Point(x: 4.7, y: 1.9), Point(x: 1.2, y: 3.8)]
    let b = PixelRect(x: 0, y: 0, width: 5, height: 4)
    #expect(rasterize(tri, bounds: b) == rasterize(Array(tri.reversed()), bounds: b))
  }

  /// Property: the raster's total equals the polygon's area when the bounds hold it, for random triangles and
  /// convex polygons.
  @Test func totalCoverageEqualsArea() {
    var rng = SplitMix64(seed: 42)
    for _ in 0..<300 {
      let n = 3 + Int(rng.next() % 6)
      let cx = 10 + rng.unit() * 10
      let cy = 10 + rng.unit() * 10
      let radius = 1 + rng.unit() * 8
      let start = rng.unit() * 2 * Double.pi
      let pts: [Point<PanelPixels>] = (0..<n).map { k in
        let t = start + 2 * Double.pi * Double(k) / Double(n)
        return Point(x: cx + radius * cos(t), y: cy + radius * sin(t))
      }
      let r = rasterize(pts, bounds: PixelRect(x: 0, y: 0, width: 32, height: 32))
      let total = r.reduce(0, +)
      #expect(abs(total - abs(signedArea(pts))) < 1e-9, "n \(n)")
      #expect(r.allSatisfy { $0 >= 0 && $0 <= 1 })
    }
  }

  @Test func clippedBoundsKeepPerPixelValues() {
    let tri: [Point<PanelPixels>] = [Point(x: 0.3, y: 0.1), Point(x: 9.7, y: 1.9), Point(x: 1.2, y: 7.8)]
    let full = rasterize(tri, bounds: PixelRect(x: 0, y: 0, width: 10, height: 8))
    let part = rasterize(tri, bounds: PixelRect(x: 3, y: 2, width: 4, height: 3))
    for y in 0..<3 { for x in 0..<4 { #expect(abs(part[y * 4 + x] - full[(y + 2) * 10 + x + 3]) < 1e-12) } }
  }
}

@Suite struct TransformTests {
  let g = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: 2560, framebufferHeight: 1664, pointWidth: 1280,
    pointHeight: 832, globalOrigin: Point(x: -1280, y: 300))

  @Test func panelToGlobalFlipsAndScales() {
    let top = g.panelToGlobal.apply(Point(x: 0, y: 0))
    #expect(top == Point(x: -1280, y: 300 + 832))
    let bottomRight = g.panelToGlobal.apply(Point(x: 3024, y: 1964))
    #expect(abs(bottomRight.x - 0) < 1e-9 && abs(bottomRight.y - 300) < 1e-9)
  }

  /// Property: every transform composed with its inverse is the identity, at random points.
  @Test func roundTrips() throws {
    var rng = SplitMix64(seed: 7)
    let inv = try #require(g.panelToGlobal.inverse)
    let fbInv = try #require(g.panelToFramebuffer.inverse)
    for _ in 0..<1000 {
      let p = Point<PanelPixels>(x: rng.unit() * 3024, y: rng.unit() * 1964)
      let back = inv.apply(g.panelToGlobal.apply(p))
      #expect(abs(back.x - p.x) < 1e-9 && abs(back.y - p.y) < 1e-9)
      let fb = fbInv.apply(g.panelToFramebuffer.apply(p))
      #expect(abs(fb.x - p.x) < 1e-9 && abs(fb.y - p.y) < 1e-9)
    }
  }

  @Test func compositionMatchesSequentialApplication() {
    var rng = SplitMix64(seed: 8)
    for _ in 0..<200 {
      let p = Point<PanelPixels>(x: rng.unit() * 3024, y: rng.unit() * 1964)
      let step = g.pointsToGlobal.apply(g.framebufferToPoints.apply(g.panelToFramebuffer.apply(p)))
      let composed = g.panelToGlobal.apply(p)
      #expect(abs(step.x - composed.x) < 1e-9 && abs(step.y - composed.y) < 1e-9)
    }
  }

  @Test func nativeModeAndScale() {
    #expect(!g.isNative && g.scale == 2)
    let native = DisplayGeometry(
      panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
      pointHeight: 982)
    #expect(native.isNative && native.panelToFramebuffer == .scale(1, 1))
  }
}
