import CoreGraphics
import Notched
import SwiftUI
import Testing

@Suite struct ScreenShapeMacTests {
  @Test func pathsLayersAndShapesFollowTheOutline() throws {
    let shape = try #require(ScreenShape.model("Mac17,2"))
    let path = shape.notchPath()
    #expect(!path.isEmpty)
    #expect(path.boundingBoxOfPath.minY < 1, "the outline starts at the top edge, y down")
    #expect(!shape.notchRing(inner: 3, outer: 7).isEmpty)
    let layer = shape.cutoutLayer(outset: 2)
    #expect(layer.path != nil && layer.frame.size == shape.size && layer.isGeometryFlipped)
    let drawn = shape.swiftUIShape.path(in: CGRect(origin: .zero, size: shape.size)).boundingRect
    #expect(abs(drawn.width - path.boundingBoxOfPath.width) < 0.01)
  }

  @Test func appliedDrawsTheCutoutInBlack() throws {
    let shape = try #require(ScreenShape.model("Mac17,2"))
    let width = 3024
    let height = 1964
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let white = try #require(context.makeImage())
    let out = shape.applied(to: white)
    #expect(out.width == width && out.height == height)
    let mask = shape.coverage(for: CGSize(width: width, height: height))
    #expect(mask.width == width && mask.bitsPerPixel == 8)
    let data = try #require(out.dataProvider?.data as Data?)
    let row = out.bytesPerRow
    #expect(data[10 * row + (width / 2) * 4] < 10, "black inside the notch, at the top centre")
    #expect(data[10 * row + 100 * 4] > 245, "untouched outside it")
  }
}
