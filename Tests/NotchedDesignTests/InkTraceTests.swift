import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import Testing

/// Tracing runs on in-memory pictures, so every case here runs on Linux too.
@Suite struct InkTraceTests {
  static let width = 1800
  static let height = 80
  /// A smooth shape without cusps: a circle of radius 36 as a 720-gon, centred at (1500, 40).
  static let outline: Loop<PanelPixels> = (0..<720).map { i in
    let a = Double(i) * .pi / 360
    return Point(x: 1500 + 36 * cos(a), y: 40 + 36 * sin(a))
  }
  static let strip = picture(of: [outline], width: width, height: height)
  /// A corner of whole pixels is cut by the level line passing between pixel centres: at most 0.5 / √2.
  static let cornerCut = 0.3536

  @Test func aWholePixelRectangleTracesWithItsCornersCut() throws {
    let box = rectangle(x: 10, y: 8, width: 10, height: 7)
    let t = try traceInk(
      picture(of: [box], width: 40, height: 30), ink: InkColor(hex: "000000"), tolerance: 16)
    #expect(hausdorff([t.loop], [box]) <= Self.cornerCut)
    // the straight edges lie on the box's edges: only the four corners are cut
    let onEdge = t.loop.filter { $0.x == 10 || $0.x == 20 || $0.y == 8 || $0.y == 15 }
    #expect(onEdge.count >= t.loop.count - 4, "\(t.loop)")
    #expect(t.blobs == 1)
    #expect(t.region == PixelRect(x: 0, y: 0, width: 40, height: 30))
    #expect(t.background.description == "808080")
  }

  /// A staircase of one-pixel rows, each 2.5 px wider than the last, as a seed outline's edges are, is cut by more than a
  /// lone corner and by less than the 0.5 px default tolerance (0.4472 here, 0.464 on the synthetic seed).
  static let stairsCut = 0.4472

  @Test func aStaircaseOfOnePixelRowsIsCutByMoreThanALoneCornerAndLessThanHalfAPixel() throws {
    let rows = 12
    var stairs: Loop<PanelPixels> = [Point(x: 5, y: 5)]
    for k in 0..<rows {
      let x = 10 + 2.5 * Double(k)
      stairs += [Point(x: x, y: 5 + Double(k)), Point(x: x, y: 6 + Double(k))]
    }
    stairs.append(Point(x: 5, y: 5 + Double(rows)))
    let t = try traceInk(picture(of: [stairs], width: 60, height: 30), ink: InkColor(hex: "000000"), tolerance: 16)
    let gap = hausdorff([t.loop], [stairs])
    #expect(abs(gap - Self.stairsCut) <= 0.005, "\(gap)")
    #expect(gap > Self.cornerCut + 0.05 && gap < 0.5)
  }

  /// Every step width from 1 to 4 px in quarter pixels, at several subpixel phases, stays under half a pixel.
  @Test func staircasesOfEveryStepWidthAndPhaseAreCutByLessThanHalfAPixel() throws {
    var worst = 0.0
    for quarter in 4...16 {
      let step = Double(quarter) / 4
      for phase in [0.0, 0.25, 0.5, 0.75] {
        let rows = 12
        var stairs: Loop<PanelPixels> = [Point(x: 5, y: 5)]
        for k in 0..<rows {
          let x = 10 + phase + step * Double(k)
          stairs += [Point(x: x, y: 5 + Double(k)), Point(x: x, y: 6 + Double(k))]
        }
        stairs.append(Point(x: 5, y: 5 + Double(rows)))
        let t = try traceInk(picture(of: [stairs], width: 70, height: 30), ink: InkColor(hex: "000000"), tolerance: 16)
        let gap = hausdorff([t.loop], [stairs])
        worst = max(worst, gap)
        #expect(gap < 0.5, "step \(step) phase \(phase): \(gap)")
      }
    }
    #expect(worst <= 0.4501, "\(worst)")
  }

  @Test func aShapeTouchingTheTopEdgeClosesAlongIt() throws {
    let box = rectangle(x: 10, y: 0, width: 10, height: 7)
    let t = try traceInk(picture(of: [box], width: 40, height: 30), ink: InkColor(hex: "000000"), tolerance: 16)
    #expect(hausdorff([t.loop], [box]) <= Self.cornerCut)
  }

  @Test func theNotchOutlineTracesWithinAFifthOfAPixel() throws {
    let t = try traceInk(Self.strip, ink: InkColor(hex: "000000"), tolerance: 16)
    let gap = hausdorff([t.loop], [Self.outline])
    #expect(gap <= 0.15, "\(gap)")
  }

  @Test func aColourInkOnADarkBackgroundGivesTheSameLoop() throws {
    let black = try traceInk(Self.strip, ink: InkColor(hex: "000000"), tolerance: 16)
    let colour = picture(
      of: [Self.outline], width: Self.width, height: Self.height, ink: (0xE0, 0xB0, 0x40),
      background: (0x20, 0x20, 0x20)
    )
    let t = try traceInk(colour, ink: InkColor(hex: "e0b040"), tolerance: 16)
    // two different colour pairs round to different 8-bit steps, so the loops agree to the quantisation of each
    #expect(hausdorff([t.loop], [black.loop]) <= 0.05)
    #expect(t.background.description == "202020")
  }

  @Test func aStrayColourOffTheInkLineLeavesTheResultUnchanged() throws {
    let plain = try traceInk(Self.strip, ink: InkColor(hex: "000000"), tolerance: 16)
    // a dark red block flush against the shape's right edge (the circle ends at x = 1536): it lies 82 units off the
    // ink-background line yet its coverage by projection is 0.74, so it would join the shape if the line test failed
    let touched = painting(Self.strip, PixelRect(x: 1536, y: 34, width: 6, height: 12), (100, 0, 0))
    let t = try traceInk(touched, ink: InkColor(hex: "000000"), tolerance: 16)
    #expect(t.loop == plain.loop)
    #expect(t.blobs == 1)
  }

  @Test func solidInkOffTheExactColourCountsOnlyWithinTheTolerance() throws {
    let black = try traceInk(Self.strip, ink: InkColor(hex: "000000"), tolerance: 16)
    let offBlack = picture(of: [Self.outline], width: Self.width, height: Self.height, ink: (8, 0, 0))
    // 8 units off black: inside a tolerance of 16, outside a tolerance of 4
    let t = try traceInk(offBlack, ink: InkColor(hex: "000000"), tolerance: 16)
    #expect(hausdorff([t.loop], [black.loop]) <= 0.05)
    #expect(t.blobs == 1)
    #expect(throws: NotchedError(.usage, "no pixel within 4 of 000000 in region 0,0,1800,80; nearest is 080000 at 8")) {
      try traceInk(offBlack, ink: InkColor(hex: "000000"), tolerance: 4)
    }
  }

  @Test func aSmallSpeckIsCountedAndTheLargestAreaTraced() throws {
    let plain = try traceInk(Self.strip, ink: InkColor(hex: "000000"), tolerance: 16)
    let speck = painting(Self.strip, PixelRect(x: 300, y: 40, width: 5, height: 5), (0, 0, 0))
    let t = try traceInk(speck, ink: InkColor(hex: "000000"), tolerance: 16)
    #expect(t.loop == plain.loop)
    #expect(t.blobs == 2)
  }

  @Test func aRegionPicksTheAreaToTrace() throws {
    let distractor = painting(Self.strip, PixelRect(x: 100, y: 10, width: 400, height: 60), (0, 0, 0))
    let whole = try traceInk(distractor, ink: InkColor(hex: "000000"), tolerance: 16)
    #expect(whole.blobs == 2)
    #expect(hausdorff([whole.loop], [rectangle(x: 100, y: 10, width: 400, height: 60)]) <= Self.cornerCut)
    let region = PixelRect(x: 1300, y: 0, width: 500, height: 80)
    let t = try traceInk(distractor, ink: InkColor(hex: "000000"), tolerance: 16, region: region)
    #expect(t.region == region)
    #expect(t.blobs == 1)
    #expect(hausdorff([t.loop], [Self.outline]) <= 0.15)
  }

  @Test func aRingTracesItsOuterEdge() throws {
    let box = rectangle(x: 10, y: 10, width: 30, height: 30)
    let hole = Array(rectangle(x: 18, y: 18, width: 14, height: 14).reversed())
    let t = try traceInk(
      picture(of: [box, hole], width: 60, height: 50), ink: InkColor(hex: "000000"), tolerance: 16)
    #expect(hausdorff([t.loop], [box]) <= Self.cornerCut)
  }

  @Test func noInkIsAUsageErrorNamingTheRegionAndTheNearestColour() {
    let empty = picture(coverage: [Double](repeating: 0, count: 100 * 20), width: 100, height: 20)
    #expect(
      throws: NotchedError(.usage, "no pixel within 16 of 000000 in region 0,0,100,20; nearest is 808080 at 222")
    ) {
      try traceInk(empty, ink: InkColor(hex: "000000"), tolerance: 16)
    }
  }

  @Test func inkTooCloseToTheBackgroundIsRefused() {
    let near = picture(
      of: [rectangle(x: 2, y: 2, width: 5, height: 5)], width: 20, height: 20, ink: (0, 0, 0), background: (10, 10, 10))
    #expect(throws: NotchedError.self) { try traceInk(near, ink: InkColor(hex: "000000"), tolerance: 16) }
  }

  @Test func aRegionOutsideThePictureIsRefused() {
    for region in [
      PixelRect(x: 1700, y: 0, width: 200, height: 80), PixelRect(x: 0, y: 0, width: 10, height: 81),
      PixelRect(x: -1, y: 0, width: 10, height: 10), PixelRect(x: 0, y: 0, width: 0, height: 10),
    ] {
      #expect(throws: NotchedError.self, "\(region)") {
        try traceInk(Self.strip, ink: InkColor(hex: "000000"), tolerance: 16, region: region)
      }
    }
  }

  /// The messages are shared by the command line (`--ink`) and MCP (`ink`), so they name no flag.
  @Test func errorsNameNoCommandLineFlag() {
    let text = "ink red: use six hex digits, RRGGBB, in sRGB"
    #expect(throws: NotchedError(.usage, text)) { try InkColor(hex: "red") }
    for bad in [-1.0, 443, .nan] {
      #expect(throws: NotchedError(.usage, "ink tolerance must be between 0 and 442")) {
        try traceInk(Self.strip, ink: InkColor(hex: "000000"), tolerance: bad)
      }
    }
  }

  static let flattenMessage = "the background is transparent; flatten the picture onto a solid colour first"

  @Test func inkOnATransparentBackgroundIsRefusedWithTheWayOut() {
    #expect(throws: NotchedError(.usage, Self.flattenMessage)) {
      try traceInk(transparent(Self.strip), ink: InkColor(hex: "000000"), tolerance: 16)
    }
    // a region of the same picture that holds mostly transparent pixels is refused as well
    let part = PixelRect(x: 1000, y: 0, width: 400, height: 80)
    #expect(throws: NotchedError(.usage, Self.flattenMessage)) {
      try traceInk(transparent(Self.strip), ink: InkColor(hex: "000000"), tolerance: 16, region: part)
    }
  }

  @Test func aPictureOpaqueEverywhereButItsInkHasNoBackgroundToCompare() throws {
    // all the ink, a little transparency: the transparent pixels are the only background there could be
    var rgba = [UInt8](repeating: 0, count: 10 * 10 * 4)
    for p in 0..<90 { rgba[p * 4 + 3] = 255 }
    let image = SRGBImage(width: 10, height: 10, rgba: rgba)
    #expect(throws: NotchedError(.usage, Self.flattenMessage)) {
      try traceInk(image, ink: InkColor(hex: "000000"), tolerance: 16)
    }
  }

  /// A sum of two region values must not be taken before the region is known to be small.
  @Test(arguments: [
    PixelRect(x: Int.max, y: 0, width: 1, height: 1), PixelRect(x: 0, y: Int.max, width: 1, height: 1),
    PixelRect(x: 0, y: 0, width: Int.max, height: 1), PixelRect(x: 0, y: 0, width: 1, height: Int.max),
    PixelRect(x: 1, y: 0, width: Int.max, height: 1), PixelRect(x: 0, y: 1, width: 1, height: Int.max),
    PixelRect(x: Int.max - 1, y: Int.max - 1, width: Int.max, height: Int.max),
    PixelRect(x: Int.min, y: 0, width: 1, height: 1), PixelRect(x: 0, y: 0, width: Int.min, height: 1),
  ])
  func aRegionOfHugeValuesIsAUsageErrorNotATrap(_ region: PixelRect) throws {
    let error = try #require(
      thrownError { _ = try traceInk(Self.strip, ink: InkColor(hex: "000000"), tolerance: 16, region: region) })
    #expect(error.code == .usage && error.message.contains("must lie inside the"), "\(error.message)")
  }

  @Test(arguments: ["000000", "#000000", "abcdef", "ABCDEF"])
  func hexColoursParse(_ text: String) throws {
    #expect(try InkColor(hex: text).description == text.replacingOccurrences(of: "#", with: "").lowercased())
  }

  @Test(arguments: ["", "#", "12345", "1234567", "gg0000", "#-12345", "0x0000"])
  func badHexColoursAreUsageErrors(_ text: String) {
    #expect(throws: NotchedError.self) { try InkColor(hex: text) }
  }
}
