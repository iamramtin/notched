import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

/// The app's probe path on a simulated island-style stadium on the top edge: `makeProbe` and `probeSeedOutcome`, which
/// the probe's completion in `AppModel.startProbe` runs, then `Storage.saveSeed`.
struct TopEdgeProbeTests {
  private let key = ProfileKey(
    modelIdentifier: "Test5,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1, displayProduct: 1)
  private let fingerprint = Fingerprint(reportedNotch: nil, scale: 2)
  private let centre = 1512.0
  private let halfLength = 50.0
  private let radius = 18.0

  /// Half the width of the stadium at the middle of row `y`.
  private func halfWidth(_ y: Int) -> Double {
    let dy = Double(y) + 0.5 - radius
    return halfLength + max(0, radius * radius - dy * dy).squareRoot()
  }

  /// The simulated eye: a lit pixel shows when its middle lies outside the stadium.
  private func shows(_ q: ProbeQuestion) -> Bool {
    let rows = Int(2 * radius)
    guard q.row < rows else { return true }
    switch q.side {
    case .bottom: return false
    case .left, .right: return abs(Double(q.column) + 0.5 - centre) > halfWidth(q.row)
    }
  }

  /// The reported rectangle of the stadium's box, started as the app starts a probe.
  private func start() -> RowMask {
    let r = PixelRect(x: Int(centre - halfLength - radius), y: 0, width: Int(2 * (halfLength + radius)), height: 36)
    return probeStart(reported: r, model: key.modelIdentifier, panelWidth: 3024, panelHeight: 1964, radius: 9)
  }

  private func finished(kind: CutoutKind) -> Probe {
    var probe = makeProbe(start: start(), kind: kind)
    var n = 0
    while let q = probe.question, n < 5000 {
      probe.answer(visible: shows(q))
      n += 1
    }
    return probe
  }

  private func outcome(_ probe: Probe, kind: CutoutKind) throws -> ProbeSeedOutcome {
    try probeSeedOutcome(
      probe, kind: kind, key: key, fingerprint: fingerprint, contributor: "t", date: "2026-11-07")
  }

  @Test func aHoleProbeAsksEveryRowAndNotchProbeKeepsItsSpotChecks() {
    #expect(defaultProbeRows(start(), kind: .hole) == Array(0..<36))
    #expect(defaultProbeRows(start(), kind: .notch).count < 36)
  }

  /// `makeProbe` passes the kind on: a notch's spot-check rows leave the stadium's other rows at their start value, so
  /// the probe's mask misses the truth, where a hole probe's does not.
  @Test func makeProbePassesTheKindOn() {
    func worst(_ kind: CutoutKind) -> Double {
      let got = finished(kind: kind).result(updated: "d")
      return (0..<36).reduce(0.0) { w, y in
        max(w, abs(got.rows[y][1] - (centre + halfWidth(y))), abs(got.rows[y][0] - (centre - halfWidth(y))))
      }
    }
    #expect(worst(.hole) <= 1)
    #expect(worst(.notch) > 1)
  }

  @Test func aTopEdgeStadiumMakesAHoleSeedSavedToTheHoleFile() throws {
    try withTemporaryStorageRoot {
      let probe = finished(kind: .hole)
      guard case .seed(let p) = try outcome(probe, kind: .hole) else {
        Issue.record("no seed: \(probe.seedProblems(updated: "d", kind: .hole))")
        return
      }
      #expect(p.resolvedCutout == .hole(.topEdge))
      try Storage.saveSeed(p, kind: .hole)
      #expect(Storage.loadSeed(key, kind: .hole)?.resolvedCutout == .hole(.topEdge))
      #expect(Storage.loadSeed(key, kind: .notch) == nil)
      #expect(Storage.availableSeedKinds(key) == [.hole])
    }
  }

  @Test func theSameProbeAsANotchIsRefused() throws {
    let probe = finished(kind: .hole)
    guard case .problems(let problems) = try outcome(probe, kind: .notch) else {
      Issue.record("a stadium made a notch seed")
      return
    }
    #expect(!problems.isEmpty)
  }

  @MainActor @Test func theEnvironmentNamesTheKindAndDefaultsToANotch() {
    #expect(AppModel.probeKind(environment: [:]) == .notch)
    #expect(AppModel.probeKind(environment: ["NOTCHED_MEASURE_PROBE_KIND": "hole"]) == .hole)
    #expect(AppModel.probeKind(environment: ["NOTCHED_MEASURE_PROBE_KIND": "other"]) == .notch)
  }
}
