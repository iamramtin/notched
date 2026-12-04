// The observer session and its evidence: a trial log in JSON Lines. The first line describes the session (display,
// observer handle, alignment, colour profile, assumed subpixel layout, start contour, and sample plan); each further
// line is one trial or one block's alignment. Lengths are stored in 48ths of a pixel (format 2; sixteenths in
// format 1), which holds both the stimuli's sixteenths and the stripes' thirds exactly, and directions in
// microradians, as integers, so the plan the observer saw and the plan the reduction reads are identical.
import Foundation

public enum Answer: String, Sendable {
  /// Outward (vernier) or reference brighter (matching).
  case positive
  case negative
  /// "Can't tell": recorded, kept out of the psychometric fit, and counted towards the lapse rate.
  case cantTell = "cant"
}

public enum CoverGlass: String, Sendable {
  case glossy
  case nanoTexture = "nano-texture"
}

public struct SessionHeader: Sendable {
  public var tool: String
  public var date: String
  public var observer: String
  /// Answers came from a simulated observer: such a log never yields a profile above `seed`.
  public var simulated: Bool
  public var glass: CoverGlass
  public var alignment: Alignment
  /// The display's colour profile name, as the app read it.
  public var colourProfile: String
  /// The subpixel layout the stimuli and the reduction assume. Unverified unless a panel description says a photo verified it.
  public var subpixels: SubpixelLayout
  public var key: ProfileKey
  public var fingerprint: Fingerprint
  public var start: [Point<PanelPixels>]
  public var plan: [SamplePoint]
  public var seed: UInt64
  public var trialsPerPoint: Int
  /// Trials for each calibration point, spread over every block.
  public var calibrationTrials: Int
  public var blocks: Int

  public init(
    tool: String = Notched.version, date: String, observer: String, simulated: Bool, glass: CoverGlass,
    alignment: Alignment, colourProfile: String, subpixels: SubpixelLayout = .assumed, key: ProfileKey,
    fingerprint: Fingerprint, start: [Point<PanelPixels>], plan: [SamplePoint], seed: UInt64,
    trialsPerPoint: Int = 35, calibrationTrials: Int = 70, blocks: Int = 8
  ) {
    self.tool = tool
    self.date = date
    self.observer = observer
    self.simulated = simulated
    self.glass = glass
    self.alignment = alignment
    self.colourProfile = colourProfile
    self.subpixels = subpixels
    self.key = key
    self.fingerprint = fingerprint
    self.start = start
    self.plan = plan
    self.seed = seed
    self.trialsPerPoint = trialsPerPoint
    self.calibrationTrials = calibrationTrials
    self.blocks = blocks
  }
}

public struct TrialRecord: Equatable, Sendable {
  public let n: Int
  public let block: Int
  public let point: String
  /// The stimulus value: an offset in px (vernier) or a linear level (matching).
  public let x: Double
  public let answer: Answer
  /// Response time in milliseconds.
  public let milliseconds: Int
  /// Whether the block's alignment was confirmed before this trial.
  public let aligned: Bool
}

// MARK: encoding

/// The log's length unit, per pixel: 48 in format 2, 16 in format 1.
let lengthUnit = 48.0
private func length(_ v: Double) -> JSONValue { .integer(Int((v * lengthUnit).rounded())) }
private func fromLength(_ v: JSONValue?, unit: Double) throws -> Double {
  guard let i = v?.intValue else { throw NotchedError(.file, "trial log: expected a length") }
  return Double(i) / unit
}
private func encodePoint(_ p: Point<PanelPixels>) -> JSONValue { .array([length(p.x), length(p.y)]) }
private func decodePoint(_ v: JSONValue?, unit: Double) throws -> Point<PanelPixels> {
  guard let a = v?.arrayValue, a.count == 2 else { throw NotchedError(.file, "trial log: expected a point") }
  return Point(x: try fromLength(a[0], unit: unit), y: try fromLength(a[1], unit: unit))
}
private func direction(_ n: Vector<PanelPixels>) -> JSONValue { .integer(Int((atan2(n.dy, n.dx) * 1e6).rounded())) }
private func decodeDirection(_ v: JSONValue?) throws -> Vector<PanelPixels> {
  guard let i = v?.intValue else { throw NotchedError(.file, "trial log: expected a direction") }
  let a = Double(i) / 1e6
  // axis directions exactly, so vernier windows stay on whole rows and columns; whole microradians leave up to
  // 5e-7 of error, so snap within 1e-6, which also makes decoding and re-encoding idempotent
  let c = cos(a)
  let s = sin(a)
  if abs(s) < 1e-6 { return Vector(dx: c < 0 ? -1 : 1, dy: 0) }
  if abs(c) < 1e-6 { return Vector(dx: 0, dy: s < 0 ? -1 : 1) }
  return Vector(dx: c, dy: s)
}
/// Stimulus values: vernier offsets in sixteenths of a pixel, matching levels in 64ths.
private func value(_ x: Double, vernier: Bool) -> JSONValue { .integer(Int((x * (vernier ? 16 : 64)).rounded())) }

extension SamplePoint {
  var json: JSONValue {
    var o: [String: JSONValue] = [
      "id": .string(id), "task": .string(task.rawValue), "segment": .string(segment.rawValue),
      "point": encodePoint(self.point),
      "normal": direction(normal),
    ]
    if let r = reference { o["reference"] = encodePoint(r) }
    if let t = testCentre { o["testCentre"] = encodePoint(t) }
    if let k = known { o["known"] = length(k) }
    return .object(o)
  }

  static func decode(_ v: JSONValue, unit: Double) throws -> SamplePoint {
    guard let id = v["id"]?.stringValue, let task = v["task"]?.stringValue.flatMap(ObserverTask.init(rawValue:)),
      let segment = v["segment"]?.stringValue.flatMap(ContourSegment.init(rawValue:))
    else { throw NotchedError(.file, "trial log: bad sample point") }
    return SamplePoint(
      id: id, task: task, segment: segment, point: try decodePoint(v["point"], unit: unit),
      normal: try decodeDirection(v["normal"]),
      reference: try v["reference"].map { try decodePoint($0, unit: unit) },
      testCentre: try v["testCentre"].map { try decodePoint($0, unit: unit) },
      known: try v["known"].map { try fromLength($0, unit: unit) })
  }
}

extension SessionHeader {
  var json: JSONValue {
    .object([
      "type": .string("session"), "format": .string("notched-observer-log/2"), "tool": .string(tool),
      "date": .string(date), "observer": .string(observer), "simulated": .bool(simulated),
      "glass": .string(glass.rawValue),
      "alignment": .string(alignment.rawValue), "colourProfile": .string(colourProfile),
      "subpixels": subpixels.json,
      "key": .object([
        "modelIdentifier": .string(key.modelIdentifier), "panelWidth": .integer(key.panelWidth),
        "panelHeight": .integer(key.panelHeight), "displayVendor": .integer(key.displayVendor),
        "displayProduct": .integer(key.displayProduct),
      ]),
      "fingerprint": .object([
        "reportedNotch": fingerprint.reportedNotch.map {
          .object(["x": .number($0.x), "y": .number($0.y), "width": .number($0.width), "height": .number($0.height)])
        } ?? .null,
        "scale": .number(fingerprint.scale),
      ]),
      "start": .array(start.map(encodePoint)), "plan": .array(plan.map(\.json)),
      "seed": .string(String(seed)), "trialsPerPoint": .integer(trialsPerPoint),
      "calibrationTrials": .integer(calibrationTrials),
      "blocks": .integer(blocks),
    ])
  }

  static func decode(_ v: JSONValue) throws -> SessionHeader {
    func fail(_ w: String) -> NotchedError { NotchedError(.file, "trial log: \(w)") }
    let format = v["format"]?.stringValue
    // logs written before the rename name the format notchatlas-observer-log, and still read
    guard v["type"]?.stringValue == "session",
      let format, ["notched-observer-log/2", "notchatlas-observer-log/2", "notchatlas-observer-log/1"].contains(format)
    else { throw fail("the first line is not a session header") }
    // format 1: lengths in sixteenths, and no subpixel layout; its stimuli were drawn as an evenly lit pixel, so it
    // reduces as one. Later formats record the layout the stimuli were drawn with, and a log without it is refused
    // rather than reduced under a layout that may differ.
    let isFormat1 = format == "notchatlas-observer-log/1"
    let unit = isFormat1 ? 16.0 : lengthUnit
    let subpixels: SubpixelLayout
    if let layout = v["subpixels"] {
      subpixels = try SubpixelLayout.decode(layout)
    } else if isFormat1 {
      subpixels = .uniform
    } else {
      throw fail("format \(format) needs a subpixel layout in its header")
    }
    guard let date = v["date"]?.stringValue, let observer = v["observer"]?.stringValue,
      let simulated = v["simulated"]?.boolValue,
      let glass = v["glass"]?.stringValue.flatMap(CoverGlass.init(rawValue:)),
      let alignment = v["alignment"]?.stringValue.flatMap(Alignment.init(rawValue:)),
      let colour = v["colourProfile"]?.stringValue, let tool = v["tool"]?.stringValue,
      let seed = v["seed"]?.stringValue.flatMap({ UInt64($0) }), let tpp = v["trialsPerPoint"]?.intValue,
      let blocks = v["blocks"]?.intValue, let calibration = v["calibrationTrials"]?.intValue, let k = v["key"],
      let fp = v["fingerprint"]
    else { throw fail("incomplete session header") }
    let probe = try Profile.decode(
      .object([
        "schema": .string(Profile.schemaVersion), "definition": .string(Profile.definition), "id": .string("x"),
        "key": k, "fingerprint": fp, "contour": .array([]), "status": .string("seed"), "scope": .string("model"),
        "error": .object([:]), "parallax": .null, "measurements": .array([]), "evidenceDigest": .null,
        "observer": .null, "alignment": .string("none"), "instrumentVerification": .string("none"),
        "digest": .string(""),
      ]))
    return SessionHeader(
      tool: tool, date: date, observer: observer, simulated: simulated, glass: glass, alignment: alignment,
      colourProfile: colour, subpixels: subpixels, key: probe.key, fingerprint: probe.fingerprint,
      start: try (v["start"]?.arrayValue ?? []).map { try decodePoint($0, unit: unit) },
      plan: try (v["plan"]?.arrayValue ?? []).map { try SamplePoint.decode($0, unit: unit) }, seed: seed,
      trialsPerPoint: tpp,
      calibrationTrials: calibration, blocks: blocks)
  }
}

extension TrialRecord {
  func json(vernier: Bool) -> JSONValue {
    .object([
      "type": .string("trial"), "n": .integer(n), "block": .integer(block), "point": .string(point),
      "x": value(x, vernier: vernier), "answer": .string(answer.rawValue), "ms": .integer(milliseconds),
      "aligned": .bool(aligned),
    ])
  }
}

/// A parsed trial log.
public struct TrialLog: Sendable {
  public let header: SessionHeader
  public let trials: [TrialRecord]
  /// The log's own bytes' digest: the evidence digest of anything reduced from it.
  public let digest: String

  public static func parse(_ bytes: [UInt8]) throws -> TrialLog {
    let lines = bytes.split(separator: 0x0a, omittingEmptySubsequences: true)
    guard let first = lines.first else { throw NotchedError(.file, "trial log: empty") }
    let header = try SessionHeader.decode(try JSONValue.parse(first))
    let vernier = Dictionary(uniqueKeysWithValues: header.plan.map { ($0.id, $0.task.isVernier) })
    var trials: [TrialRecord] = []
    for line in lines.dropFirst() {
      let v = try JSONValue.parse(line)
      guard v["type"]?.stringValue == "trial" else { continue }
      guard let n = v["n"]?.intValue, let block = v["block"]?.intValue, let p = v["point"]?.stringValue,
        let isV = vernier[p], let xi = v["x"]?.intValue,
        let answer = v["answer"]?.stringValue.flatMap(Answer.init(rawValue:)), let ms = v["ms"]?.intValue,
        let aligned = v["aligned"]?.boolValue
      else { throw NotchedError(.file, "trial log: bad trial line") }
      trials.append(
        TrialRecord(
          n: n, block: block, point: p, x: Double(xi) / (isV ? 16 : 64), answer: answer, milliseconds: ms,
          aligned: aligned))
    }
    return TrialLog(header: header, trials: trials, digest: SHA256.hash(bytes).prefixed)
  }
}

/// A session in progress: one staircase per sample point, and the log so far.
///
/// Blocks cover one region each: the sample points sorted by x and split into `blocks` groups, so the ring for
/// reflection alignment, at the block's centroid, is within a few millimetres of every point measured in it. The
/// calibration points, which have no parallax, have their trials spread over every block. Within a block, the trials
/// are shuffled with the session's seed, so the observer cannot anticipate which point comes next.
public struct ObserverRun: Sendable {
  public let header: SessionHeader
  private var staircases: [String: PsiStaircase] = [:]
  private let schedule: [(id: String, block: Int)]
  private let rings: [Point<PanelPixels>]
  private var position = 0
  public private(set) var records: [TrialRecord] = []
  private var aligned = Set<Int>()
  private var pending: (point: SamplePoint, x: Double, block: Int)?

  /// Starts a session. The header's plan is normalised through the log's own encoding first, so the trials use
  /// exactly the geometry the log records.
  public init(header h: SessionHeader) throws {
    let normalised = try SessionHeader.decode(try JSONValue.parse(try h.json.canonicalCompact()))
    header = normalised
    for p in normalised.plan { staircases[p.id] = PsiStaircase(grid: p.grid) }
    let blocks = max(1, normalised.blocks)
    let regular = normalised.plan.filter { !$0.task.isCalibration }.sorted { ($0.point.x, $0.id) < ($1.point.x, $1.id) }
    let calibration = normalised.plan.filter { $0.task.isCalibration }
    var groups = [[SamplePoint]](repeating: [], count: blocks)
    for (i, p) in regular.enumerated() { groups[min(blocks - 1, i * blocks / max(1, regular.count))].append(p) }
    rings = groups.map { r in
      guard !r.isEmpty else { return Point(x: 0, y: 0) }
      return Point(
        x: quantised(r.map(\.point.x).reduce(0, +) / Double(r.count)),
        y: quantised(r.map(\.point.y).reduce(0, +) / Double(r.count)))
    }
    // calibration trials go into every block, so each block's lapse rate can be compared on the same known shapes
    var calibrationTrials = [[String]](repeating: [], count: blocks)
    for p in calibration {
      for k in 0..<normalised.calibrationTrials { calibrationTrials[k % blocks].append(p.id) }
    }
    var rng = SplitMix64(seed: normalised.seed)
    var order: [(String, Int)] = []
    for (b, g) in groups.enumerated() {
      var ids = g.flatMap { p in [String](repeating: p.id, count: normalised.trialsPerPoint) } + calibrationTrials[b]
      for i in stride(from: ids.count - 1, to: 0, by: -1) { ids.swapAt(i, Int(rng.next() % UInt64(i + 1))) }
      order += ids.map { ($0, b + 1) }
    }
    schedule = order
  }

  public var totalTrials: Int { schedule.count }
  public var completed: Int { position }
  public var currentBlock: Int { position < schedule.count ? schedule[position].block : header.blocks }

  /// Where to draw the alignment ring for block `b` (from 1): the centroid of its sample points.
  public func ring(block b: Int) -> Point<PanelPixels> { rings[max(0, min(rings.count - 1, b - 1))] }

  /// Records that the observer confirmed alignment for the current block.
  public mutating func confirmAlignment() { aligned.insert(currentBlock) }

  /// The next trial's point, stimulus value, and stimulus; nil when the session is complete.
  public mutating func next() -> (point: SamplePoint, x: Double, stimulus: Stimulus, block: Int)? {
    guard position < schedule.count else { return nil }
    let (id, block) = schedule[position]
    let p = header.plan.first { $0.id == id }!
    let x = staircases[id]!.next
    pending = (p, x, block)
    return (p, x, stimulus(for: p, at: x), block)
  }

  /// Records the answer to the trial `next` returned.
  public mutating func record(_ answer: Answer, milliseconds: Int) {
    guard let t = pending else { return }
    if answer != .cantTell { staircases[t.point.id]!.record(x: t.x, positive: answer == .positive) }
    records.append(
      TrialRecord(
        n: position + 1, block: t.block, point: t.point.id, x: t.x, answer: answer, milliseconds: milliseconds,
        aligned: aligned.contains(t.block)))
    position += 1
    pending = nil
  }

  /// The log's first line, with its newline.
  public func headerLine() throws -> [UInt8] { try header.json.canonicalCompact() + [0x0a] }

  /// The line for trial record `r`, with its newline: appended after each trial, the lines make `logBytes`.
  public func line(for r: TrialRecord) throws -> [UInt8] {
    let vernier = header.plan.first { $0.id == r.point }?.task.isVernier ?? true
    return try r.json(vernier: vernier).canonicalCompact() + [0x0a]
  }

  /// The log so far: the header, then one line per trial, each line compact canonical JSON.
  public func logBytes() throws -> [UInt8] {
    let vernier = Dictionary(uniqueKeysWithValues: header.plan.map { ($0.id, $0.task.isVernier) })
    var out = try header.json.canonicalCompact() + [0x0a]
    for r in records { out += try r.json(vernier: vernier[r.point] ?? true).canonicalCompact() + [0x0a] }
    return out
  }
}
