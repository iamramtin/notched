// The two full-screen procedures: the panel probe, which makes a seed, and the observer session.
import AppKit
import NotchAtlasCore
import NotchAtlasMac

/// The probe: an explanation, a practice dot well clear of the notch, then one question per lit pixel, answered
/// visible or hidden. The asked pixel blinks, so a single pixel is easy to find and can't be mistaken for anything
/// else, and a steady amber line beside it, on the side away from the notch, points to it. Its result is a seed,
/// never a measurement. Return saves only once every edge is placed or given up on; `done` gets the probe, or nil
/// when left with Esc.
@MainActor
final class ProbeRunner: PanelInput {
  private enum Stage { case intro, practice, questions }

  private var probe: Probe
  private let start: RowMask
  private var panel: PanelWindow!
  private let done: @MainActor (Probe?) -> Void
  private var stage = Stage.intro
  /// The practice dot was answered not seen, so its screen adds a hint.
  private var practiceMissed = false
  /// Return was pressed before the probe finished.
  private var earlyReturn = false
  private var blink: Timer?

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
    blink?.invalidate()
    blink = nil
    switch stage {
    case .intro:
      panel.showText(Self.introText(questions: probe.progress.about))
    case .practice:
      // well left of the notch, a few pixels down from the top edge, where nothing hides it
      let box = maskBounds(start) ?? PixelRect(x: start.panelWidth / 2, y: 0, width: 1, height: 1)
      let q = ProbeQuestion(row: 12, side: .left, column: max(40, box.x - 160))
      showBlinking(q, progress: nil, text: Self.practiceText(missed: practiceMissed))
    case .questions:
      guard let q = probe.question else {
        panel.showText(finishedText())
        return
      }
      let (asked, about) = probe.progress
      showBlinking(
        q, progress: Double(asked) / Double(max(1, about)),
        text: Self.questionText(q, number: asked + 1, about: about, earlyReturn: earlyReturn))
    }
  }

  /// Shows the pixel blinking, 0.4 s lit and 0.4 s dark, with the pointer steady beside it.
  private func showBlinking(_ q: ProbeQuestion, progress: Double?, text: String) {
    let lit = Stimulus(
      background: 0,
      primitives: [.rect(Rect(x: Double(q.column), y: Double(q.row), width: 1, height: 1), level: 1)])
    let dark = Stimulus(background: 0, primitives: [])
    var on = true
    panel.showStimulus(lit, progress: progress, text: text)
    panel.showPointer(Self.pointer(for: q), color: Self.pointerColor)
    let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        on.toggle()
        self?.panel.showStimulus(on ? lit : dark, progress: progress, text: text)
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    blink = timer
  }

  /// A mid-bright amber, easy to tell from the white dot and drawn outside the stimulus, so it adds no light to it.
  static let pointerColor = CGColor(srgbRed: 0.85, green: 0.55, blue: 0.1, alpha: 1)

  /// A line 40 px long and 4 px thick, 8 px from the pixel on the side away from the notch: left of a left edge,
  /// right of a right edge, below the bottom edge.
  static func pointer(for q: ProbeQuestion) -> PixelRect {
    switch q.side {
    case .left: PixelRect(x: q.column - 48, y: q.row - 1, width: 40, height: 4)
    case .right: PixelRect(x: q.column + 9, y: q.row - 1, width: 40, height: 4)
    case .bottom: PixelRect(x: q.column - 1, y: q.row + 9, width: 4, height: 40)
    }
  }

  static func introText(questions: Int) -> String {
    """
    FINDING THE EDGE OF THE NOTCH

    Each question shows ONE tiny white dot, blinking, right at the edge of the notch.
    A steady amber line beside it points to it. The amber line is only a pointer: ignore it.
    Some dots sit just outside the notch and show. Others sit just under its edge and don't.

    →   I see the blinking dot, even faintly
    ←   I don't see it, or I'm not sure

    About \(questions) questions, a few minutes. U undoes a wrong answer. Esc stops.
    Press → for a practice dot.
    """
  }

  static func practiceText(missed: Bool) -> String {
    let hint =
      missed
      ? "\n\nHINT: look at the very top edge of the screen, about 1.5 cm to the left of the notch,"
        + "\nat the right-hand end of the amber line. The dot is one pixel; lean in a little."
      : ""
    return """
      PRACTICE: this dot is well away from the notch, so it always shows.
      It blinks at the top edge of the screen, left of the notch, at the end of the amber line.

      →   I see it: start the real questions
      ←   I can't find it: show a hint
      """ + hint
  }

  static func questionText(_ q: ProbeQuestion, number: Int, about: Int, earlyReturn: Bool) -> String {
    let place =
      switch q.side {
      case .left: "LEFT edge of the notch, at the right-hand end of the amber line"
      case .right: "RIGHT edge of the notch, at the left-hand end of the amber line"
      case .bottom: "just UNDER the middle of the notch, at the top end of the amber line"
      }
    return """
      Can you see the blinking white dot?

      →   yes, I see it          ←   no, or not sure

      Look at the \(place).
      Question \(number) of about \(about) · U undo · Esc stop
      """ + (earlyReturn ? "\nReturn saves once the last question is answered." : "")
  }

  private func finishedText() -> String {
    var note =
      probe.unresolved.isEmpty
      ? ""
      : "\nCould not place: " + probe.unresolved.map { "row \($0.row + 1) \($0.side.rawValue)" }.joined(separator: ", ")
    let problems = probe.seedProblems(updated: today())
    if !problems.isEmpty {
      note +=
        "\n\nThis can't be a seed: " + problems.joined(separator: "; ")
        + ".\nReturn keeps the answers for checking, without a seed. U undoes answers to correct them."
    }
    return
      "DONE: every question is answered.\n\nPress Return to save.\nU undoes the last answer · Esc leaves without saving"
      + note
  }

  func key(_ key: RunnerKey) {
    switch (stage, key) {
    case (_, .escape):
      close()
      done(nil)
      return
    case (.intro, .right), (.intro, .enter), (.intro, .space), (.intro, .character("y")):
      stage = .practice
    case (.practice, .right), (.practice, .character("y")):
      stage = .questions
    case (.practice, .left), (.practice, .character("n")):
      practiceMissed = true
    case (.questions, .right), (.questions, .character("y")):
      probe.answer(visible: true)
    case (.questions, .left), (.questions, .character("n")):
      probe.answer(visible: false)
    case (.questions, .character("u")):
      probe.undo()
    case (.questions, .enter):
      guard probe.isFinished else {
        earlyReturn = true
        break
      }
      close()
      done(probe)
      return
    default: return
    }
    draw()
  }

  private func close() {
    blink?.invalidate()
    blink = nil
    panel.close()
  }
}

/// The observer session: alignment before each block, then the block's trials, answers appended to the log.
@MainActor
final class TaskRunner: PanelInput {
  enum Phase { case intro, aligning, trial, gap, paused, idle }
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

  /// Opens the panel: how the session works on its first block, then the block's alignment step.
  func beginBlock() {
    block = run.currentBlock
    panel.show()
    if run.completed == 0 {
      phase = .intro
      panel.showText(Self.introText)
    } else {
      align()
    }
  }

  static let introText = """
    HOW THE SESSION WORKS

    Each picture appears right at the notch. Answer it with the arrow keys.
    The question is always written at the bottom of the screen.

    There are three kinds of picture:
    1.  Two white patches, one above the other, beside the notch.
         Is the LOWER patch's edge further LEFT (←) or further RIGHT (→)?
    2.  Two white patches side by side, under the notch.
         Is the edge BESIDE the notch HIGHER (↑) or LOWER (↓)?
    3.  Two tiny dots on a grey screen.
         Which is BRIGHTER: the OUTER one (↑) or the INNER one, at the notch (↓)?

    Not sure? Press Space. It's better than guessing.
    P pauses at any time. Every answer is saved as you go.

    Press Return to continue.
    """

  private func align() {
    phase = .aligning
    let head = "BLOCK \(block) OF \(run.header.blocks)  ·  about 10 minutes"
    switch run.header.alignment {
    case .reflection:
      panel.showRing(
        at: run.ring(block: block), radius: 40,
        text: """
          \(head)

          1.  Close one eye. Keep the same eye closed all session.
          2.  With the open eye, find its faint reflection in the screen's glass.
          3.  Move your head until that reflection is inside the circle.
          4.  Press Return.
          """)
    case .fixed, .none:
      panel.showRing(
        at: nil, radius: 0,
        text: "\(head)\n\n1.  Close one eye.\n2.  Put your head at the fixed position.\n3.  Press Return.")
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
    panel.showStimulus(
      t.stimulus, progress: progress, hint: "\(question(for: t.point))     Space: not sure  ·  P: pause",
      layout: run.header.subpixels)
  }

  func key(_ key: RunnerKey) {
    switch phase {
    case .intro:
      if case .enter = key { align() } else if case .escape = key { pause() }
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
      "PAUSED. Every answer so far is saved.\n\nReturn: carry on (the circle comes back first)\nQ: end the session here"
    )
  }

  private func finish() {
    phase = .idle
    panel.close()
    onFinished()
  }
}
