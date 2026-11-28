// The camera target: the frames `notched target` draws are the frames `reduceSession` reads.
import Foundation
import NotchedCore
import Testing

/// A start profile for the measurement rig's panel, with the rig's contour.
private func rigStart() throws -> Profile {
  try Profile(
    id: "start",
    key: ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: Rig.panelWidth, panelHeight: Rig.panelHeight, displayVendor: 0,
      displayProduct: 0), fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
    contour: Rig.start.map { ContourVertex(x: $0.x, y: $0.y, sigma: 1) }, status: .seed, scope: .device
  ).sealed()
}

/// A session document for `start`, without photos.
func targetSession(
  _ start: Profile, method: String = "photometry", target: [String: JSONValue]? = nil,
  photometry: [String: JSONValue]? = nil
) -> JSONValue {
  var o: [String: JSONValue] = [
    "method": .string(method), "scope": .string("device"), "contributor": .string("test"),
    "date": .string("2026-11-03"), "key": start.json["key"]!, "fingerprint": start.json["fingerprint"]!,
    "start": .string("start.json"),
  ]
  if let target { o["target"] = .object(target) }
  if let photometry { o["photometry"] = .object(photometry) }
  return .object(o)
}

@Suite struct TargetTests {
  /// The edge frame lights exactly the pixels `layout.lit` does, for seeded layouts of odd and even sizes, whose
  /// fiducial centres fall on whole and half pixels and between.
  @Test func edgeFrameIsTheLayout() throws {
    var rng = SplitMix64(seed: 9)
    func pick(_ range: ClosedRange<Int>) -> Int { range.lowerBound + Int(rng.next() % UInt64(range.count)) }
    var checked = 0
    while checked < 20 {
      let width = pick(90...150)
      let height = pick(70...110)
      let region = PixelRect(x: pick(30...60), y: pick(0...30), width: pick(10...40), height: pick(10...30))
      guard
        let layout = try? targetLayout(
          region: region, panelWidth: width, panelHeight: height, margin: pick(0...6), gap: pick(2...8),
          perSide: pick(1...5), fiducialSide: pick(1...7))
      else { continue }
      let plan = TargetPlan(
        layout: layout, photometryArea: nil, frames: [TargetFrame(name: "edge.png", role: .edge, phase: nil)])
      let levels = targetLevels(plan.frames[0], plan: plan, panelWidth: width, panelHeight: height)
      #expect(levels.count == width * height)
      var wrong: [String] = []
      for y in 0..<height {
        for x in 0..<width where levels[y * width + x] != (layout.lit(x: x, y: y) ? 255 : 0) {
          wrong.append("(\(x), \(y))")
        }
      }
      #expect(wrong.isEmpty, "\(layout.fiducialSide) px fiducials: \(wrong.prefix(5))")
      checked += 1
    }
  }

  @Test(arguments: [4, 3])
  func phaseAndDarkFramesAreTheGrid(_ pitch: Int) throws {
    let start = try rigStart()
    let spec = try TargetSpec.decode(
      targetSession(start, photometry: ["pitch": .integer(pitch), "margin": .integer(12)]))
    let plan = try targetPlan(spec, start: start)
    let area = try #require(plan.photometryArea)
    // the start's box is x 201...399, y 0...39; grown by 12 and clipped at the panel's top
    #expect(area == PixelRect(x: 189, y: 0, width: 222, height: 39 + 12))
    #expect(plan.frames.count == 2 + pitch * pitch)
    #expect(plan.frames.prefix(2).map(\.name) == ["edge.png", "dark.png"])
    #expect(
      plan.frames.dropFirst(2).map(\.name)
        == (0..<pitch).flatMap { dy in (0..<pitch).map { dx in "phase-\(dx)-\(dy).png" } })
    for frame in plan.frames {
      let levels = targetLevels(frame, plan: plan, panelWidth: Rig.panelWidth, panelHeight: Rig.panelHeight)
      switch frame.role {
      case .dark:
        #expect(!levels.contains { $0 != 0 })
      case .phase:
        let phase = try #require(frame.phase)
        for y in 0..<Rig.panelHeight {
          for x in 0..<Rig.panelWidth {
            let inside = x >= area.x && x < area.maxX && y >= area.y && y < area.maxY
            #expect(
              levels[y * Rig.panelWidth + x] == (inside && phase.lit(x: x, y: y) ? 255 : 0), "\(frame.name) \(x),\(y)")
          }
        }
      case .edge:
        for y in 0..<Rig.panelHeight {
          for x in 0..<Rig.panelWidth {
            #expect(levels[y * Rig.panelWidth + x] == (plan.layout.lit(x: x, y: y) ? 255 : 0), "\(x),\(y)")
          }
        }
      }
    }
  }

  /// The layout `reduceSession` reads is the plan's: a photograph that is the edge frame itself, with the housing
  /// dark, reduces to the housing within a fraction of a pixel only when the reduction's fiducials sit where the
  /// frame drew them.
  @Test func reductionUsesThePlan() throws {
    let start = try rigStart()
    var document = try #require(
      targetSession(
        start, method: "edge-integration",
        target: [
          "margin": .integer(20), "gap": .integer(20), "perSide": .integer(5), "fiducialSide": .integer(6),
        ]
      ).objectValue)
    document["photos"] = .array([.string("edge")])
    let session = try Session.decode(.object(document))
    let plan = try targetPlan(session.targetSpec, start: start)
    let levels = targetLevels(plan.frames[0], plan: plan, panelWidth: Rig.panelWidth, panelHeight: Rig.panelHeight)
    let box = PixelRect(x: 0, y: 0, width: Rig.panelWidth, height: Rig.panelHeight)
    let hidden = rasterize(Rig.truth, bounds: box)
    let photo = Luma(
      pixels: levels.indices.map { Float(levels[$0]) / 255 * (1 - Float(hidden[$0])) }, width: Rig.panelWidth,
      height: Rig.panelHeight)
    let image = LinearImage(channels: [photo])
    let r = try reduceSession(session, startProfile: start) { _ in ([], image) }
    let errors = r.profile.contour.filter { ($0.sigma ?? 0) > 0 && $0.y >= 1.5 }.map {
      signedDistance($0.point, Rig.truth)
    }
    #expect(errors.count > 50, "\(errors.count)")
    #expect(maxAbs(errors) <= 0.2, "max error \(maxAbs(errors)) px")
  }

  @Test func aStartForAnotherPanelIsRefused() throws {
    let start = try syntheticProfile()  // 3024×1964
    let rig = try rigStart()
    let spec = try TargetSpec.decode(targetSession(rig))
    do {
      _ = try targetPlan(spec, start: start)
      Issue.record("targetPlan did not throw")
    } catch let e as NotchedError {
      #expect(e.code == .profile && e.message.contains("3024×1964") && e.message.contains("600×300"), "\(e)")
    }
  }

  @Test func sessionAndTargetShareDefaults() throws {
    let start = try rigStart()
    let spec = try TargetSpec.decode(targetSession(start))
    #expect(
      (spec.margin, spec.gap, spec.perSide, spec.fiducialSide, spec.pitch, spec.photometryMargin) == (
        24, 24, 4, 8, 4, 12
      ))
    #expect(spec.start == "start.json" && spec.method == .photometry && spec.key == start.key)
    // no photos or phases: the target is still defined; the session is not
    #expect(throws: NotchedError.self) { try Session.decode(targetSession(start)) }
    var document = try #require(
      targetSession(start, target: ["margin": .integer(7)], photometry: ["pitch": .integer(3)]).objectValue)
    document["phases"] = .array(
      GridPhase.all(pitch: 3).map { .object(["dx": .integer($0.dx), "dy": .integer($0.dy), "photo": .string("p")]) })
    document["photos"] = .array([.string("e")])
    let session = try Session.decode(.object(document))
    #expect(
      session.targetSpec == (try TargetSpec.decode(.object(document))) && session.margin == 7 && session.pitch == 3)
  }

  @Test func badTargetSessionsAreUsageErrors() throws {
    let start = try rigStart()
    var noKey = try #require(targetSession(start).objectValue)
    noKey["key"] = nil
    for bad: JSONValue in [
      .array([]), .object(["method": .string("probe")]), .object(noKey),
      targetSession(start, method: "row-mask"), targetSession(start, photometry: ["pitch": .integer(0)]),
    ] {
      do {
        _ = try TargetSpec.decode(bad)
        Issue.record("decoded \(bad)")
      } catch let e as NotchedError {
        #expect(e.code == .usage, "\(e)")
      }
    }
  }

  /// A count below 1, a distance below 0, a value above its panel-relative cap (or the pitch cap), and a value that is
  /// not an integer are usage errors naming the field, from `TargetSpec` and from `Session`, instead of a trap in the
  /// layout; 0 is accepted where the bound is 0, and the caps themselves are accepted.
  @Test func outOfRangeTargetFieldsAreUsageErrors() throws {
    let start = try rigStart()
    let shorter = min(start.key.panelWidth, start.key.panelHeight)
    let distance = (shorter - 1) / 2
    let cases: [(field: String, bad: JSONValue, says: String)] = [
      ("target perSide", targetSession(start, target: ["perSide": .integer(-1)]), "at least 1"),
      ("target perSide", targetSession(start, target: ["perSide": .integer(0)]), "at least 1"),
      ("target fiducialSide", targetSession(start, target: ["fiducialSide": .integer(0)]), "at least 1"),
      ("target margin", targetSession(start, target: ["margin": .integer(-1)]), "at least 0"),
      ("target gap", targetSession(start, target: ["gap": .integer(-1)]), "at least 0"),
      ("photometry margin", targetSession(start, photometry: ["margin": .integer(-500)]), "at least 0"),
      // above the cap, tied to the panel (a trap before)
      ("target margin", targetSession(start, target: ["margin": .integer(1 << 62)]), "at most \(distance)"),
      ("target margin", targetSession(start, target: ["margin": .integer(distance + 1)]), "at most \(distance)"),
      ("target gap", targetSession(start, target: ["gap": .integer(1 << 62)]), "at most \(distance)"),
      ("target gap", targetSession(start, target: ["gap": .integer(distance + 1)]), "at most \(distance)"),
      ("photometry margin", targetSession(start, photometry: ["margin": .integer(1 << 62)]), "at most \(distance)"),
      (
        "photometry margin", targetSession(start, photometry: ["margin": .integer(distance + 1)]), "at most \(distance)"
      ),
      (
        "target fiducialSide", targetSession(start, target: ["fiducialSide": .integer(shorter + 1)]),
        "at most \(shorter)"
      ),
      (
        "target perSide", targetSession(start, target: ["perSide": .integer(4_000_000_000_000)]),
        "at most \(shorter / 8)"
      ),
      (
        "target perSide", targetSession(start, target: ["perSide": .integer(shorter / 8 + 1)]), "at most \(shorter / 8)"
      ),
      (
        "photometry pitch", targetSession(start, photometry: ["pitch": .integer(TargetSpec.maxPitch + 1)]),
        "at most \(TargetSpec.maxPitch)"
      ),
      (
        "photometry pitch", targetSession(start, photometry: ["pitch": .integer(4000)]),
        "at most \(TargetSpec.maxPitch)"
      ),
      // present but not an integer: an error, not the default
      ("target margin", targetSession(start, target: ["margin": .string("30")]), "must be an integer"),
      ("target gap", targetSession(start, target: ["gap": .number(30.5)]), "must be an integer"),
      ("target perSide", targetSession(start, target: ["perSide": .bool(true)]), "must be an integer"),
      ("target fiducialSide", targetSession(start, target: ["fiducialSide": .string("8")]), "must be an integer"),
      ("photometry margin", targetSession(start, photometry: ["margin": .number(1.5)]), "must be an integer"),
      ("photometry pitch", targetSession(start, photometry: ["pitch": .string("4")]), "must be an integer"),
    ]
    for (field, bad, says) in cases {
      for decode in [{ _ = try TargetSpec.decode(bad) }, { _ = try Session.decode(bad) }] {
        do {
          try decode()
          Issue.record("decoded \(field) in \(bad)")
        } catch let e as NotchedError {
          #expect(e.code == .usage && e.message.contains(field) && e.message.contains(says), "\(field): \(e)")
          // only a panel-derived limit is said to hold on this panel; the pitch limit is fixed
          #expect(
            e.message.contains("on this panel") == (says.hasPrefix("at most") && field != "photometry pitch"), "\(e)")
        }
      }
    }
    _ = try TargetSpec.decode(
      targetSession(
        start,
        target: ["margin": .integer(0), "gap": .integer(0), "perSide": .integer(1), "fiducialSide": .integer(1)],
        photometry: ["margin": .integer(0)]))
    let shortest = max(1, shorter / 8)
    _ = try TargetSpec.decode(
      targetSession(
        start,
        target: [
          "margin": .integer(distance), "gap": .integer(distance), "perSide": .integer(shortest),
          "fiducialSide": .integer(8),
        ], photometry: ["margin": .integer(distance), "pitch": .integer(TargetSpec.maxPitch)]))
  }

  /// `referenceClearance` is a number, decimals included; any other present value is a usage error naming it, not the
  /// default.
  @Test func referenceClearanceIsANumber() throws {
    let start = try rigStart()
    func session(_ clearance: JSONValue?) throws -> Session {
      var photometry: [String: JSONValue] = ["pitch": .integer(3)]
      photometry["referenceClearance"] = clearance
      var document = try #require(targetSession(start, photometry: photometry).objectValue)
      document["phases"] = .array(
        GridPhase.all(pitch: 3).map { .object(["dx": .integer($0.dx), "dy": .integer($0.dy), "photo": .string("p")]) })
      document["photos"] = .array([.string("e")])
      return try Session.decode(.object(document))
    }
    let absent = try session(nil)
    let decimal = try session(.number(2.5))
    let whole = try session(.integer(4))
    #expect(absent.referenceClearance == 3)
    #expect(decimal.referenceClearance == 2.5)
    #expect(whole.referenceClearance == 4)
    for bad: JSONValue in [.string("x"), .bool(true), .null, .array([])] {
      do {
        _ = try session(bad)
        Issue.record("decoded \(bad)")
      } catch let e as NotchedError {
        #expect(e.code == .usage && e.message.contains("photometry referenceClearance must be a number"), "\(e)")
      }
    }
  }

  /// A photometry margin that leaves no lit area on the panel is refused by the plan, not drawn as black frames.
  @Test func anEmptyPhotometryAreaIsRefused() throws {
    let start = try rigStart()
    var spec = try TargetSpec.decode(targetSession(start))
    spec.photometryMargin = -500
    do {
      _ = try targetPlan(spec, start: start)
      Issue.record("targetPlan did not throw")
    } catch let e as NotchedError {
      #expect(e.code == .usage && e.message.contains("photometry margin"), "\(e)")
    }
  }

  /// Three sides must have room: a region along the whole top of a short panel has none beside it.
  @Test func tooFewSidesAreRefused() throws {
    let start = try rigStart()
    let cap = (min(start.key.panelWidth, start.key.panelHeight) - 1) / 2
    let spec = try TargetSpec.decode(targetSession(start, target: ["margin": .integer(cap), "gap": .integer(cap)]))
    do {
      _ = try targetPlan(spec, start: start)
      Issue.record("targetPlan did not throw")
    } catch let e as NotchedError {
      #expect(e.code == .usage && e.message.contains("sides of the region"), "\(e)")
    }
  }

  /// The published Mac17,2 hand-fit seed at its real size: the frames are pinned, and building them twice gives the
  /// same bytes. The digests are the same on Linux and macOS because the encoder is portable.
  @Test func realSizeFramesArePinned() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent(
        "Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json")
    let start = try Profile.decode(try JSONValue.parse([UInt8](try Data(contentsOf: url))))
    let spec = try TargetSpec.decode(targetSession(start))
    let plan = try targetPlan(spec, start: start)
    func digests() -> [String: String] {
      var out: [String: String] = [:]
      for frame in plan.frames where ["edge.png", "dark.png", "phase-0-0.png", "phase-3-2.png"].contains(frame.name) {
        let levels = targetLevels(frame, plan: plan, panelWidth: 3024, panelHeight: 1964)
        out[frame.name] = SHA256.hash(GreyscalePNG.encode(width: 3024, height: 1964, levels: levels)).prefixed
      }
      return out
    }
    let first = digests()
    #expect(first == digests())
    #expect(
      first == [
        "edge.png": "sha256:5cbc612cc1401ea336d97df8bdff33ab47f5544804435ee6f8d266e280efae21",
        "dark.png": "sha256:617ba3c5bacbbed5b9c458a7309d9ee2ee05a0c839f427bbb3364cbd20eea8f2",
        "phase-0-0.png": "sha256:ab423b4bc1a75da28b3861cd230c479688a929a500f0031bd72be2f819824a1d",
        "phase-3-2.png": "sha256:8873bef8ed868ac6ceffbd181a1a7d4b1835bd51d4c648088d05ecf6bc860c66",
      ])
  }
}
