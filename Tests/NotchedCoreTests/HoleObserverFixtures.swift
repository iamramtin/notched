// Fixtures for the hole observer tests: circles and stadiums as outlines of N5's `HoleModel`, and measures of a plan
// against the model it was made from.
import Foundation
import NotchedCore
import NotchedDesign

enum HoleRig {
  static let panelWidth = 3024, panelHeight = 1964

  static func outline(_ m: HoleModel) -> [Point<PanelPixels>] { try! m.outline(step: 0.2) }

  /// Truth and start of the simulated sessions: a circle of radius 20 at (1512, 60) and a start 1 to 2 px off it, as a
  /// 1 px hand fit would be.
  static let circleTruth = HoleModel.circle(centre: Point(x: 1512, y: 60), radius: 20)
  static let circleStart = HoleModel.circle(centre: Point(x: 1512.8, y: 59.3), radius: 19)
  /// A horizontal stadium of half length 50 and radius 18 at (1512, 70), and its hand-fit-like start.
  static let stadiumTruth = HoleModel.stadium(centre: Point(x: 1512, y: 70), halfLength: 50, radius: 18, angle: 0)
  static let stadiumStart = HoleModel.stadium(
    centre: Point(x: 1511.4, y: 70.6), halfLength: 51, radius: 17.2, angle: 0)

  /// The shapes the plan tests run over, by name.
  static let planShapes: [(name: String, model: HoleModel)] = [
    ("circle r12", .circle(centre: Point(x: 1512, y: 40), radius: 12)),
    ("circle r20", circleTruth),
    ("circle r40", .circle(centre: Point(x: 1512, y: 80), radius: 40)),
    ("circle r60", .circle(centre: Point(x: 1512, y: 90), radius: 60)),
    ("horizontal stadium", stadiumTruth),
    ("vertical stadium", .stadium(centre: Point(x: 1512, y: 120), halfLength: 50, radius: 18, angle: Double.pi / 2)),
    ("tilted stadium", .stadium(centre: Point(x: 1512, y: 70), halfLength: 50, radius: 18, angle: 0.3)),
    ("centre circle", .circle(centre: Point(x: 1512, y: 982), radius: 20)),
    ("centre stadium", .stadium(centre: Point(x: 1512, y: 982), halfLength: 50, radius: 18, angle: 0)),
  ]

  static func plan(_ m: HoleModel, counts: PlanCounts = PlanCounts()) throws -> [SamplePoint] {
    try samplePlan(contour: outline(m), panelWidth: panelWidth, panelHeight: panelHeight, counts: counts)
  }

  /// The plan's points that are measured, not calibration.
  static func measured(_ plan: [SamplePoint]) -> [SamplePoint] { plan.filter { !$0.task.isCalibration } }

  /// The unit outward normal of the model at `p`, by the gradient of its signed distance.
  static func trueNormal(_ m: HoleModel, at p: Point<PanelPixels>) -> Vector<PanelPixels> {
    let e = 1e-3
    let gx = m.distance(to: Point(x: p.x + e, y: p.y)) - m.distance(to: Point(x: p.x - e, y: p.y))
    let gy = m.distance(to: Point(x: p.x, y: p.y + e)) - m.distance(to: Point(x: p.x, y: p.y - e))
    return Vector<PanelPixels>(dx: gx, dy: gy).unit
  }

  /// The plan's measured places round the model's outline: arc position and whether the place is on an arc class, in
  /// order of arc, one per place (a vernier point and its twin are one place), and the outline's length.
  static func places(_ plan: [SamplePoint], of m: HoleModel) -> (places: [(arc: Double, curved: Bool)], length: Double)
  {
    let o = outline(m)
    var cum: [Double] = [0]
    for i in o.indices { cum.append(cum[i] + o[i].distance(to: o[(i + 1) % o.count])) }
    var out: [(arc: Double, curved: Bool)] = []
    let ids = Set(plan.map(\.id))
    for p in measured(plan) where !(p.task == .matching && ids.contains("V-" + p.id.dropFirst(2))) {
      let k = o.indices.min { o[$0].distance(to: p.point) < o[$1].distance(to: p.point) }!
      out.append((cum[k], p.segment.isCurved))
    }
    return (out.sorted { $0.arc < $1.arc }, cum.last!)
  }

  /// Each cyclic gap between neighbouring places, with whether both ends are on arcs.
  static func gaps(_ plan: [SamplePoint], of m: HoleModel) -> [(gap: Double, curved: Bool)] {
    let (p, length) = places(plan, of: m)
    var out = [(gap: p[0].arc + length - p.last!.arc, curved: p[0].curved && p.last!.curved)]
    for (a, b) in zip(p, p.dropFirst()) { out.append((b.arc - a.arc, a.curved && b.curved)) }
    return out
  }
}

// Simulated sessions of a hole, on the rig's key and fingerprint (a notched Mac's: the reduction must not read its
// reported rectangle for a hole), with the eye over the hole's centre at 50 cm and reflection alignment.
extension HoleRig {
  static func header(start: HoleModel, seed: UInt64, date: String) throws -> SessionHeader {
    let contour = outline(start)
    return SessionHeader(
      tool: Notched.version, date: date, observer: "sim", simulated: true, glass: .glossy, alignment: .reflection,
      colourProfile: "simulated", subpixels: .assumed, key: ObserverRig.key, fingerprint: ObserverRig.fingerprint,
      start: contour,
      plan: try samplePlan(contour: contour, panelWidth: panelWidth, panelHeight: panelHeight), seed: seed)
  }

  /// A whole simulated session's log.
  static func log(truth: HoleModel, start: HoleModel, seed: UInt64, date: String) throws -> TrialLog {
    var o = SimulatedObserver(
      truth: outline(truth), eye: CameraCentre(x: truth.centre.x, y: truth.centre.y, z: 5000), seed: seed ^ 0xabcdef)
    o.depth = 5
    let run = try simulateSession(header: try header(start: start, seed: seed, date: date), observer: &o)
    return try TrialLog.parse(try run.logBytes())
  }

  /// Three sessions of the circle and of the stadium, seeds 1 to 3 on three dates, made once.
  static let sessions: [String: [TrialLog]] = {
    var out: [String: [TrialLog]] = [:]
    for (name, truth, start) in [("circle", circleTruth, circleStart), ("stadium", stadiumTruth, stadiumStart)] {
      out[name] = (1...3).map { k in
        try! log(truth: truth, start: start, seed: UInt64(k), date: "2026-11-0\(k + 2)")
      }
    }
    return out
  }()
}
