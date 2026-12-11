// The two full-screen procedures: the panel probe, which makes a seed, and the observer session.
import AppKit
import NotchedCore
import NotchedMac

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
  private let kind: CutoutKind
  private var panel: PanelWindow!
  private let done: @MainActor (Probe?) -> Void
  private var stage = Stage.intro
  /// The practice dot was answered not seen, so its screen adds a hint.
  private var practiceMissed = false
  /// Return was pressed before the probe finished.
  private var earlyReturn = false
  private var blink: Timer?

  init(
    screen: NSScreen, space: LinearDisplaySpace, start: RowMask, kind: CutoutKind = .notch,
    done: @escaping @MainActor (Probe?) -> Void
  ) {
    self.start = start
    self.kind = kind
    probe = makeProbe(start: start, kind: kind)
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
    let problems = probe.seedProblems(updated: today(), kind: kind)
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

/// The observer session. Each screen carries only the step at hand: a short start screen, then before each block
/// "close one eye" and the alignment ring as two screens, and the first time a kind of picture comes up, a card that
/// describes it and its keys. While a picture is up, one line at the bottom asks its question; a key that doesn't
/// answer it brightens that line and names the right keys. Answers are appended to the log as they come.
@MainActor
final class TaskRunner: PanelInput {
  enum Phase { case intro, closeEye, aligning, card, trial, gap, paused, idle }
  private(set) var run: ObserverRun
  private let writer: LogWriter
  private var panel: PanelWindow!
  private var phase = Phase.idle
  private var shownAt = Date()
  private var current: (point: SamplePoint, x: Double, stimulus: Stimulus, block: Int)?
  private var block = 0
  /// The questions already introduced with a card, one per kind of picture.
  private var introduced: Set<String> = []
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

  /// Opens the panel: the start screen on a session's first block, otherwise straight to "close one eye".
  func beginBlock() {
    block = run.currentBlock
    panel.show()
    if run.completed == 0 {
      phase = .intro
      panel.showText(Self.introText)
    } else {
      closeEye()
    }
  }

  static let introText = """
    Pictures will appear at the top of the screen, next to the notch.

    Each picture asks one simple question.
    Answer it with the arrow keys.

    Press Return.
    """

  private var partLine: String { run.header.blocks > 1 ? "PART \(block) OF \(run.header.blocks)\n\n" : "" }

  private func closeEye() {
    phase = .closeEye
    panel.showText("\(partLine)Close one eye.\nKeep that eye closed until the end.\n\nPress Return.")
  }

  private func align() {
    phase = .aligning
    switch run.header.alignment {
    case .reflection:
      panel.showRing(
        at: run.ring(block: block), radius: 40,
        text: """
          Look at the circle at the top of the screen.

          In the dark glass, find the reflection of your open eye.
          Move your head until that reflection is inside the circle.

          Press Return.
          """)
    case .fixed, .none:
      panel.showRing(at: nil, radius: 0, text: "Put your head at the fixed position.\n\nPress Return.")
    }
  }

  private func nextTrial() {
    guard let t = run.next() else {
      finish()
      return
    }
    current = t
    let q = question(for: t.point, hole: isHole)
    if !introduced.contains(q) {
      introduced.insert(q)
      phase = .card
      panel.showText(Self.cardText(for: t.point, hole: isHole))
      return
    }
    showTrial(hint: Self.hint(for: t.point, hole: isHole), loud: false)
  }

  private func showTrial(hint: String, loud: Bool) {
    guard let t = current else { return }
    phase = .trial
    shownAt = Date()
    panel.showStimulus(t.stimulus, progress: progress, hint: hint, loud: loud, layout: run.header.subpixels)
  }

  /// The card shown before the first picture of each kind: what it looks like and which keys answer it.
  static func cardText(for p: SamplePoint, hole: Bool = false) -> String {
    let body =
      if hole {
        holeCardBody(for: p)
      } else if p.task.isVernier, p.normal.dy == 0 {
        """
        Two white patches, one above the other, next to the notch.

        Is the LOWER patch's edge further LEFT or further RIGHT?

        ←  left          →  right
        """
      } else if p.task.isVernier {
        """
        Two white patches side by side, under the notch.

        Is the edge BESIDE the notch HIGHER or LOWER than the notch's bottom?

        ↑  higher          ↓  lower
        """
      } else {
        """
        Two tiny dots on a grey screen, next to the notch.

        Which dot is BRIGHTER?

        ↑  the outer one          ↓  the inner one, at the notch
        """
      }
    return "NEW KIND OF PICTURE\n\n" + body + "\n\nNot sure? Press Space.\n\nPress Return to see it."
  }

  /// What a picture looks like when the edge is a hole's; the question is the line that the picture is answered by.
  private static func holeCardBody(for p: SamplePoint) -> String {
    let q = question(for: p, hole: true)
    if p.task.isVernier, p.normal.dy == 0 {
      return "Two white patches, one above the other, next to the hole.\n\n\(q)\n\n←  left          →  right"
    } else if p.task.isVernier {
      return "Two white patches side by side, next to the hole.\n\n\(q)\n\n↑  higher          ↓  lower"
    }
    return
      "Two tiny dots on a grey screen, next to the hole.\n\n\(q)\n\n↑  the outer one          ↓  the inner one, at the hole"
  }

  /// Whether the session measures a hole: its plan has a hole's segments.
  private var isHole: Bool { run.header.plan.contains { $0.segment.isHole } }

  /// The line under a picture: its question and keys, then Space and P.
  static func hint(for p: SamplePoint, hole: Bool = false) -> String {
    "\(question(for: p, hole: hole))     Space: not sure     P: pause"
  }

  /// The line after a key that doesn't answer this picture.
  static func wrongKeyHint(for p: SamplePoint, hole: Bool = false) -> String {
    let keys = p.task.isVernier && p.normal.dy == 0 ? "← or →" : "↑ or ↓"
    return "Use \(keys) for this picture, or Space if not sure.     \(question(for: p, hole: hole))"
  }

  func key(_ key: RunnerKey) {
    switch phase {
    case .intro:
      if case .enter = key { closeEye() } else if case .escape = key { pause() }
    case .closeEye:
      if case .enter = key { align() } else if case .escape = key { pause() }
    case .aligning:
      if case .enter = key {
        run.confirmAlignment()
        nextTrial()
      } else if case .escape = key {
        pause()
      }
    case .card:
      if case .enter = key, let t = current { showTrial(hint: Self.hint(for: t.point, hole: isHole), loud: false) }
      if case .escape = key { pause() }
      if case .character("p") = key { pause() }
    case .trial:
      if case .escape = key { return pause() }
      if case .character("p") = key { return pause() }
      guard let t = current else { return }
      guard let k = key.observerKey, let a = answer(for: k, at: t.point) else {
        return panel.setHint(Self.wrongKeyHint(for: t.point, hole: isHole), loud: true)
      }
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
      if case .enter = key { closeEye() }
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
    panel.showText("PAUSED\n\nYour answers are saved.\n\nReturn: carry on\nQ: stop here")
  }

  private func finish() {
    phase = .idle
    panel.close()
    onFinished()
  }
}
