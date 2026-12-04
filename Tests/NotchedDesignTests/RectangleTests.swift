import Foundation
import NotchedCore
import NotchedDesign
import Testing

private let panel = Rect<PanelPixels>(x: 0, y: 0, width: 3024, height: 1964)
private let notch = Rect<PanelPixels>(x: 1328, y: 0, width: 368, height: 64)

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

private func bounds(_ path: DesignPath<PanelPixels>) -> Rect<PanelPixels> {
  let points = loops(path).flatMap { $0 }
  let xs = points.map(\.x)
  let ys = points.map(\.y)
  return Rect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
}

/// The rectangle as a profile's contour, spaced under the format's 0.25 px.
private func rectangleContour(_ r: Rect<PanelPixels>) -> [Point<PanelPixels>] {
  let corners = [
    Point<PanelPixels>(x: r.minX, y: r.minY), Point(x: r.maxX, y: r.minY), Point(x: r.maxX, y: r.maxY),
    Point(x: r.minX, y: r.maxY),
  ]
  var out: [Point<PanelPixels>] = []
  for (k, a) in corners.enumerated() {
    let b = corners[(k + 1) % corners.count]
    let steps = Int((a.distance(to: b) / 0.2).rounded(.up))
    for i in 0..<steps {
      let t = Double(i) / Double(steps)
      out.append(Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
    }
  }
  return out
}

@Suite struct TopEdgeRectangleTests {
  @Test func offsetsAndRingsGrowTheRectangle() throws {
    let r = try TopEdgeRectangle(notch, panel: panel)
    let grown = bounds(try r.offset(8))
    #expect(abs(grown.x - 1320) < 0.01 && abs(grown.y) < 0.01 && abs(grown.width - 384) < 0.01)
    #expect(abs(grown.height - 72) < 0.01, "\(grown)")
    let ring = try r.ring(inner: 6, outer: 14)
    let b = bounds(ring)
    #expect(abs(b.x - 1314) < 0.01 && abs(b.width - 396) < 0.01 && abs(b.height - 78) < 0.01, "\(b)")
    #expect(ring.fillRule == .nonZero)
    #expect(ring.elements.filter { $0 == .close }.count == 2, "the outer loop, then the inner one reversed")
    let shrunk = bounds(try r.offset(-8))
    #expect(abs(shrunk.width - 352) < 0.01 && abs(shrunk.height - 56) < 0.01, "\(shrunk)")
  }

  /// The offset is the polygon offset a profile's contour gets, not a second implementation.
  @Test func matchesTheOffsetOfTheSameRectangleAsAContour() throws {
    let contour = try Shapes.contour(rectangleContour(notch))
    let r = try TopEdgeRectangle(notch, panel: panel)
    for d in [-8.0, 0, 8, 14] {
      let gap = hausdorff(loops(try r.offset(d)), try contour.offset(d).loops)
      #expect(gap <= 0.01, "offset \(d): \(gap)")
    }
    let ring = try contour.ring(inner: 6, outer: 14)
    #expect(hausdorff(loops(try r.ring(inner: 6, outer: 14)), ring.loops) <= 0.01)
  }

  @Test func resultsAreClippedToThePanel() throws {
    let edge = Rect<PanelPixels>(x: 0, y: 0, width: 100, height: 40)
    let b = bounds(try TopEdgeRectangle(edge, panel: panel).offset(20))
    #expect(b.minX >= 0 && b.minY >= 0 && abs(b.maxX - 120) < 0.01 && abs(b.maxY - 60) < 0.01, "\(b)")
  }

  @Test func theRectangleIsCutToThePanel() throws {
    let r = try TopEdgeRectangle(Rect(x: -20, y: -5, width: 140, height: 45), panel: panel)
    #expect(r.rect == Rect(x: 0, y: 0, width: 120, height: 40))
    #expect(r.corners.first == Point(x: 0, y: 0))
  }

  @Test func aRectangleOutsideThePanelIsADisplayError() {
    #expect(throws: NotchedError.self) { try TopEdgeRectangle(Rect(x: -50, y: 0, width: 40, height: 10), panel: panel) }
    do {
      _ = try TopEdgeRectangle(Rect(x: 4000, y: 0, width: 40, height: 10), panel: panel)
    } catch let e as NotchedError {
      #expect(e.code == .display)
    } catch { Issue.record("\(error)") }
  }

  @Test func usageErrorsAreRefused() throws {
    let r = try TopEdgeRectangle(notch, panel: panel)
    #expect(throws: NotchedError.self) { try r.ring(inner: 14, outer: 6) }
    #expect(throws: NotchedError.self) { try r.offset(-64) }
    #expect(throws: NotchedError.self) { try r.offset(.nan) }
    #expect(throws: NotchedError.self) { try r.offset(1, tolerance: 0) }
    #expect(throws: NotchedError.self) { try TopEdgeRectangle(notch, panel: panel, extensionHeight: 0) }
  }

  @Test func aRectangleBelowTheTopEdgeIsAClosedRegion() throws {
    let r = try TopEdgeRectangle(Rect(x: 100, y: 50, width: 40, height: 20), panel: panel)
    #expect(r.region.count == 4)
    let b = bounds(try r.offset(5))
    #expect(abs(b.minY - 45) < 0.01, "\(b)")
  }

  /// A rectangle off the top edge has an inscribed radius of half its shorter side: an inward offset at or past it is a
  /// named usage error on every entry, and one just under it still gives a loop.
  @Test func aRectangleBelowTheTopEdgeRefusesAnInwardOffsetPastItsInscribedRadius() throws {
    let r = try TopEdgeRectangle(Rect(x: 100, y: 50, width: 40, height: 20), panel: panel)
    for distance in [-10.0, -10.5, -40.0] {
      let calls: [() throws -> Void] = [{ _ = try r.offset(distance) }, { _ = try r.ring(inner: distance, outer: 1) }]
      for call in calls {
        do {
          try call()
          Issue.record("offset \(distance) was accepted")
        } catch let e as NotchedError {
          #expect(e.code == .usage && e.message.contains("inscribed radius of 10.000"), "\(e)")
        }
      }
    }
    let inside = bounds(try r.offset(-9.9))
    #expect(abs(inside.width - 20.2) < 0.01 && inside.height > 0 && inside.height < 1, "\(inside)")
  }
}
