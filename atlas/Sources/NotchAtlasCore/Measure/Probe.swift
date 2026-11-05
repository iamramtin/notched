// Probe: finds a cut-out's edges one panel pixel at a time. Each question lights one pixel and asks whether any of it
// shows. A pixel the housing covers completely is hidden; any other is visible, so the boundary lies inside the last
// visible column of a left edge, or the first visible column of a right edge, and the edge is set to the middle of
// that column: exact to half a pixel. The result is a seed, never a measurement.

public enum ProbeSide: String, Sendable { case left, right, bottom }

/// Light one pixel at (column, row) and ask whether any of it shows. For the bottom edge, `column` is the centre column
/// and `row` the row asked.
public struct ProbeQuestion: Equatable, Sendable {
  public let row: Int
  public let side: ProbeSide
  public let column: Int
  public init(row: Int, side: ProbeSide, column: Int) {
    self.row = row
    self.side = side
    self.column = column
  }
}

/// One answer: the pixel lit, and whether any of it showed.
public struct ProbeAnswer: Equatable, Sendable {
  public let question: ProbeQuestion
  public let visible: Bool
  public init(question: ProbeQuestion, visible: Bool) {
    self.question = question
    self.visible = visible
  }
}

/// An edge the probe could not place: every answer was the same, even with its window extended as far as the probe
/// reaches. The mask keeps its start value. For the bottom edge, `row` is the start row count.
public struct ProbeUnresolved: Equatable, Sendable {
  public let row: Int
  public let side: ProbeSide
  public init(row: Int, side: ProbeSide) {
    self.row = row
    self.side = side
  }
}

/// The rows to probe by default: spot checks on straight rows (0, 16, 32, 47), and every row from four rows above the
/// first row whose edges differ from row 0 to the last row. The bottom edge is always probed.
public func defaultProbeRows(_ mask: RowMask) -> [Int] {
  guard let top = mask.rows.first, top.count >= 2 else { return [] }
  var rows = Set([0, 16, 32, 47].filter { $0 < mask.rows.count })
  if let change = mask.rows.firstIndex(where: { $0.count >= 2 && ($0[0] != top[0] || $0[1] != top[1]) }) {
    rows.formUnion(max(0, change - 4)..<mask.rows.count)
  }
  return rows.sorted()
}

public struct Probe: Sendable {
  /// One binary search for one edge. Positions grow from hidden to visible: a left edge is searched by its negated
  /// column, so every search has the same direction. `low` is the highest position known hidden, `high` the lowest
  /// known visible; they start one outside the window, meaning no answer yet. `floor` and `ceiling` bound how far
  /// the window may be extended.
  fileprivate struct Search: Equatable, Sendable {
    static func around(row: Int, side: ProbeSide, at centre: Int, radius: Int, floor: Int, ceiling: Int) -> Search {
      let lo = max(floor, centre - radius)
      let hi = min(ceiling, centre + radius)
      return Search(row: row, side: side, lo: lo, hi: hi, low: lo - 1, high: hi + 1, floor: floor, ceiling: ceiling)
    }

    let row: Int
    let side: ProbeSide
    var lo: Int
    var hi: Int
    var low: Int
    var high: Int
    let floor: Int
    let ceiling: Int
    /// Answers seen so far, across every window: the edge is placed only once it lies between a hidden and a visible.
    var sawHidden = false
    var sawVisible = false

    /// After every answer in the window was the same, the window beyond it on that side, twice as wide as the one
    /// searched, within the bounds; the answers so far still count. Nil when there is no room left.
    func extended() -> Search? {
      let span = 2 * (hi - lo + 1)
      var next = self
      if sawVisible {
        // all visible: the edge is lower than the window
        guard lo > floor else { return nil }
        next.hi = lo - 1
        next.lo = max(floor, lo - span)
        next.low = next.lo - 1
      } else {
        // all hidden: the edge is higher than the window
        guard hi < ceiling else { return nil }
        next.lo = hi + 1
        next.hi = min(ceiling, hi + span)
        next.high = next.hi + 1
      }
      return next
    }
  }

  private let start: RowMask
  private let centre: Int
  private var rows: [[Double]]
  private var jobs: [Search] = []
  private var current = 0
  public private(set) var unresolved: [ProbeUnresolved] = []
  /// Every answer given and not taken back, in order.
  public private(set) var answers: [ProbeAnswer] = []
  /// Edges placed from the answers.
  public private(set) var placed = 0
  /// Rows whose left or right edge was placed, for checking the result against itself.
  public private(set) var placedLeft = Set<Int>()
  public private(set) var placedRight = Set<Int>()
  private var history: [Probe] = []

  /// Probes `rows` (row indices of `start`) on both sides, then the bottom edge. `searchRadius` is the window either
  /// side of the start value. When every answer in a window is the same, the window is extended on that side, twice
  /// as wide each time, up to `reach` px from the start value and never past the panel; only then is the edge left
  /// unresolved, keeping its start value.
  public init(start: RowMask, rows listed: [Int], searchRadius: Int = 8, reach: Int = 128) {
    self.start = start
    rows = start.rows
    centre = start.rows.first.flatMap { $0.count >= 2 ? Int(($0[0] + $0[1]) / 2) : nil } ?? start.panelWidth / 2
    let width = max(1, start.panelWidth)
    func search(_ row: Int, _ side: ProbeSide, at p: Int, within range: ClosedRange<Int>) -> Search {
      Search.around(
        row: row, side: side, at: p, radius: searchRadius, floor: max(range.lowerBound, p - reach),
        ceiling: min(range.upperBound, p + reach))
    }
    for y in Set(listed).sorted() where y >= 0 && y < rows.count && rows[y].count >= 2 {
      // a left edge's position is its negated column
      jobs.append(search(y, .left, at: -Int(rows[y][0].rounded(.down)), within: -(width - 1)...0))
      jobs.append(search(y, .right, at: Int(rows[y][1].rounded(.down)), within: 0...(width - 1)))
    }
    jobs.append(search(rows.count, .bottom, at: rows.count, within: 0...max(0, start.panelHeight - 1)))
    settle()
  }

  /// The pixel to light, or nil when every edge is placed.
  public var question: ProbeQuestion? {
    guard current < jobs.count else { return nil }
    let j = jobs[current]
    let p = (j.low + j.high) / 2
    switch j.side {
    case .left: return ProbeQuestion(row: j.row, side: .left, column: -p)
    case .right: return ProbeQuestion(row: j.row, side: .right, column: p)
    case .bottom: return ProbeQuestion(row: p, side: .bottom, column: centre)
    }
  }

  /// Every edge has been placed or given up on.
  public var isFinished: Bool { question == nil }

  /// The edges the probe searches: each listed row's left and right, and the bottom.
  public var edgeCount: Int { jobs.count }

  /// Why the result should not be saved as a seed, or nil: the probe is not finished, or more than a quarter of its
  /// edges kept their start value because every answer in their window was the same.
  public var refusal: String? {
    guard isFinished else {
      return "the probe is not finished: \(jobs.count - current) of \(jobs.count) edges are still open"
    }
    guard Double(placed) >= Double(jobs.count) * 0.75 else {
      let names = unresolved.prefix(8).map { "row \($0.row + 1) \($0.side.rawValue)" }.joined(separator: ", ")
      return
        "only \(placed) of \(jobs.count) edges were placed; the others got the same answer across their whole window (\(names)\(unresolved.count > 8 ? ", …" : ""))"
    }
    return nil
  }

  /// The answers as JSON, for keeping beside the seed: each question and answer, and the edges not placed.
  public func record(date: String) -> JSONValue {
    .object([
      "date": .string(date), "start": .string(start.source), "edges": .integer(jobs.count), "placed": .integer(placed),
      "answers": .array(
        answers.map {
          .object([
            "row": .integer($0.question.row), "side": .string($0.question.side.rawValue),
            "column": .integer($0.question.column), "visible": .bool($0.visible),
          ])
        }),
      "unresolved": .array(
        unresolved.map { .object(["row": .integer($0.row), "side": .string($0.side.rawValue)]) }),
    ])
  }

  /// Why the finished result can't seed a session: the refusal above, or `seedProblems` checked against the rows
  /// this probe placed. Empty when it can.
  public func seedProblems(updated: String) -> [String] {
    if let r = refusal { return [r] }
    return NotchAtlasCore.seedProblems(result(updated: updated), placed: (placedLeft, placedRight))
  }

  /// Questions answered so far, and a rough count of those still to come (about 6 per edge).
  public var progress: (asked: Int, about: Int) {
    (history.count, history.count + (jobs.count - current) * 6)
  }

  public mutating func answer(visible: Bool) {
    guard let q = question else { return }
    history.append(self)
    answers.append(ProbeAnswer(question: q, visible: visible))
    var j = jobs[current]
    let p = (j.low + j.high) / 2
    if visible {
      j.high = p
      j.sawVisible = true
    } else {
      j.low = p
      j.sawHidden = true
    }
    jobs[current] = j
    settle()
  }

  /// Takes back the last answer; the question shown is the one shown before it.
  public mutating func undo() {
    guard let previous = history.popLast() else { return }
    self = previous
  }

  /// The start mask with the probed edges replaced; confidence "probe".
  public func result(updated: String) -> RowMask {
    var mask = start
    mask.rows = rows
    mask.source = "probe on the panel"
    mask.updated = updated
    mask.confidence = "probe"
    return mask
  }

  private mutating func settle() {
    while current < jobs.count, jobs[current].high - jobs[current].low == 1 {
      let j = jobs[current]
      if !(j.sawHidden && j.sawVisible) {
        if let wider = j.extended() {
          jobs[current] = wider
          return
        }
        unresolved.append(ProbeUnresolved(row: j.row, side: j.side))
      } else {
        apply(j)
        placed += 1
      }
      current += 1
    }
  }

  private mutating func apply(_ j: Search) {
    let first = j.high
    switch j.side {
    case .left:
      rows[j.row][0] = Double(-first) + 0.5
      placedLeft.insert(j.row)
    case .right:
      rows[j.row][1] = Double(first) + 0.5
      placedRight.insert(j.row)
    case .bottom:
      guard first >= 0 else { return }
      var spans = rows
      let fill = rows.last ?? [0, 0]
      while spans.count < first + 1 { spans.append(Array(fill.prefix(2))) }
      spans = Array(spans.prefix(first + 1))
      for y in 0..<first { spans[y] = Array(spans[y].prefix(2)) }
      spans[first] = Array(spans[first].prefix(2)) + [0.5]
      rows = spans
    }
  }
}

/// The corner radius a probe from the reported rectangle starts with: 5/16 of the notch's height, 20 px for a 64-row
/// notch. A probe on a MacBook Pro panel (2026-11-04) placed that notch's lower corner within a pixel of a 20 px circle
/// on every row but the partly covered bottom one; a quarter of the height (16 px) started its corner rows 4 to 16 px
/// out. Only a starting point: the probe's searches extend as far as the edge needs.
public func probeStartRadius(height: Int) -> Double { Double(height) * 5 / 16 }

/// The probe's starting window: the rectangle macOS reports, in panel pixels, with its lower corners rounded at
/// `radius` px (see `probeStartRadius`). Only where the probe begins its searches; never used as geometry.
public func probeStart(reported r: PixelRect, model: String, panelWidth: Int, panelHeight: Int, radius: Double)
  -> RowMask
{
  var rows: [[Double]] = []
  for y in 0..<r.height {
    let fromBottom = Double(r.height) - (Double(y) + 0.5)
    var inset = 0.0
    if fromBottom < radius {
      let dy = radius - fromBottom
      inset = radius - (radius * radius - dy * dy).squareRoot()
    }
    rows.append([Double(r.x) + inset, Double(r.maxX) - inset])
  }
  return RowMask(
    model: model, panelWidth: panelWidth, panelHeight: panelHeight, rows: rows, source: "probe start", updated: "",
    confidence: "approximate")
}

/// Rows whose left or right edge stands out from both neighbours by more than `tolerance` px in the same direction.
/// A cut-out's sides and corners change monotonically from row to row, so such a row is a wrong answer, not shape.
/// With `placed`, a row is checked on a side only when it and both neighbours were placed by the probe there: rows
/// the probe didn't ask about keep the start's edge, and the step to a spot-checked row is the start's error, not a
/// wrong answer.
///
///     // rows 47 to 49 right edges 1699.9, 1690.5, 1699.8: "row 49 right edge is 9.4 px in from its neighbours"
public func seedOutliers(
  _ mask: RowMask, placed: (left: Set<Int>, right: Set<Int>)? = nil, tolerance: Double = 2
) -> [String] {
  var out: [String] = []
  let rows = mask.rows
  guard rows.count >= 3 else { return [] }
  for y in 1..<(rows.count - 1) where rows[y].count >= 2 && rows[y - 1].count >= 2 && rows[y + 1].count >= 2 {
    for (side, name) in [(0, "left"), (1, "right")] {
      if let placed {
        let set = side == 0 ? placed.left : placed.right
        guard set.contains(y - 1), set.contains(y), set.contains(y + 1) else { continue }
      }
      let c = rows[y][side]
      let a = rows[y - 1][side]
      let b = rows[y + 1][side]
      guard (c - a > tolerance && c - b > tolerance) || (a - c > tolerance && b - c > tolerance) else { continue }
      let d = abs(c - (a + b) / 2)
      let inward = (side == 0) == (c > a)
      out.append(
        "row \(y + 1) \(name) edge is \((d * 10).rounded() / 10) px \(inward ? "in" : "out") from its neighbours")
    }
  }
  return out
}

/// Why a mask can't seed an observer session, or an empty list: rows that stand out from their neighbours (only
/// among rows a probe placed, when `placed` is given), or a contour the sample plan can't place its points on (a
/// corner or the bottom missing).
public func seedProblems(_ mask: RowMask, placed: (left: Set<Int>, right: Set<Int>)? = nil) -> [String] {
  var problems = seedOutliers(mask, placed: placed)
  do {
    let (contour, _) = try mask.rowContour(spacing: 0.2)
    _ = try samplePlan(contour: contour, panelWidth: mask.panelWidth, panelHeight: mask.panelHeight)
  } catch let e as AtlasError {
    problems.append(e.message)
  } catch {
    problems.append("\(error)")
  }
  return problems
}
