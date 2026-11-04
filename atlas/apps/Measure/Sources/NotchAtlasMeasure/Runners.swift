// The two full-screen procedures: the panel probe, which makes a seed, and the observer session.
import AppKit
import NotchAtlasCore
import NotchAtlasMac

/// The probe: one lit pixel per question, answered visible or hidden. Its result is a seed, never a measurement.
/// Return saves only once every edge is placed or given up on; `done` gets the probe, or nil when left with Esc.
@MainActor
final class ProbeRunner: PanelInput {
  private var probe: Probe
  private let start: RowMask
  private var panel: PanelWindow!
  private let done: @MainActor (Probe?) -> Void
  /// Return was pressed before the probe finished.
  private var earlyReturn = false

  init(
    screen: NSScreen, space: LinearDisplaySpace, start: RowMask,
    done: @escaping @MainActor (Probe?) -> Void
  ) {
    self.start = start
    probe = Probe(start: start, rows: defaultProbeRows(start))
    self.done = done
    panel = PanelWindow(screen: screen, space: space, input: self)
  }

  func begin() {
    panel.show()
    draw()
  }

  private func draw() {
    let box = maskBounds(start) ?? PixelRect(x: start.panelWidth / 2, y: 0, width: 1, height: 1)
    guard let q = probe.question else {
      var note =
        probe.unresolved.isEmpty
        ? ""
        : "\nCould not place: "
          + probe.unresolved.map { "row \($0.row + 1) \($0.side.rawValue)" }.joined(separator: ", ")
      let problems = probe.refusal.map { [$0] } ?? seedProblems(probe.result(updated: today()))
      if !problems.isEmpty {
        note +=
          "\n\nThis can't be a seed: " + problems.joined(separator: "; ")
          + ".\nReturn keeps the answers for checking, without a seed. U undoes answers to correct them."
      }
      panel.showText(
        "Probe finished.\nReturn saves the seed · U undoes the last answer · Esc leaves without saving" + note)
      return
    }
    var prims: [Primitive] = [.rect(Rect(x: Double(q.column), y: Double(q.row), width: 1, height: 1), level: 1)]
    // dim marks on the asked row, on the asked side, out where the screen shows
    if q.side != .right {
      prims.append(.rect(Rect(x: Double(box.x - 12), y: Double(q.row), width: 4, height: 1), level: 0.4))
    }
    if q.side != .left {
      prims.append(.rect(Rect(x: Double(box.maxX + 8), y: Double(q.row), width: 4, height: 1), level: 0.4))
    }
    let (asked, about) = probe.progress
    let side = q.side == .bottom ? "bottom edge, under the notch" : "\(q.side.rawValue) edge, row \(q.row + 1)"
    panel.showStimulus(
      Stimulus(background: 0, primitives: prims), progress: Double(asked) / Double(max(1, about)),
      text:
        "Is the white dot visible? Y or → yes · N or ← no\n\(side) · question \(asked + 1) of about \(about)\nU undo · Esc leave"
        + (earlyReturn ? "\nReturn saves once the last question is answered." : "")
    )
  }

  func key(_ key: RunnerKey) {
    switch key {
    case .right, .character("y"): probe.answer(visible: true)
    case .left, .character("n"): probe.answer(visible: false)
    case .character("u"): probe.undo()
    case .enter:
      guard probe.isFinished else {
        earlyReturn = true
        break
      }
      panel.close()
      done(probe)
      return
    case .escape:
      panel.close()
      done(nil)
      return
    default: return
    }
    draw()
  }
}

/// The observer session: alignment before each block, then the block's trials, answers appended to the log.
@MainActor
final class TaskRunner: PanelInput {
  enum Phase { case aligning, trial, gap, paused, idle }
  private(set) var run: ObserverRun
  private let writer: LogWriter
  private var panel: PanelWindow!
  private var phase = Phase.idle
  private var shownAt = Date()
  private var current: (point: SamplePoint, x: Double, stimulus: Stimulus, block: Int)?
  private var block = 0
  let onBlockEnd: @MainActor (Int) -> Void
  let onFinished: @MainActor () -> Void

  init(
    screen: NSScreen, space: LinearDisplaySpace, run: ObserverRun, log: URL,
    onBlockEnd: @escaping @MainActor (Int) -> Void,
    onFinished: @escaping @MainActor () -> Void
  ) throws {
    self.run = run
    writer = try LogWriter(url: log, first: try run.headerLine())
    self.onBlockEnd = onBlockEnd
    self.onFinished = onFinished
    panel = PanelWindow(screen: screen, space: space, input: self)
  }

  var progress: Double { Double(run.completed) / Double(max(1, run.totalTrials)) }

  /// Opens the panel at the current block's alignment step.
  func beginBlock() {
    block = run.currentBlock
    panel.show()
    align()
  }

  private func align() {
    phase = .aligning
    let legend = """
      Vernier: is the lower edge left (←) or right (→) of the edge above? Is the edge beside the notch above (↑) or below (↓)?
      Matching, on grey: is the outer dot (↑) or the inner dot (↓) brighter?
      Space: can't tell · P or Esc: pause
      """
    let head = "Block \(block) of \(run.header.blocks), about 10 minutes"
    switch run.header.alignment {
    case .reflection:
      panel.showRing(
        at: run.ring(block: block), radius: 40,
        text:
          "\(head)\nClose one eye. Move the head until the open eye's reflection sits inside the ring, then press Return.\n\n\(legend)"
      )
    case .fixed, .none:
      panel.showRing(
        at: nil, radius: 0, text: "\(head)\nPlace the head at the fixed position, then press Return.\n\n\(legend)")
    }
  }

  private func nextTrial() {
    guard let t = run.next() else {
      finish()
      return
    }
    current = t
    phase = .trial
    shownAt = Date()
    panel.showStimulus(t.stimulus, progress: progress, layout: run.header.subpixels)
  }

  func key(_ key: RunnerKey) {
    switch phase {
    case .aligning:
      if case .enter = key {
        run.confirmAlignment()
        nextTrial()
      } else if case .escape = key {
        pause()
      }
    case .trial:
      if case .escape = key { return pause() }
      if case .character("p") = key { return pause() }
      guard let t = current, let k = key.observerKey, let a = answer(for: k, at: t.point) else { return }
      let ms = Int(Date().timeIntervalSince(shownAt) * 1000)
      run.record(a, milliseconds: ms)
      if let r = run.records.last { try? writer.append(try run.line(for: r)) }
      current = nil
      phase = .gap
      panel.blank(progress: progress)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
        MainActor.assumeIsolated { self?.afterGap() }
      }
    case .paused:
      if case .enter = key { align() }
      if case .character("q") = key { finish() }
    case .gap, .idle:
      return
    }
  }

  private func afterGap() {
    guard phase == .gap else { return }
    if run.completed >= run.totalTrials { return finish() }
    if run.currentBlock != block {
      phase = .idle
      panel.close()
      onBlockEnd(run.currentBlock)
      return
    }
    nextTrial()
  }

  private func pause() {
    phase = .paused
    panel.showText(
      "Paused. Every answer so far is saved.\nReturn resumes, after aligning again · Q ends the session here")
  }

  private func finish() {
    phase = .idle
    panel.close()
    onFinished()
  }
}
