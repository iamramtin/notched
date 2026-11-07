import Foundation
import NotchFitCore
import NotchedCore
import NotchedDesign
import Testing

@Suite struct StartBoxTests {
  /// macOS reports x 1330 to 1700 on Mac17,2: 185 × 32 pt at (665, 0), twice that in panel px.
  @Test func theReportedWidthIsRecentred() {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    #expect(start.left == 1327 && start.right == 1697 && start.width == 370)
    #expect(start.centre == 1512 && start.depth == 64)
    #expect(start.cornerX == 0 && start.cornerY == 0 && start.shoulder == 0)
  }

  @Test func anExistingSeedGivesItsFittedParameters() throws {
    let start = try #require(HandFit.start(from: try syntheticSeed()))
    #expect(start.left == 1328 && start.right == 1696 && start.depth == 64)
    #expect(abs(start.cornerX - 20) <= 1 && start.cornerX == start.cornerY && start.circular)
    #expect(start.shoulder <= 1)
  }
}

@Suite struct ClampTests {
  @Test func shouldersStopAtZeroAndHalfTheDepth() {
    var f = fit(depth: 64)
    f.setShoulder(-5)
    #expect(f.shoulder == 0)
    f.setShoulder(1000)
    #expect(f.shoulder == 32)
    #expect(f.maximumShoulder == 32)
  }

  @Test func cornersStayInsideTheBoxAndBelowTheShoulder() {
    var f = fit(halfWidth: 184, depth: 64, shoulder: 8)
    f.setCircularCorner(500)
    #expect(f.cornerX == 56 && f.cornerY == 56)  // depth 64 - shoulder 8
    f.toggleCircular()
    f.setCornerX(500)
    #expect(f.cornerX == 184 && f.cornerY == 56)
    f.setCornerY(-3)
    #expect(f.cornerY == 0)
  }

  @Test func shrinkingTheBoxPullsWhatHangsFromItIn() {
    var f = fit(depth: 64, corner: 20, shoulder: 8)
    f.setDepth(20)
    #expect(f.shoulder <= 10 && f.cornerY <= 20 - f.shoulder)
    f.setDepth(0)
    #expect(f.depth == 1)
    f.setHalfWidth(0)
    #expect(f.halfWidth == 1)
  }

  @Test func theShoulderCannotPushTheSidePastThePanel() {
    var f = fit(halfWidth: 1511, depth: 64)
    f.setShoulder(8)
    #expect(f.shoulder == 8 && f.maximumHalfWidth == 1504)
    f.setHalfWidth(1511)
    #expect(f.halfWidth == 1504)
  }

  @Test func valuesAreWholePixels() {
    var f = fit()
    f.setHalfWidth(184.6)
    f.setCircularCorner(10.4)
    #expect(f.halfWidth == 185 && f.cornerX == 10)
  }
}

@Suite struct SymmetryTests {
  static let fits: [HandFit] = [
    fit(), fit(halfWidth: 185, depth: 70, corner: 20), fit(corner: 12, shoulder: 8), fit(corner: 28, shoulder: 3),
    fit(halfWidth: 100, depth: 33, corner: 7, shoulder: 5),
  ]

  @Test(arguments: fits) func theContourMirrorsAboutTheCentre(_ f: HandFit) {
    let contour = f.shape.contour()
    let mirrored = Set(contour.map { "\(($0.x * 1e6).rounded()),\(($0.y * 1e6).rounded())" })
    for p in contour {
      let m = Point<PanelPixels>(x: 2 * f.centre - p.x, y: p.y)
      #expect(mirrored.contains("\((m.x * 1e6).rounded()),\((m.y * 1e6).rounded())"), "\(p)")
    }
  }

  @Test(arguments: fits) func theDotsMirrorAboutTheCentre(_ f: HandFit) {
    let dots = Set(f.dots)
    #expect(dots.count == f.dots.count, "no pixel twice")
    for d in dots { #expect(dots.contains(PanelPixel(column: 3024 - 1 - d.column, row: d.row)), "\(d)") }
  }

  @Test func ellipticalCornersMirrorToo() {
    var f = fit(corner: 20, shoulder: 4)
    f.toggleCircular()
    f.setCornerX(14)
    f.setCornerY(26)
    let dots = Set(f.dots)
    for d in dots { #expect(dots.contains(PanelPixel(column: 3024 - 1 - d.column, row: d.row))) }
    let xs = f.shape.contour().map(\.x)
    #expect(abs((xs.min()! + xs.max()!) / 2 - 1512) < 1e-9)
  }
}

@Suite struct DotTests {
  /// One dot is one panel pixel just outside the edge: columns 1327 and 1696 for edges 1328 and 1696.
  @Test func dotsSitJustOutsideTheEdge() {
    let f = fit(halfWidth: 184, depth: 64)
    let columns = Set(f.dots.filter { $0.row < 60 }.map(\.column))
    #expect(columns == [1327, 1696])
    #expect(f.dots.filter { $0.row == 64 }.count > 100)
    #expect(!f.dots.contains { $0.row > 64 })
  }

  @Test func everyPixelAlongTheSideHasADot() {
    let f = fit(halfWidth: 184, depth: 64)
    let rows = f.dots.filter { $0.column == 1696 && $0.row < 60 }.map(\.row).sorted()
    #expect(rows == Array(0..<60))
  }

  /// No gap in the ring: every dot touches the next in the ordering, corners and shoulders included.
  @Test func theRingIsContinuous() {
    var f = fit(corner: 20, shoulder: 8)
    for squareness in [2.0, 3.5] {
      f.setExponent(squareness)
      let right = f.dots.filter { $0.column >= 1512 }
      for (a, b) in zip(right, right.dropFirst()) {
        #expect(abs(a.column - b.column) <= 1 && abs(a.row - b.row) <= 1, "\(a) then \(b) at \(squareness)")
      }
    }
  }

  @Test func dotsAreOrderedAlongTheOutline() {
    let f = fit(corner: 20)
    let right = f.dots.filter { $0.column >= 1512 }
    // down the right side, around the corner, along the bottom towards the centre
    #expect(right.first?.row == 0)
    let rows = right.map(\.row)
    #expect(rows == rows.sorted())
    #expect(right.last.map { $0.row >= 62 } == true)
  }

  // MARK: against the synthetic seed

  @Test func snugAtWidth368() throws {
    let housing = try Housing()
    let f = fit(halfWidth: 184)
    #expect(housing.hiddenDots(f, rows: 0..<40) == 0)
    #expect(housing.slack(f, rows: 0..<40) == 0)
  }

  @Test func hiddenAtWidth366() throws {
    let housing = try Housing()
    let f = fit(halfWidth: 183)
    let dots = f.dots.filter { $0.row < 40 }
    #expect(dots.count > 0 && Set(dots.map(\.column)) == [1328, 1695])
    #expect(housing.hiddenDots(f, rows: 0..<40) == dots.count)
  }

  @Test func oneSlackPixelOnEachSideAtWidth370() throws {
    let housing = try Housing()
    let f = fit(halfWidth: 185)
    #expect(housing.hiddenDots(f, rows: 0..<40) == 0)
    #expect(housing.slack(f, rows: 0..<40) == 2 * 40)
    let columns = Set(f.dots.filter { $0.row < 40 }.map(\.column))
    #expect(columns == [1326, 1697])
  }

  @Test func cornersAreSnugAtRadius20() throws {
    let housing = try Housing()
    let f = fit(corner: 20)
    #expect(housing.hiddenDots(f) == 0)
    #expect(housing.slack(f) <= 4)
  }

  @Test func cornersLeaveSlackAt12AndHideDotsAt28() throws {
    let housing = try Housing()
    let tight = fit(corner: 12)
    #expect(housing.hiddenDots(tight) == 0)
    #expect(housing.slack(tight) > 20)
    let wide = fit(corner: 28)
    #expect(housing.hiddenDots(wide) > 20)
  }

  @Test func shouldersAreSnugAtZero() throws {
    let housing = try Housing()
    let f = fit(corner: 20, shoulder: 0)
    #expect(housing.hiddenDots(f) == 0)
    #expect(housing.slack(f) <= 4)
  }

  /// The seed has no shoulder, so a shoulder only adds slack and hides nothing.
  @Test func aShoulderOnlyAddsSlackToTheSeed() throws {
    let housing = try Housing()
    let none = fit(corner: 20, shoulder: 0)
    let some = fit(corner: 20, shoulder: 8)
    #expect(housing.hiddenDots(some) == 0)
    #expect(housing.slack(some) > housing.slack(none) + 10)
  }
}

@Suite struct ContourTests {
  static let fits: [HandFit] = [
    fit(), fit(halfWidth: 185, depth: 70, corner: 20), fit(corner: 12, shoulder: 8), fit(corner: 28, shoulder: 3),
  ]

  @Test(arguments: fits) func closedClockwiseAndFinelySpaced(_ f: HandFit) {
    let contour = f.shape.contour()
    for (i, a) in contour.enumerated() {
      let gap = a.distance(to: contour[(i + 1) % contour.count])
      #expect(gap <= 0.25 && gap > 0, "vertices \(i) and \(i + 1) are \(gap) apart")
    }
    #expect(signedArea(contour) > 0)
  }

  @Test(arguments: fits) func runsAlongTheTopBorder(_ f: HandFit) {
    let contour = f.shape.contour()
    let top = contour.filter { $0.y == 0 }
    #expect(top.map(\.x).min() == f.left - f.shoulder)
    #expect(top.map(\.x).max() == f.right + f.shoulder)
    #expect(contour.first == Point(x: f.left - f.shoulder, y: 0))
    #expect(contour.allSatisfy { $0.y >= 0 && $0.y <= f.depth })
    // the first stretch is the top edge, left to right
    #expect(contour[1].y == 0 && contour[1].x > contour[0].x)
  }

  @Test func theBoxIsExact() {
    let f = fit(halfWidth: 184, depth: 64)
    #expect(abs(signedArea(f.shape.contour()) - 368 * 64) < 1e-6)
  }

  /// The circular fit is the model NotchedDesign fits: same outline.
  @Test func circularCornersAndShouldersMatchTheDesignModel() {
    let f = fit(corner: 20, shoulder: 8)
    let model = NotchModel(left: 1328, right: 1696, depth: 64, cornerRadius: 20, shoulderRadius: 8)
    let mine = f.shape.contour()
    let theirs = Array(model.outline)
    #expect(abs(signedArea(mine) - signedArea(theirs)) < 0.5)
    for p in mine {
      let d = theirs.map { $0.distance(to: p) }.min()!
      #expect(d < 0.15, "\(p) is \(d) from the model")
    }
  }

  @Test func ellipticalCornersAreQuarterEllipses() {
    var f = fit(corner: 20)
    f.toggleCircular()
    f.setCornerX(10)
    f.setCornerY(30)
    // the corner's area: a quarter ellipse of semi-axes 10 and 30 leaves 30 × 10 - pi/4 × 300 out of its box
    let removed = 368.0 * 64 - abs(signedArea(f.shape.contour()))
    #expect(abs(removed - 2 * (10 * 30 - Double.pi / 4 * 10 * 30)) < 0.2)
  }
}
