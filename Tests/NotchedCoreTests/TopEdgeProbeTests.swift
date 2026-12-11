// The panel probe on a hole that lies on the top edge: an island-style stadium, so row 0 is narrow, the edges widen
// down to the stadium's middle and narrow again, and the start is the reported rectangle.
import Foundation
import NotchedCore
import Testing

/// A horizontal stadium of half length `halfLength` and radius `radius` with its top side on y = 0, as a mask: each
/// row's edges are the mean over the row's height, as a mask row's span is, and a last row only partly covered has its
/// share as a third value.
func stadiumTruth(centreX: Double = 1512, halfLength: Double = 50, radius: Double = 18) -> RowMask {
  let height = 2 * radius
  let count = Int(height.rounded(.up))
  func halfWidth(_ y: Double) -> Double {
    halfLength + max(0, radius * radius - (y - radius) * (y - radius)).squareRoot()
  }
  var rows: [[Double]] = []
  for y in 0..<count {
    let covered = min(1, height - Double(y))
    var w = 0.0
    for k in 0..<200 { w += halfWidth(Double(y) + covered * (Double(k) + 0.5) / 200) / 200 }
    rows.append(covered < 1 ? [centreX - w, centreX + w, covered] : [centreX - w, centreX + w])
  }
  return RowMask(model: "Test5,1", panelWidth: 3024, panelHeight: 1964, rows: rows, source: "truth", updated: "")
}

@Suite struct TopEdgeProbeTests {
  /// The reported rectangle of the stadium's bounding box, with rounded lower corners as the app starts a probe.
  func start(of truth: RowMask, off: Double = 0) -> RowMask {
    let left = Int(truth.rows.map { $0[0] }.min()!.rounded(.down))
    let right = Int(truth.rows.map { $0[1] }.max()!.rounded(.up))
    let r = PixelRect(x: left, y: 0, width: right - left, height: truth.rows.count)
    return probeStart(
      reported: r, model: truth.model, panelWidth: truth.panelWidth, panelHeight: truth.panelHeight,
      radius: Double(r.height) / 4)
  }

  @Test func theTruthIsNarrowAtTheTopWidestInTheMiddleAndNarrowAtTheBottom() {
    let t = stadiumTruth()
    let widths = t.rows.map { $0[1] - $0[0] }
    #expect(t.rows.count == 36 && widths[0] < widths[18] - 6 && widths[35] < widths[18] - 6)
    #expect(zip(widths, widths.dropFirst()).prefix(17).allSatisfy { $0 <= $1 })
    #expect(zip(widths, widths.dropFirst()).suffix(18).allSatisfy { $0 >= $1 })
  }

  @Test func theDefaultRowsAreEveryRowOfATopEdgeHole() {
    let t = stadiumTruth()
    #expect(defaultProbeRows(start(of: t), kind: .hole) == Array(0..<36))
    // a notch keeps its spot checks
    #expect(defaultProbeRows(straightMask()) == [0, 16, 32, 47])
  }

  @Test(arguments: [(18.0, 50.0), (18.0, 30.0), (22.0, 44.0)])
  func everyEdgeIsRecoveredWithinAHalfPixel(radius: Double, halfLength: Double) {
    let truth = stadiumTruth(halfLength: halfLength, radius: radius)
    let s = start(of: truth)
    let rows = defaultProbeRows(s, kind: .hole)
    var probe = Probe(start: s, rows: rows)
    let questions = runProbe(&probe, truth: truth)
    let got = probe.result(updated: "test")
    let err = worstEdgeError(got, truth, rows: Array(0..<truth.rows.count))
    #expect(err <= 0.5 && probe.unresolved.isEmpty, "worst \(err), unresolved \(probe.unresolved)")
    #expect(probe.refusal == nil && probe.placed == probe.edgeCount)
    // the bottom edge lies in the first row that shows, and is set to that row's middle: a half row past the truth's
    // whole rows, within the half pixel
    #expect(got.rows.count == truth.rows.count + 1 && got.rows.last?.count == 3 && got.rows.last?[2] == 0.5)
    #expect(abs(Double(truth.rows.count) - (Double(got.rows.count - 1) + 0.5)) <= 0.5)
    // the ends are 14 px from the reported rectangle: the window of 8 px is extended once, and every other edge is
    // placed in six questions or fewer
    #expect(questions.values.allSatisfy { $0 <= 10 }, "most \(questions.values.max() ?? 0)")
    #expect(
      questions.filter { $0.value > 6 }.keys.allSatisfy { k in
        ["0", "1", "2", "3", "4", "5"].contains { k.hasPrefix($0 + " ") }
          || (Int(k.split(separator: " ")[0]) ?? 0) >= truth.rows.count - 6
      })
  }

  @Test func aStartThatIsOffStillRecoversEveryEdge() {
    let truth = stadiumTruth()
    let s = shiftedMask(start(of: truth), left: 3, right: -3)
    var probe = Probe(start: s, rows: defaultProbeRows(s, kind: .hole))
    _ = runProbe(&probe, truth: truth)
    let err = worstEdgeError(probe.result(updated: "test"), truth, rows: Array(0..<truth.rows.count))
    #expect(err <= 0.5 && probe.unresolved.isEmpty, "worst \(err), unresolved \(probe.unresolved)")
  }

  @Test func theResultSeedsASessionAsAHole() throws {
    let truth = stadiumTruth()
    let s = start(of: truth)
    var probe = Probe(start: s, rows: defaultProbeRows(s, kind: .hole))
    _ = runProbe(&probe, truth: truth)
    #expect(
      probe.seedProblems(updated: "test", kind: .hole).isEmpty, "\(probe.seedProblems(updated: "test", kind: .hole))")
    // the seed profile states the hole, validates, and plans as a hole
    let key = ProfileKey(
      modelIdentifier: "Test5,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1, displayProduct: 1)
    let seed = try? seedProfile(
      from: probe.result(updated: "test"), key: key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      method: .probe, contributor: "test", date: "2026-11-03", cutout: .hole(.topEdge))
    #expect(seed?.resolvedCutout == .hole(.topEdge))
    #expect(try seed.map { try validateProfile(bytes: try $0.fileBytes()).problems } == [])
    #expect(
      (try? seed.map { try samplePlan(contour: $0.polygon, panelWidth: 3024, panelHeight: 1964, seedKind: .hole) })
        != nil)
    // as a notch its sides are missing, and the plan says so
    #expect(!probe.seedProblems(updated: "test").isEmpty)
    #expect(seedOutliers(probe.result(updated: "test"), placed: (probe.placedLeft, probe.placedRight)).isEmpty)
  }

  /// A row mask has one non-empty span per row from the top edge, so a circle inside the panel cannot be held: the
  /// empty rows above it are refused.
  @Test func anInteriorHoleHasNoRowMask() throws {
    var rows = [[Double]](repeating: [1480, 1480], count: 22)
    for y in 0..<28 {
      let dy = Double(y) + 0.5 - 14
      let half = max(0, 196 - dy * dy).squareRoot()
      rows.append([1480 - half, 1480 + half])
    }
    let mask = RowMask(model: "Test6,1", panelWidth: 3024, panelHeight: 1964, rows: rows, source: "truth", updated: "")
    do {
      _ = try mask.rowContour()
      Issue.record("a mask with empty rows made a contour")
    } catch let e as NotchedError {
      #expect(e.message.contains("has no span"), "\(e.message)")
    }
  }

  /// The notch's default rows leave a top-edge hole's rows between the spot checks at their start value.
  @Test func theNotchRowsLeaveTopEdgeRowsUnprobed() {
    let truth = stadiumTruth()
    let s = start(of: truth)
    let rows = defaultProbeRows(s)
    #expect(rows.count < truth.rows.count)
    var probe = Probe(start: s, rows: rows)
    _ = runProbe(&probe, truth: truth)
    #expect(worstEdgeError(probe.result(updated: "test"), truth, rows: Array(0..<truth.rows.count)) > 0.5)
  }
}
