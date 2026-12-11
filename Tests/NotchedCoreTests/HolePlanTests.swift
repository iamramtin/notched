// The sample plan for a hole: coverage, normals, classes, vernier, calibration, refusals, and the observer's question.
import Foundation
@_spi(Testing) import NotchedCore
import NotchedDesign
import Testing

@Suite struct HolePlanTests {
  @Test func holePlanCoversThePerimeter() throws {
    for (name, model) in HoleRig.planShapes {
      let plan = try HoleRig.plan(model)
      let measured = HoleRig.measured(plan)
      #expect(measured.count <= 64, "\(name): \(measured.count) points")
      #expect(Set(plan.map(\.id)).count == plan.count, "\(name): ids repeat")
      for p in measured { #expect(abs(model.distance(to: p.point)) <= 0.05, "\(name) \(p.id) is off the contour") }
      // a place's bound: the interpolation rule's spacing for its radius (stretched when the cap binds), 3.5 px or
      // more on the gentlest arcs, 15 px on straight stretches; 0.4 px of slack for station and 1/16 px rounding
      let length = HoleRig.places(plan, of: model).length
      let arcs = max(3.5, (0.4 * model.radius).squareRoot())
      for g in HoleRig.gaps(plan, of: model) {
        let bound = g.curved ? max(arcs, length / 64) : 15.0
        #expect(g.gap <= bound + 0.4, "\(name): a gap of \(g.gap) px, over \(bound)")
        if g.curved && model.radius <= 30 { #expect(g.gap <= 3.5 + 0.4, "\(name): a curved gap of \(g.gap) px") }
      }
    }
    // the plan is a function of the contour, not of where its vertex list starts
    let o = HoleRig.outline(HoleRig.stadiumTruth)
    let rotated = Array(o[137...] + o[..<137])
    let a = try samplePlan(contour: o, panelWidth: 3024, panelHeight: 1964)
    #expect(try samplePlan(contour: rotated, panelWidth: 3024, panelHeight: 1964) == a)
    #expect(try samplePlan(contour: o, panelWidth: 3024, panelHeight: 1964) == a)
  }

  @Test func holeNormalsPointOutward() throws {
    for (name, model) in HoleRig.planShapes {
      for p in HoleRig.measured(try HoleRig.plan(model)) {
        #expect(abs(p.normal.dx * p.normal.dx + p.normal.dy * p.normal.dy - 1) < 1e-6, "\(name) \(p.id): not a unit")
        let truth = HoleRig.trueNormal(model, at: p.point)
        let angle = acos(min(1, max(-1, p.normal.dot(truth)))) * 180 / Double.pi
        #expect(angle <= 2, "\(name) \(p.id): \(angle) degrees from the analytic normal")
        #expect(model.distance(to: p.point + p.normal * 2) > 0, "\(name) \(p.id): 2 px along the normal is not outside")
        #expect(
          model.distance(to: p.point + p.normal * -2) < 0, "\(name) \(p.id): 2 px against the normal is not inside")
      }
    }
  }

  @Test func holeClassesFollowFacing() throws {
    let arcs: Set<ContourSegment> = [.holeArcTop, .holeArcRight, .holeArcBottom, .holeArcLeft]
    for (name, model) in HoleRig.planShapes {
      let measured = HoleRig.measured(try HoleRig.plan(model))
      #expect(measured.allSatisfy { $0.segment.isHole }, "\(name): a notch class in a hole's plan")
      if case .circle = model {
        #expect(Set(measured.map(\.segment)) == arcs, "\(name): a circle has four quarter arcs and nothing else")
        #expect(measured.allSatisfy { !$0.segment.isStraight })
      }
    }
    func classes(_ name: String) throws -> Set<ContourSegment> {
      Set(HoleRig.measured(try HoleRig.plan(HoleRig.planShapes.first { $0.name == name }!.model)).map(\.segment))
    }
    #expect(try classes("horizontal stadium").isSuperset(of: [.holeTop, .holeBottom] + arcs))
    #expect(try classes("horizontal stadium").isDisjoint(with: [.holeLeft, .holeRight]))
    #expect(try classes("vertical stadium").isSuperset(of: [.holeLeft, .holeRight] + arcs))
    #expect(try classes("vertical stadium").isDisjoint(with: [.holeTop, .holeBottom]))
    // the facing rule: a normal exactly at 45° is top or bottom, never a side
    let s = 0.5.squareRoot()
    #expect(holeSegment(facing: Vector(dx: s, dy: -s), arc: false) == .holeTop)
    #expect(holeSegment(facing: Vector(dx: -s, dy: s), arc: true) == .holeArcBottom)
    #expect(holeSegment(facing: Vector(dx: 1, dy: 0), arc: false) == .holeRight)
    #expect(holeSegment(facing: Vector(dx: -1, dy: 0), arc: true) == .holeArcLeft)
  }

  private func vernier(_ plan: [SamplePoint]) -> [SamplePoint] { plan.filter { $0.task == .vernier } }

  @Test func holeVernierOnlyOnAxisStraights() throws {
    for name in ["circle r12", "circle r20", "circle r40", "circle r60", "tilted stadium"] {
      let plan = try HoleRig.plan(HoleRig.planShapes.first { $0.name == name }!.model)
      #expect(vernier(plan).isEmpty && !plan.contains { $0.task == .vernierCalibration }, "\(name): vernier")
    }
    for (name, model, vertical) in [
      ("horizontal stadium", HoleRig.stadiumTruth, false),
      ("vertical stadium", HoleRig.planShapes.first { $0.name == "vertical stadium" }!.model, true),
      ("centre stadium", HoleRig.planShapes.first { $0.name == "centre stadium" }!.model, false),
    ] {
      let plan = try HoleRig.plan(model)
      let v = vernier(plan)
      #expect(v.count == 8, "\(name): \(v.count) vernier points")
      guard case .stadium(let c, let l, let r, let angle) = model else { continue }
      let u = Vector<PanelPixels>(dx: cos(angle), dy: sin(angle))
      for p in v {
        // on the straight stretch, not the caps
        let along = (p.point - c).dot(u)
        #expect(abs(along) <= l + 0.1, "\(name) \(p.id): at \(along) of half length \(l)")
        #expect(p.normal.dx == 0 ? !vertical : vertical, "\(name) \(p.id): normal \(p.normal)")
        #expect(
          p.segment
            == (vertical ? (p.normal.dx < 0 ? .holeLeft : .holeRight) : (p.normal.dy < 0 ? .holeTop : .holeBottom)))
        // its twin, its calibration, with the same gap and orientation
        let twin = try #require(plan.first { $0.id == "M-" + p.id.dropFirst(2) }, "\(p.id): no twin")
        #expect(twin.task == .matching && twin.point == p.point && twin.segment == p.segment)
        let v0 = try #require(plan.first { $0.id == "V0-" + p.id.dropFirst(2) }, "\(p.id): no V0")
        #expect(v0.task == .vernierCalibration && v0.normal == p.normal)
        #expect(abs(vernierGap(v0) - vernierGap(p)) < 1e-9)
        #expect(((v0.testCentre ?? v0.point) - v0.point) == ((p.testCentre ?? p.point) - p.point))
        // the test window lies outside the hole grown by 2 px, and on the panel
        let test = stimulus(for: p, at: 0).primitives[1]
        for corner in test.polygon {
          #expect(model.distance(to: corner) > 2, "\(name) \(p.id): test window at \(corner)")
          #expect(corner.x >= 0 && corner.y >= 0 && corner.x <= 3024 && corner.y <= 1964)
        }
        // the virtual edge lies on a stripe boundary (across the stripes) or a pixel boundary (along them)
        let cut = virtualHousing(v0)
        let units = p.normal.dy == 0 ? cut.edge * 3 : cut.edge
        #expect(abs(units - units.rounded()) < 1e-9, "\(name) \(v0.id): edge \(cut.edge)")
      }
      for p in plan where p.task == .matching {
        #expect(model.distance(to: p.reference!) > 2 && p.reference!.x > 0 && p.reference!.y > 0)
      }
    }
    // V0 for a normal of -y: the known offset along the normal, whichever way the normal points
    let plan = try HoleRig.plan(HoleRig.stadiumTruth)
    let top = try #require(plan.first { $0.id.hasPrefix("V0-hole-top") })
    #expect(top.normal.dy == -1 && abs(top.known!) <= 6.0 / 16 + 1e-9)
    let bottom = try #require(plan.first { $0.id.hasPrefix("V0-hole-bottom") })
    #expect(bottom.normal.dy == 1 && abs(bottom.known!) <= 6.0 / 16 + 1e-9)
  }

  @Test func holeCalibrationAvoidsTheHole() throws {
    for name in ["centre circle", "centre stadium"] {
      let model = HoleRig.planShapes.first { $0.name == name }!.model
      let plan = try HoleRig.plan(model)
      let b = model.bounds
      let calibration = plan.filter { $0.task.isCalibration }
      #expect(calibration.count >= 3)
      for p in calibration {
        let r = calibrationReach(of: p)
        let dx = max(r.minX - b.maxX, b.minX - r.maxX, 0)
        let dy = max(r.minY - b.maxY, b.minY - r.maxY, 0)
        #expect(max(dx, dy) >= 32, "\(name) \(p.id): \(max(dx, dy)) px from the hole")
        #expect(r.minX >= 0 && r.minY >= 0 && r.maxX <= 3024 && r.maxY <= 1964, "\(name) \(p.id) leaves the panel")
      }
      // the anchor moved: the notch's M0 point sits 60 px above the panel's centre
      let quarter = try #require(plan.first { $0.id == "M0-quarter" })
      #expect(quarter.point.y != 982 - 60 + 0.25)
    }
    // a hole far from the centre keeps the notch's calibration anchor
    let far = try HoleRig.plan(HoleRig.circleTruth)
    #expect(try #require(far.first { $0.id == "M0-quarter" }).point == Point(x: 1512 - 30, y: 982 - 60 + 0.25))
    // a panel with no room away from the hole refuses
    let small = HoleModel.circle(centre: Point(x: 70, y: 70), radius: 20)
    #expect {
      try samplePlan(contour: HoleRig.outline(small), panelWidth: 140, panelHeight: 140)
    } throws: { ($0 as? NotchedError)?.message.contains("no room for calibration") == true }
  }

  @Test func holePlanRefusesByName() throws {
    func refusal(_ m: HoleModel, width: Int = 3024, height: Int = 1964) -> String? {
      do {
        _ = try samplePlan(contour: HoleRig.outline(m), panelWidth: width, panelHeight: height)
        return nil
      } catch let e as NotchedError {
        #expect(e.code == .profile)
        return e.message
      } catch { return "\(error)" }
    }
    #expect(refusal(.circle(centre: Point(x: 1512, y: 22), radius: 12))?.contains("from the panel's border") == true)
    #expect(refusal(.circle(centre: Point(x: 22, y: 500), radius: 12))?.contains("from the panel's border") == true)
    #expect(refusal(.circle(centre: Point(x: 3000, y: 500), radius: 12))?.contains("from the panel's border") == true)
    #expect(refusal(.circle(centre: Point(x: 1000, y: 1950), radius: 12))?.contains("from the panel's border") == true)
    #expect(refusal(.circle(centre: Point(x: 1512, y: 60), radius: 5))?.contains("at least 12 px each way") == true)
    #expect(refusal(.stadium(centre: Point(x: 1512, y: 60), halfLength: 50, radius: 5, angle: 0)) != nil)
    #expect(refusal(.circle(centre: Point(x: 1512, y: 28), radius: 12)) == nil, "16 px from the border is allowed")
    let reversed = Array(HoleRig.outline(HoleRig.circleTruth).reversed())
    #expect {
      try samplePlan(contour: reversed, panelWidth: 3024, panelHeight: 1964)
    } throws: { ($0 as? NotchedError)?.message.contains("counter-clockwise") == true }
    // a contour on the panel's top edge is a notch's, and takes the notch's path
    let notch = try samplePlan(contour: ObserverRig.start, panelWidth: 3024, panelHeight: 1964)
    #expect(notch.contains { $0.segment == .sideLeft } && !notch.contains { $0.segment.isHole })
  }

  /// A seed's kind and its contour's geometry must agree: a notch seed off the top edge is refused by name, not planned
  /// as a hole; a hole seed on the top edge (or within 0.05 px of it) is planned as a hole on the edge when its contour
  /// runs along it, and refused by name when it only touches it; agreeing pairs plan as before.
  @Test func theSeedKindMustMatchTheGeometry() throws {
    let hole = HoleRig.outline(HoleRig.circleTruth)
    let notchOnTop = ObserverRig.start
    #expect {
      try samplePlan(contour: hole, panelWidth: 3024, panelHeight: 1964, seedKind: .notch)
    } throws: { ($0 as? NotchedError)?.message.contains("a notch seed's contour does not meet") == true }
    // a hole seed that runs along the top edge is a hole on the edge: planned as a hole, none of it as a notch
    let onEdge = try samplePlan(contour: notchOnTop, panelWidth: 3024, panelHeight: 1964, seedKind: .hole)
    #expect(onEdge.filter { !$0.task.isCalibration }.allSatisfy { $0.segment.isHole })
    // a hole seed with a vertex 0.04 px below the top edge only touches it, at one point
    var nearTop = hole
    nearTop[0] = Point(x: nearTop[0].x, y: 0.04)
    #expect {
      try samplePlan(contour: nearTop, panelWidth: 3024, panelHeight: 1964, seedKind: .hole)
    } throws: { ($0 as? NotchedError)?.message.contains("a hole seed's contour meets") == true }
    #expect(
      try samplePlan(contour: hole, panelWidth: 3024, panelHeight: 1964, seedKind: .hole)
        == samplePlan(contour: hole, panelWidth: 3024, panelHeight: 1964))
    #expect(
      try samplePlan(contour: notchOnTop, panelWidth: 3024, panelHeight: 1964, seedKind: .notch)
        == samplePlan(contour: notchOnTop, panelWidth: 3024, panelHeight: 1964))
  }

  /// A session's trials follow from its plan: 35 per measured point and 70 per calibration point.
  @Test func holeSessionsHaveTheseTrialCounts() throws {
    for (name, start, expected) in [("circle", HoleRig.circleStart, 1435), ("stadium", HoleRig.stadiumStart, 2870)] {
      let header = try HoleRig.header(start: start, seed: 1, date: "2026-11-03")
      let run = try ObserverRun(header: header)
      let plan = header.plan
      let measured = plan.filter { !$0.task.isCalibration }.count
      let calibration = plan.filter { $0.task.isCalibration }.count
      #expect(run.totalTrials == 35 * measured + 70 * calibration)
      #expect(run.totalTrials == expected, "\(name): \(measured) measured, \(calibration) calibration points")
    }
  }

  @Test func questionsNameTheHole() {
    func point(
      _ task: ObserverTask, _ segment: ContourSegment, normal: Vector<PanelPixels>, test: Point<PanelPixels>? = nil
    )
      -> SamplePoint
    {
      SamplePoint(
        id: "x", task: task, segment: segment, point: Point(x: 100, y: 100), normal: normal, testCentre: test)
    }
    let side = point(.vernier, .holeLeft, normal: Vector(dx: -1, dy: 0), test: Point(x: 100, y: 200))
    #expect(question(for: side) == "Is the LOWER edge further LEFT (←) or further RIGHT (→) than the edge above it?")
    let above = point(.vernier, .holeRight, normal: Vector(dx: 1, dy: 0), test: Point(x: 100, y: 0))
    #expect(question(for: above) == "Is the UPPER edge further LEFT (←) or further RIGHT (→) than the edge below it?")
    #expect(
      question(for: point(.vernier, .holeTop, normal: Vector(dx: 0, dy: -1), test: Point(x: 0, y: 100)))
        == "Is the edge BESIDE the hole HIGHER (↑) or LOWER (↓) than the hole's edge?")
    #expect(
      question(for: point(.matching, .holeArcTop, normal: Vector(dx: 0, dy: -1)))
        == "Which dot is BRIGHTER: the OUTER one (↑) or the INNER one, at the hole (↓)?")
    // calibration points have no hole class: the session says so
    let calibration = point(.matchingCalibration, .calibration, normal: Vector(dx: 0, dy: 1))
    #expect(question(for: calibration, hole: true).hasSuffix("at the hole (↓)?"))
    #expect(question(for: calibration).hasSuffix("at the notch (↓)?"))
    // a notch's wording, above or below, is unchanged
    let notchSide = point(.vernier, .sideLeft, normal: Vector(dx: -1, dy: 0), test: Point(x: 100, y: 0))
    #expect(
      question(for: notchSide) == "Is the LOWER edge further LEFT (←) or further RIGHT (→) than the edge above it?")
    #expect(
      question(for: point(.vernier, .bottom, normal: Vector(dx: 0, dy: 1), test: Point(x: 0, y: 100)))
        == "Is the edge BESIDE the notch HIGHER (↑) or LOWER (↓) than the notch's bottom edge?")
  }
}
