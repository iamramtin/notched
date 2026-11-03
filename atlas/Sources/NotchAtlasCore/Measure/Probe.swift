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
}

/// An edge the probe could not place: its window held no boundary, even after widening. The mask keeps its start
/// value. For the bottom edge, `row` is the start row count.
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
  /// known visible; they start one outside the window, meaning no answer yet.
  fileprivate struct Search: Equatable, Sendable {
    static func around(row: Int, side: ProbeSide, at centre: Int, radius: Int) -> Search {
      Search(
        row: row, side: side, lo: centre - radius, hi: centre + radius, low: centre - radius - 1,
        high: centre + radius + 1)
    }

    let row: Int
    let side: ProbeSide
    var lo: Int
    var hi: Int
    var low: Int
    var high: Int
    var widened = false
  }

  private let start: RowMask
  private let searchRadius: Int
  private let centre: Int
  private var rows: [[Double]]
  private var jobs: [Search] = []
  private var current = 0
  public private(set) var unresolved: [ProbeUnresolved] = []
  private var history: [Probe] = []

  /// Probes `rows` (row indices of `start`) on both sides, then the bottom edge. `searchRadius` is the window either
  /// side of the start value; a boundary outside it is found after one widening to twice the radius.
  public init(start: RowMask, rows listed: [Int], searchRadius: Int = 8) {
    self.start = start
    self.searchRadius = searchRadius
    rows = start.rows
    centre = start.rows.first.flatMap { $0.count >= 2 ? Int(($0[0] + $0[1]) / 2) : nil } ?? start.panelWidth / 2
    for y in Set(listed).sorted() where y >= 0 && y < rows.count && rows[y].count >= 2 {
      jobs.append(Search.around(row: y, side: .left, at: -Int(rows[y][0].rounded(.down)), radius: searchRadius))
      jobs.append(Search.around(row: y, side: .right, at: Int(rows[y][1].rounded(.down)), radius: searchRadius))
    }
    jobs.append(Search.around(row: rows.count, side: .bottom, at: rows.count, radius: searchRadius))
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

  /// Questions answered so far, and a rough count of those still to come (about 6 per edge).
  public var progress: (asked: Int, about: Int) {
    (history.count, history.count + (jobs.count - current) * 6)
  }

  public mutating func answer(visible: Bool) {
    guard question != nil else { return }
    history.append(self)
    var j = jobs[current]
    let p = (j.low + j.high) / 2
    if visible { j.high = p } else { j.low = p }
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
      var j = jobs[current]
      let sameAnswers = j.low == j.lo - 1 || j.high == j.hi + 1
      if sameAnswers {
        if !j.widened {
          j.lo -= searchRadius
          j.hi += searchRadius
          j.widened = true
          j.low = j.lo - 1
          j.high = j.hi + 1
          jobs[current] = j
          return
        }
        unresolved.append(ProbeUnresolved(row: j.row, side: j.side))
      } else {
        apply(j)
      }
      current += 1
    }
  }

  private mutating func apply(_ j: Search) {
    let first = j.high
    switch j.side {
    case .left:
      rows[j.row][0] = Double(-first) + 0.5
    case .right:
      rows[j.row][1] = Double(first) + 0.5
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

/// The probe's starting window: the rectangle macOS reports, in panel pixels, with its lower corners rounded at
/// `radius` px. Only where the probe begins its searches; never used as geometry.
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
