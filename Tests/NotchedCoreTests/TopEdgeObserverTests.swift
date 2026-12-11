// The observer method on a hole that lies on the top edge (an island-style stadium): the sample plan, and recovery of
// the hole from simulated sessions.
import Foundation
@_spi(Testing) import NotchedCore
import NotchedDesign
import Testing

enum IslandRig {
  /// The truth, and a start 1 to 2 px off it that still meets the top edge, as a hand fit or a probe would give.
  static let truth = HoleModel.stadium(centre: Point(x: 1512, y: 18), halfLength: 50, radius: 18, angle: 0)
  static let start = HoleModel.stadium(centre: Point(x: 1511.4, y: 17.6), halfLength: 51, radius: 17.6, angle: 0)

  static func plan(_ m: HoleModel = truth, counts: PlanCounts = PlanCounts()) throws -> [SamplePoint] {
    try samplePlan(
      contour: HoleRig.outline(m), panelWidth: HoleRig.panelWidth, panelHeight: HoleRig.panelHeight, counts: counts,
      seedKind: .hole)
  }

  static func log(seed: UInt64, date: String) throws -> TrialLog {
    let contour = HoleRig.outline(start)
    let header = SessionHeader(
      tool: Notched.version, date: date, observer: "sim", simulated: true, glass: .glossy, alignment: .reflection,
      colourProfile: "simulated", subpixels: .assumed, key: ObserverRig.key, fingerprint: ObserverRig.fingerprint,
      start: contour, plan: try plan(start), seed: seed)
    var o = SimulatedObserver(
      truth: HoleRig.outline(truth), eye: CameraCentre(x: 1512, y: 18, z: 5000), seed: seed ^ 0xabcdef)
    o.depth = 5
    return try TrialLog.parse(try simulateSession(header: header, observer: &o).logBytes())
  }

  static let sessions: [TrialLog] = (1...3).map { try! log(seed: UInt64($0), date: "2026-11-0\($0 + 2)") }
}

@Suite struct TopEdgePlanTests {
  @Test func theSeedKindDecidesWhetherAContourOnTheEdgeIsAHole() throws {
    let o = HoleRig.outline(IslandRig.truth)
    let hole = try samplePlan(contour: o, panelWidth: 3024, panelHeight: 1964, seedKind: .hole)
    #expect(hole.filter { !$0.task.isCalibration }.allSatisfy { $0.segment.isHole })
    // as a notch it has no sides, and the plan says so
    for kind in [nil, CutoutKind.notch] {
      #expect(throws: NotchedError.self) {
        try samplePlan(contour: o, panelWidth: 3024, panelHeight: 1964, seedKind: kind)
      }
    }
    // a contour inside the panel is no notch
    #expect(throws: NotchedError.self) {
      try samplePlan(
        contour: HoleRig.outline(HoleRig.stadiumTruth), panelWidth: 3024, panelHeight: 1964, seedKind: .notch)
    }
  }

  @Test func thePlanCoversTheContourOffTheEdge() throws {
    let model = IslandRig.truth
    let plan = try IslandRig.plan()
    let measured = HoleRig.measured(plan)
    #expect(measured.count <= 64 && Set(plan.map(\.id)).count == plan.count)
    for p in measured {
      #expect(abs(model.distance(to: p.point)) <= 0.05, "\(p.id) is off the contour")
      // none lies on the run along the edge: that border is not measured
      #expect(!(p.point.y < 0.05 && p.point.x > 1462 && p.point.x < 1562), "\(p.id) is on the top edge")
      // the reference spot and every stimulus stay on the panel
      if let r = p.reference { #expect(r.y >= 4 && r.x > 0 && r.x < 3024, "\(p.id): reference \(r)") }
      let truth = HoleRig.trueNormal(model, at: p.point)
      #expect(p.normal.dot(truth) > 0.99, "\(p.id): normal \(p.normal)")
    }
    // the arcs, and the bottom's straight stretch with vernier near each end, each with its matching twin
    let classes = Set(measured.map(\.segment))
    #expect(classes.isSuperset(of: [.holeArcRight, .holeArcLeft, .holeArcBottom, .holeBottom]))
    let vernier = plan.filter { $0.task == .vernier }
    #expect(vernier.count == 4 && vernier.allSatisfy { $0.segment == .holeBottom })
    for v in vernier { #expect(plan.contains { $0.id == "M-" + v.id.dropFirst(2) }) }
    // the arc's gaps, as for any hole; the one gap that is not a gap is the 100 px run along the edge
    let gaps = HoleRig.gaps(plan, of: model)
    #expect(gaps.filter { $0.gap > 15.4 }.map { $0.gap }.count == 1 && gaps.map(\.gap).max()! >= 100)
    for g in gaps where g.curved && g.gap < 100 { #expect(g.gap <= 3.5 + 0.4, "a curved gap of \(g.gap) px") }
    // calibration lies clear of the hole and on the panel
    for p in plan where p.task.isCalibration {
      let reach = calibrationReach(of: p)
      #expect(reach.minX >= 0 && reach.minY >= 0 && reach.maxX <= 3024 && reach.maxY <= 1964)
    }
  }

  @Test func thePlanDoesNotDependOnWhereTheVertexListStarts() throws {
    let o = HoleRig.outline(IslandRig.truth)
    let rotated = Array(o[137...] + o[..<137])
    let a = try IslandRig.plan()
    #expect(try samplePlan(contour: rotated, panelWidth: 3024, panelHeight: 1964, seedKind: .hole) == a)
  }

  @Test func aHoleTooCloseToAnotherBorderIsRefused() throws {
    let nearLeft = HoleModel.stadium(centre: Point(x: 60, y: 18), halfLength: 50, radius: 18, angle: 0)
    #expect(throws: NotchedError.self) { try IslandRig.plan(nearLeft) }
  }
}

@Suite(.serialized) struct TopEdgeReductionTests {
  @Test func simulatedSessionsRecoverTheStadiumAndStateItsAttachment() throws {
    var errors: [Double] = []
    var inside = 0
    var total = 0
    for log in IslandRig.sessions {
      let report = try reduceObserverLogs([log])
      let profile = try #require(
        report.profile, "a blocking check failed: \(report.checks.filter { $0.blocking && !$0.passed })")
      #expect(profile.schema == "0.4" && profile.cutout == .hole(.topEdge))
      #expect(try validateProfile(bytes: try profile.fileBytes()).problems == [])
      #expect(profile.status == .seed, "simulated evidence is held at seed")
      #expect(report.eligibleStatus == .measured)
      #expect(!report.checks.contains { $0.name == "monotonic" || $0.name == "reported-rectangle" })
      #expect(!report.checks.contains { $0.blocking && !$0.passed })
      // the run along the edge is kept on the edge, with no uncertainty
      #expect(profile.contour.contains { $0.y == 0 && $0.sigma == 0 })
      for v in profile.contour where v.y > 0.05 {
        let d = abs(IslandRig.truth.distance(to: v.point))
        errors.append(d)
        total += 1
        if d <= 1.96 * (v.sigma ?? 0) { inside += 1 }
      }
      let shape = try NotchContour(profile: profile)
      #expect(!shape.isClosed)
      guard case .stadium(let c, let l, let r, _) = try shape.fitHole(.stadium).model else {
        Issue.record("not a stadium")
        continue
      }
      #expect(c.distance(to: Point(x: 1512, y: 18)) < 0.3 && abs(l - 50) < 0.3 && abs(r - 18) < 0.3, "\(c) \(l) \(r)")
    }
    let p95 = percentile95(errors) ?? .nan
    // the figures in docs/definition.md: 99% of 3,159 vertices within 1.96 sigma, 95th percentile 0.23 px
    #expect(total == 3159)
    #expect(Double(inside) / Double(total) >= 0.99, "\(inside) of \(total) within 1.96 sigma")
    #expect(p95 <= 0.23, "p95 \(p95) px")
  }

  @Test func twoSessionsTestTaskAgreementOnTheBottomStraight() throws {
    let r = try reduceObserverLogs(Array(IslandRig.sessions.prefix(2)))
    let agreement = r.checks.filter { $0.name.hasPrefix("task-agreement") }
    #expect(agreement.count == 2 && agreement.allSatisfy { $0.passed }, "\(agreement)")
    // the p values in docs/definition.md: 0.683 and 0.066, the second close to the 0.05 limit
    #expect(
      agreement.contains { $0.detail.contains("p 0.683") } && agreement.contains { $0.detail.contains("p 0.066") })
    #expect(r.eligibleStatus == .corroborated)
  }

  @Test func reductionIsDeterministic() throws {
    let a = try #require(try reduceObserverLogs([IslandRig.sessions[0]]).profile)
    let b = try #require(try reduceObserverLogs([IslandRig.sessions[0]]).profile)
    #expect(try a.fileBytes() == b.fileBytes())
  }
}
