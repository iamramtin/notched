import Foundation
import NotchAtlasCore
import NotchAtlasDesign
import Testing

@Suite struct SVGPathParserTests {
  func loops(_ d: String, _ tolerance: Double = 0.01) throws -> [Loop<PanelPixels>] {
    try parseSVGPath(d, tolerance: tolerance)
  }

  @Test func linesAbsoluteRelativeAndShorthand() throws {
    let a = try loops("M10 20 L30 20 L30 40 L10 40 Z")
    let b = try loops("m10,20 h20 v20 h-20 z")
    let c = try loops("M10 20 30 20 30 40 10 40z")  // implicit line-tos after a move
    for l in [a, b, c] {
      #expect(l.count == 1 && l[0].count == 4)
      #expect(abs(abs(signedArea(l[0])) - 400) < 1e-12)
    }
    #expect(a == b && b == c)
  }

  @Test func numbersInEveryForm() throws {
    let l = try loops("M-1.5e1,.5L+2-3.25E0 1.5.5z")
    #expect(l[0] == [Point(x: -15, y: 0.5), Point(x: 2, y: -3.25), Point(x: 1.5, y: 0.5)])
  }

  @Test func arcsMakeACircleWithinTolerance() throws {
    // two half arcs of radius 50 about (100, 100), flattened to 0.01 px
    let l = try loops("M50 100 A50 50 0 0 1 150 100 A50 50 0 0 1 50 100 Z", 0.01)
    #expect(l.count == 1)
    for p in l[0] { #expect(abs(p.distance(to: Point(x: 100, y: 100)) - 50) < 1e-9) }
    // each chord's midpoint lies inside the circle by at most the tolerance
    for (a, b) in zip(l[0], l[0].dropFirst()) {
      let m = Point<PanelPixels>(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
      #expect(50 - m.distance(to: Point(x: 100, y: 100)) <= 0.01 + 1e-9)
    }
    #expect(abs(abs(signedArea(l[0])) - Double.pi * 2500) < Double.pi * 2 * 50 * 0.01)
  }

  @Test func arcFlagsChooseTheSweep() throws {
    // from (0,0) to (10,0) with radius 5: sweep 1 turns clockwise on screen (y down), over the top to -y; sweep 0
    // under, to +y
    let up = try loops("M0 0 A5 5 0 0 1 10 0")
    let down = try loops("M0 0 A5 5 0 0 0 10 0")
    #expect(up[0].map(\.y).min()! < -4.99 && down[0].map(\.y).max()! > 4.99)
    // a radius too small is scaled up to reach
    let scaled = try loops("M0 0 A1 1 0 0 1 10 0")
    #expect(abs(scaled[0].map(\.y).min()! + 5) < 0.02)
  }

  @Test func cubicsQuadraticsAndTheirReflections() throws {
    // a quarter circle by its standard cubic, then reflected with S: a semicircle-like curve
    let k = 0.552_284_749_830_793_6 * 10
    let c = try loops("M0 0 C\(k) 0 10 \(10 - k) 10 10 S\(k) 20 0 20", 0.001)
    #expect(c[0].last == Point(x: 0, y: 20))
    #expect(c[0].map(\.x).max()! > 9.99 && c[0].map(\.x).max()! < 10.01)
    // Q then T: a smooth wave through (20, 0)
    let q = try loops("M0 0 Q5 10 10 0 T20 0", 0.001)
    #expect(q[0].last == Point(x: 20, y: 0))
    #expect(q[0].map(\.y).min()! < -4.9 && q[0].map(\.y).max()! > 4.9)
  }

  @Test func flatteningKeepsItsTolerance() throws {
    let coarse = try loops("M0 0 C0 100 100 100 100 0", 1)
    let fine = try loops("M0 0 C0 100 100 100 100 0", 0.001)
    #expect(coarse[0].count < fine[0].count)
    #expect(hausdorff(coarse, fine, closed: false) <= 1.0001)
  }

  @Test func pathDataFromADocument() throws {
    #expect(try svgPathData(in: #"<svg xmlns="x"><path fill="black" d="M0 0 L1 1"/></svg>"#) == "M0 0 L1 1")
    #expect(try svgPathData(in: "M0 0 L1 1") == "M0 0 L1 1")
    #expect(throws: AtlasError.self) { try svgPathData(in: "<svg></svg>") }
  }

  @Test(arguments: ["M0", "L1 1", "M0 0 X1 1", "M0 0 A1 1 0 2 1 1 1"])
  func malformedPathsAreRefused(_ d: String) {
    #expect(throws: AtlasError.self) { try parseSVGPath(d) as [Loop<PanelPixels>] }
  }
}
