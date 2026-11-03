import NotchAtlasCore
import NotchAtlasDesign
import NotchAtlasSwiftUI
import SwiftUI
import Testing

@Test func linksCore() {
  #expect(NotchAtlasSwiftUI.coreVersion == NotchAtlas.version)
}

let square: Loop<PanelPixels> = [
  Point(x: 10, y: 0), Point(x: 30, y: 0), Point(x: 30, y: 10), Point(x: 10, y: 10),
]

@Test func designShapeMapsTheFrameOntoTheView() {
  let shape = DesignShape(DesignPath(loops: [square]), frame: Rect(x: 0, y: 0, width: 40, height: 20))
  let b = shape.path(in: CGRect(x: 0, y: 0, width: 400, height: 200)).boundingRect
  #expect(b == CGRect(x: 100, y: 0, width: 200, height: 100))
}

@Test func morphShapeAnimatesItsPosition() throws {
  let wide: Loop<PanelPixels> = [Point(x: 0, y: 0), Point(x: 40, y: 0), Point(x: 40, y: 20), Point(x: 0, y: 20)]
  let family = try MorphFamily([square, wide], count: 64, anchors: 4)
  var shape = MorphShape(family, frame: Rect(x: 0, y: 0, width: 40, height: 20), position: 0)
  let rect = CGRect(x: 0, y: 0, width: 40, height: 20)
  #expect(shape.path(in: rect).boundingRect == CGRect(x: 10, y: 0, width: 20, height: 10))
  shape.animatableData = 1
  #expect(shape.position == 1)
  #expect(shape.path(in: rect).boundingRect == CGRect(x: 0, y: 0, width: 40, height: 20))
  shape.animatableData = 0.5
  #expect(shape.path(in: rect).boundingRect == CGRect(x: 5, y: 0, width: 30, height: 15))
}
