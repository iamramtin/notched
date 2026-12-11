import CoreGraphics
import Notched
import NotchedCore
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

/// A hole on the top edge (an island-style stadium) and one inside the panel (a hole-punch circle), from the schema 0.5
/// vectors, through the paths, layers, shapes, and screenshots a Mac app uses.
@Suite struct HoleScreenShapeMacTests {
  struct Case: Sendable, CustomStringConvertible {
    let name: String
    /// A point inside the hole, in pixels of a 3024×1964 screenshot, and one clear of it.
    let inside: (x: Int, y: Int)
    let onEdge: Bool
    var description: String { name }
  }

  static let cases = [
    Case(name: "island", inside: (1512, 18), onEdge: true), Case(name: "hole-punch", inside: (1480, 36), onEdge: false),
  ]

  static func shape(_ name: String) throws -> ScreenShape {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let p = try loadProfile(
      atPath: root.appendingPathComponent("vectors/schema-0.5/profile-synthetic-\(name).json").path)
    let geometry = DisplayGeometry(
      panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
      pointHeight: 982)
    return ScreenShape(key: p.key, geometry: geometry, reportedNotch: nil, profiles: [p], allowSeed: true)
  }

  @Test(arguments: cases) func pathsLayersAndShapesFollowTheOutline(_ c: Case) throws {
    let shape = try Self.shape(c.name)
    #expect(shape.cutout == .hole)
    let path = shape.notchPath()
    let box = path.boundingBoxOfPath
    #expect(!path.isEmpty && (c.onEdge ? box.minY < 0.01 : box.minY > 5), "the outline's top: \(box.minY)")
    #expect(path.contains(CGPoint(x: Double(c.inside.x) / 2, y: Double(c.inside.y) / 2)))
    #expect(!shape.notchRing(inner: 3, outer: 7).isEmpty)
    let layer = shape.cutoutLayer(outset: 2)
    #expect(layer.path != nil && layer.frame.size == shape.size && layer.isGeometryFlipped)
    #expect(layer.path!.boundingBoxOfPath.width > box.width)
    let drawn = shape.swiftUIShape.path(in: CGRect(origin: .zero, size: shape.size)).boundingRect
    #expect(abs(drawn.width - box.width) < 0.01 && abs(drawn.minY - box.minY) < 0.01)
    // half the size: the shape scales to its frame
    let half = shape.swiftUIShape.path(
      in: CGRect(x: 0, y: 0, width: shape.size.width / 2, height: shape.size.height / 2))
    #expect(abs(half.boundingRect.width - box.width / 2) < 0.01)
  }

  /// The visible path: filled with the nonzero rule it leaves the hole out, whether it is a second loop or merged into
  /// the top edge.
  @Test(arguments: cases) func theVisiblePathLeavesTheHoleOut(_ c: Case) throws {
    let shape = try Self.shape(c.name)
    let visible = shape.visiblePath()
    let inside = CGPoint(x: Double(c.inside.x) / 2, y: Double(c.inside.y) / 2)
    #expect(!visible.contains(inside, using: .winding) && !visible.contains(inside, using: .evenOdd))
    for point in [CGPoint(x: 100, y: 100), CGPoint(x: 756, y: 40), CGPoint(x: 1500, y: 900)] {
      #expect(visible.contains(point, using: .winding) && visible.contains(point, using: .evenOdd), "\(point)")
    }
    // beside the hole, level with it
    #expect(visible.contains(CGPoint(x: inside.x - 60, y: max(1, inside.y)), using: .winding))
    #expect(visible.boundingBoxOfPath == CGRect(x: 0, y: 0, width: 1512, height: 982))
  }

  @Test(arguments: cases) func appliedDrawsTheHoleInBlack(_ c: Case) throws {
    let shape = try Self.shape(c.name)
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
    #expect(mask.width == width && mask.height == height && mask.bitsPerPixel == 8)
    let data = try #require(out.dataProvider?.data as Data?)
    let row = out.bytesPerRow
    func red(_ x: Int, _ y: Int) -> UInt8 { data[y * row + x * 4] }
    #expect(red(c.inside.x, c.inside.y) < 10, "black inside the hole")
    #expect(red(100, 100) > 245 && red(1512, 200) > 245, "untouched outside it")
    // just clear of the hole: beside it level with its middle, and under it
    #expect(red(c.inside.x + 80, c.inside.y) > 245 && red(c.inside.x, c.inside.y + 40) > 245)
    // the top row: black along the island's top side, white above a circle that does not reach it
    #expect(c.onEdge ? red(1512, 0) < 10 : red(1480, 0) > 245)
    // the hole-punch's surround is an unbroken ring: the pixel above its centre, outside the circle, is untouched
    if !c.onEdge { #expect(red(1480, 36 - 20) > 245) }
  }
}
