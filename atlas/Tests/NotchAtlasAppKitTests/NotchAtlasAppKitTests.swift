import NotchAtlasAppKit
import NotchAtlasCore
import NotchAtlasDesign
import QuartzCore
import Testing

@Test func linksCore() {
  #expect(NotchAtlasAppKit.coreVersion == NotchAtlas.version)
}

@Test func cgPathFollowsTheTransformIntoAFlippedView() {
  let loop: Loop<PanelPixels> = [Point(x: 10, y: 0), Point(x: 30, y: 0), Point(x: 30, y: 10), Point(x: 10, y: 10)]
  // panel pixels, y down, into an AppKit view of 400×200 points, y up
  let t = mapping(
    Rect<PanelPixels>(x: 0, y: 0, width: 40, height: 20), onto: Rect<ViewLocal>(x: 0, y: 0, width: 400, height: 200),
    flipY: true)
  let path = DesignPath(loops: [loop]).transformed(by: t)
  #expect(path.cgPath.boundingBoxOfPath == CGRect(x: 100, y: 100, width: 200, height: 100))
  // the panel's top edge is the view's top
  #expect(t.apply(Point(x: 0, y: 0)) == Point(x: 0, y: 200))
}

@Test func shapeLayerTakesPathAndFillRule() {
  let loop: Loop<ViewLocal> = [Point(x: 0, y: 0), Point(x: 1, y: 0), Point(x: 1, y: 1)]
  let layer = CAShapeLayer(path: DesignPath(loops: [loop], fillRule: .evenOdd))
  #expect(layer.fillRule == .evenOdd)
  #expect(layer.path?.boundingBoxOfPath == CGRect(x: 0, y: 0, width: 1, height: 1))
  let cubic = DesignPath<ViewLocal>(elements: [
    .move(Point(x: 0, y: 0)), .cubic(Point(x: 0, y: 1), Point(x: 1, y: 1), Point(x: 1, y: 0)), .close,
  ])
  #expect(abs(cubic.cgPath.boundingBoxOfPath.height - 0.75) < 1e-9)
}
