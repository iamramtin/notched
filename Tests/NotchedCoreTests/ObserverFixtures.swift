// Fixtures for observer tests: a notch-like truth, a start contour 1 to 2 px off it (like an eye-set mask), and a
// simulated session.
import Foundation
import NotchedCore

enum ObserverRig {
  static let panelWidth = 3024, panelHeight = 1964
  /// 368×64 px at x 1328: a circular left corner of radius 20, a superellipse right corner (n 4) of radius 24, and
  /// shoulders of radius 6 flaring into the top edge.
  static let truth = notchOutline(
    x: 1328, width: 368, height: 64, radius: 20, exponent: 2, rightRadius: 24, rightExponent: 4, shoulder: 6)
  /// The truth as row spans, for the simulated probe.
  static let truthRows: RowMask = {
    let p = try! Profile(
      id: "truth", key: key, fingerprint: fingerprint, contour: truth.map { ContourVertex(x: $0.x, y: $0.y, sigma: 0) },
      status: .seed, scope: .device
    ).sealed()
    let spans = try! rowSpans(p)
    return RowMask(
      model: "Test1,1", panelWidth: panelWidth, panelHeight: panelHeight,
      rows: spans.rows.map { $0.rowCoverage > 0.999 ? [$0.left, $0.right] : [$0.left, $0.right, $0.rowCoverage] },
      source: "truth", updated: "")
  }()

  /// The start: the reported rectangle with circular corners of radius 16 (the original approximation), refined by the
  /// panel probe answered by a simulated eye, then traced through the probed rows. Within half a pixel per row.
  static let start: [Point<PanelPixels>] = {
    let rough = circleCornerMask(
      model: "Test1,1", panelWidth: panelWidth, panelHeight: panelHeight, rect: rect(1328, 0, 368, 64), radius: 16)
    var probe = Probe(start: rough, rows: defaultProbeRows(rough))
    _ = runProbe(&probe, truth: truthRows)
    return try! probe.result(updated: "").rowContour().contour
  }()
  static let key = ProfileKey(
    modelIdentifier: "Test1,1", panelWidth: panelWidth, panelHeight: panelHeight, displayVendor: 0, displayProduct: 0)
  /// The rectangle macOS would report: whole points around the truth.
  static let fingerprint = Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2)
  /// The eye centred over the notch at 50 cm (5000 px at a 0.1 mm pitch).
  static let eye = CameraCentre(x: 1512, y: 32, z: 5000)

  /// A hand-fit-like start, as NotchFit makes: symmetric circular corners of radius 18 on a rectangle 1.1 px narrower
  /// and 0.7 px shorter than the truth, 0.7 px right. The truth's right corner is a squarer superellipse, so the start
  /// is up to 2.2 px off there.
  static let roughStart = notchOutline(x: 1328.7, width: 366.9, height: 63.3, radius: 18, exponent: 2, shoulder: 5)

  static func header(
    seed: UInt64, date: String = "2026-11-03", start: [Point<PanelPixels>] = ObserverRig.start,
    tool: String = Notched.version, simulated: Bool = true, subpixels: SubpixelLayout = .assumed
  ) throws -> SessionHeader {
    SessionHeader(
      tool: tool, date: date, observer: "sim", simulated: simulated, glass: .glossy, alignment: .reflection,
      colourProfile: "simulated", subpixels: subpixels,
      key: key, fingerprint: fingerprint, start: start,
      plan: try samplePlan(contour: start, panelWidth: panelWidth, panelHeight: panelHeight), seed: seed)
  }

  static func observer(seed: UInt64) -> SimulatedObserver {
    var o = SimulatedObserver(truth: truth, eye: eye, seed: seed)
    o.depth = 5
    return o
  }

  /// A whole simulated session's log.
  static func log(
    seed: UInt64, date: String = "2026-11-03", start: [Point<PanelPixels>] = ObserverRig.start,
    tool: String = Notched.version, simulated: Bool = true, subpixels: SubpixelLayout = .assumed,
    configure: (inout SimulatedObserver) -> Void = { _ in }
  ) throws -> TrialLog {
    var o = observer(seed: seed ^ 0xabcdef)
    configure(&o)
    let run = try simulateSession(
      header: try header(seed: seed, date: date, start: start, tool: tool, simulated: simulated, subpixels: subpixels),
      observer: &o)
    return try TrialLog.parse(try run.logBytes())
  }

  /// The true edge offset along each point's normal, as the eye sees it (parallax included).
  static func trueOffset(_ p: SamplePoint, observer o: SimulatedObserver) -> Double {
    crossingOffset(o.apparent, from: p.point, along: p.normal) ?? .nan
  }

  /// The truth without its run along the panel's top edge: the outline the housing makes. A normal near a shoulder
  /// can cross the panel's edge before the outline; the edge is not what is measured.
  static let outline: [Point<PanelPixels>] = try! splitAtTopEdge(truth).open

  /// Orthographic truth offset (no parallax): where the line along the point's normal crosses the outline, nearest
  /// the point.
  static func orthographicOffset(_ p: SamplePoint) -> Double {
    var best: Double?
    for i in 0..<(outline.count - 1) {
      let a = outline[i]
      let e = outline[i + 1] - a
      let n = p.normal
      let denom = n.dx * e.dy - n.dy * e.dx
      guard abs(denom) > 1e-12 else { continue }
      let w = a - p.point
      let t = (w.dx * e.dy - w.dy * e.dx) / denom
      let u = (w.dx * n.dy - w.dy * n.dx) / denom
      guard u >= 0, u <= 1 else { continue }
      if best == nil || abs(t) < abs(best!) { best = t }
    }
    return best ?? .nan
  }
}
