// The app's state: the built-in display, the observer's settings, the seed, the session in progress, and reports.
import AppKit
import NotchedCore
import NotchedMac
import Observation

@MainActor
@Observable
final class AppModel {
  enum Activity: Equatable {
    case idle
    case probing
    case measuring
    case betweenBlocks(next: Int)
    case showingTarget
  }

  var facts: DisplayFacts?
  var screen: NSScreen?
  var space: LinearDisplaySpace?
  var problem: String?
  var activity = Activity.idle
  var seed: Profile?
  /// Which seed a session starts from: the display's notch seed, or its hole seed when it has one. Not kept between
  /// launches: every launch starts on the notch seed, so a notched Mac never measures a hole by default.
  var seedKind = CutoutKind.notch {
    didSet { if seedKind != oldValue { refresh() } }
  }
  /// The kind of cut-out the probe measures. Read once at launch from the environment variable
  /// `NOTCHED_MEASURE_PROBE_KIND` (`hole` for a hole on the top edge); every other value, and no value, is a notch.
  /// Not a control: the app cannot tell what the display has.
  let probeKind: CutoutKind
  /// The kinds of seed saved for the display.
  var availableSeedKinds: [CutoutKind] = []
  var logs: [URL] = []
  var selected: Set<URL> = []
  var report: ObserverReport?
  var reportLogs: [TrialLog] = []
  /// The log files `report` was reduced from.
  var reportURLs: [URL] = []
  /// The panel description the report was reduced with; nil when the display has none.
  var reportPanel: PanelConstruction?
  /// Why the display's saved panel description was not used for the report; nil when it was, or there is none.
  var reportPanelProblem: String?
  var reducing = false
  var message: String?
  /// The live estimate between blocks.
  var estimate: ObserverReport?
  var inspected: Profile?

  var glass: CoverGlass? {
    didSet { UserDefaults.standard.set(glass?.rawValue, forKey: "glass") }
  }
  var handle: String {
    didSet { UserDefaults.standard.set(handle, forKey: "handle") }
  }
  /// A row-mask file's path as typed, `~` allowed.
  var maskFilePath: String {
    didSet { UserDefaults.standard.set(maskFilePath, forKey: "maskFilePath") }
  }

  /// The typed row-mask file path as a file URL, or nil when empty.
  var maskFileURL: URL? {
    let p = maskFilePath.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !p.isEmpty else { return nil }
    return URL(fileURLWithPath: (p as NSString).expandingTildeInPath)
  }

  private var probeRunner: ProbeRunner?
  private var taskRunner: TaskRunner?
  private var targetViewer: TargetViewer?
  private var sessionLog: URL?

  init(environment: [String: String] = ProcessInfo.processInfo.environment) {
    probeKind = Self.probeKind(environment: environment)
    glass = UserDefaults.standard.string(forKey: "glass").flatMap(CoverGlass.init(rawValue:))
    handle = UserDefaults.standard.string(forKey: "handle") ?? ""
    maskFilePath = UserDefaults.standard.string(forKey: "maskFilePath") ?? ""
    refresh()
  }

  /// The probe's cut-out kind named by the environment: `hole` is a hole on the top edge, anything else a notch.
  nonisolated static func probeKind(environment: [String: String]) -> CutoutKind {
    environment["NOTCHED_MEASURE_PROBE_KIND"] == "hole" ? .hole : .notch
  }

  /// What a session still needs before it can start, as the Measure tab lists it; empty when it can start.
  var sessionNeeds: [String] {
    var needs: [String] = []
    if !ready { needs.append("the display check above to pass") }
    if seed == nil { needs.append("a seed (run the probe, or fit one by hand with NotchFit)") }
    if !handleValid { needs.append("a handle under Observer (letters, digits, - or _)") }
    if glass == nil { needs.append("the display glass under Observer") }
    return needs
  }

  var handleValid: Bool { handle.range(of: #"^[A-Za-z0-9][A-Za-z0-9_-]{0,38}$"#, options: .regularExpression) != nil }

  /// The alignment protocol the glass allows: reflection on glossy glass, a fixed head position on nano-texture.
  var alignment: Alignment { glass == .nanoTexture ? .fixed : .reflection }

  func refresh() {
    try? Storage.ensure()
    logs = Storage.sessionLogs()
    problem = nil
    guard let built = activeDisplayFacts().first(where: \.isBuiltIn) else {
      facts = nil
      problem = "No built-in display is active. Open the lid."
      return
    }
    facts = built
    availableSeedKinds = Storage.availableSeedKinds(built.key)
    screen = NSScreen.screens.first {
      ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == built.displayID
    }
    space = screen.flatMap { LinearDisplaySpace(screen: $0) }
    if !built.geometry.isNative {
      problem =
        "The built-in display runs at \(built.geometry.framebufferWidth)×\(built.geometry.framebufferHeight) px, not the panel's own \(built.key.panelWidth)×\(built.key.panelHeight). Choose its default size in System Settings > Displays: only there does each screen pixel sit on one panel pixel."
    } else if built.fingerprint.reportedNotch == nil,
      let lack = Storage.noNotchProblem(
        chosen: seedKind, available: availableSeedKinds, holeFile: seedFileName(built.key, kind: .hole) ?? "")
    {
      problem = lack
    } else if space == nil {
      problem = "The display's colour profile cannot be made linear, so stimuli cannot be drawn in linear light."
    }
    // a hole seed that is gone (or never was) leaves the notch seed chosen
    let settled = Storage.settledSeedKind(chosen: seedKind, available: availableSeedKinds)
    if settled != seedKind {
      seedKind = settled
      return
    }
    let read = Storage.readSeed(built.key, kind: seedKind)
    seed = read.seed
    if let refusal = read.refusal {
      message = "The saved seed is not used: \(refusal)."
    }
  }

  var ready: Bool { problem == nil && facts != nil && screen != nil && space != nil }

  // MARK: seed

  /// Runs the panel probe, starting from the reported rectangle with rounded corners, or from a row-mask file.
  func startProbe(from maskFile: URL? = nil) {
    guard seedKind == .notch, ready, let f = facts, let screen, let space, let n = f.fingerprint.reportedNotch else {
      return
    }
    var start: RowMask
    if let url = maskFile {
      guard let data = FileManager.default.contents(atPath: url.path) else {
        message = "No file at \(url.path)."
        return
      }
      guard let m = RowMask.decodeJSON([UInt8](data)), m.panelWidth == f.key.panelWidth,
        m.panelHeight == f.key.panelHeight
      else {
        message =
          "\(url.lastPathComponent) is not a row-mask file for this "
          + "\(f.key.panelWidth)×\(f.key.panelHeight) panel."
        return
      }
      start = m
    } else {
      let s = f.fingerprint.scale
      let r = PixelRect(
        x: Int((n.x * s).rounded()), y: 0, width: Int((n.width * s).rounded()), height: Int((n.height * s).rounded()))
      start = probeStart(
        reported: r, model: f.key.modelIdentifier, panelWidth: f.key.panelWidth, panelHeight: f.key.panelHeight,
        radius: Double(r.height) / 4)
    }
    start.model = f.key.modelIdentifier
    activity = .probing
    probeRunner = ProbeRunner(screen: screen, space: space, start: start, kind: probeKind) { [weak self] probe in
      guard let self else { return }
      self.activity = .idle
      self.probeRunner = nil
      guard let probe else {
        self.message = "Probe left without saving."
        return
      }
      let answers = try? Storage.saveProbeRecord(probe.record(date: today()), key: f.key)
      let kept = answers.map { "\n\nThe answers are in \($0.lastPathComponent), beside the seeds." } ?? ""
      let contributor = self.handleValid ? self.handle : "observer"
      let outcome: ProbeSeedOutcome
      do {
        outcome = try probeSeedOutcome(
          probe, kind: self.probeKind, key: f.key, fingerprint: f.fingerprint, contributor: contributor, date: today())
      } catch {
        self.message = "The probe result is not a valid seed: \(error)"
        return
      }
      switch outcome {
      case .problems(let problems):
        self.message =
          "No seed saved: " + problems.joined(separator: "; ")
          + ".\n\nProbe again, or use Probe from a row-mask file to start from a closer outline." + kept
      case .seed(let p):
        do {
          try Storage.saveSeed(p, kind: self.probeKind)
          // a hole seed has a file of its own: the notch seed in use stays, and the picker offers the hole
          if self.seedKind == self.probeKind { self.seed = p } else { self.refresh() }
          self.message =
            "Seed saved: \(probe.placed) of \(probe.edgeCount) edges placed"
            + (probe.unresolved.isEmpty ? "." : "; \(probe.unresolved.count) kept their start value.") + kept
        } catch {
          self.message = "The probe result is not a valid seed: \(error)"
        }
      }
    }
    probeRunner?.begin()
  }

  /// Shows the frames of the camera session file `url` full screen on the built-in display: the session's target,
  /// drawn by the same core functions `notched target` uses. Nothing is recorded.
  func showCameraTarget(_ url: URL) {
    guard ready, let f = facts, let screen, let space, activity == .idle else { return }
    do {
      guard let data = FileManager.default.contents(atPath: url.path) else {
        message = "No file at \(url.path)."
        return
      }
      let spec = try TargetSpec.decode(try JSONValue.parse([UInt8](data)))
      if let problem = TargetViewerState.problem(session: spec.key, display: f.key) {
        message = problem
        return
      }
      let startURL = url.deletingLastPathComponent().appendingPathComponent(spec.start)
      let plan = try targetPlan(spec, start: try loadProfile(atPath: startURL.path))
      activity = .showingTarget
      targetViewer = TargetViewer(screen: screen, space: space, plan: plan, key: f.key) { [weak self] in
        self?.activity = .idle
        self?.targetViewer = nil
      }
      targetViewer?.begin()
    } catch {
      activity = .idle
      message = (error as? NotchedError)?.message ?? "\(error)"
    }
  }

  /// Uses a row-mask file directly as the seed, without probing.
  func importSeed(_ url: URL) {
    guard seedKind == .notch, let f = facts else { return }
    guard let data = FileManager.default.contents(atPath: url.path) else {
      message = "No file at \(url.path)."
      return
    }
    guard let m = RowMask.decodeJSON([UInt8](data)) else {
      message = "\(url.lastPathComponent) is not a row-mask file."
      return
    }
    guard m.panelWidth == f.key.panelWidth, m.panelHeight == f.key.panelHeight else {
      message = "That mask is for a \(m.panelWidth)×\(m.panelHeight) panel."
      return
    }
    let problems = seedProblems(m)
    guard problems.isEmpty else {
      message = "That mask can't seed a session: " + problems.joined(separator: "; ") + "."
      return
    }
    do {
      let p = try seedProfile(
        from: m, key: f.key, fingerprint: f.fingerprint, method: .rowMask,
        contributor: handleValid ? handle : "observer", date: today())
      try Storage.saveSeed(p)
      seed = p
      message = "Seed imported. A probe from it gives a closer start."
    } catch {
      message = "That mask does not make a valid seed: \(error)"
    }
  }

  // MARK: session

  func startSession() {
    guard ready, let f = facts, let screen, let space, let seed, handleValid, let glass else { return }
    do {
      var rng = SystemRandomNumberGenerator()
      let header = SessionHeader(
        date: today(), observer: handle, simulated: false, glass: glass, alignment: alignment,
        // the stripe layout is assumed, not read from the panel: recorded so a corrected one can re-reduce the log
        colourProfile: space.name, subpixels: .assumed,
        key: f.key, fingerprint: f.fingerprint, start: seed.polygon,
        plan: try samplePlan(
          contour: seed.polygon, panelWidth: f.key.panelWidth, panelHeight: f.key.panelHeight, seedKind: seedKind),
        seed: rng.next())
      let run = try ObserverRun(header: header)
      let url = Storage.newSessionURL(date: header.date)
      sessionLog = url
      activity = .measuring
      estimate = nil
      taskRunner = try TaskRunner(
        screen: screen, space: space, run: run, log: url,
        onBlockEnd: { [weak self] next in self?.blockEnded(next: next) },
        onFinished: { [weak self] in self?.sessionFinished() })
      taskRunner?.beginBlock()
    } catch {
      activity = .idle
      let reason = (error as? NotchedError)?.message ?? "\(error)"
      message = Storage.sessionStartMessage(
        reason: reason, kind: seedKind, holeFile: seedFileName(f.key, kind: .hole) ?? "")
    }
  }

  func continueSession() {
    activity = .measuring
    taskRunner?.beginBlock()
  }

  private func blockEnded(next: Int) {
    activity = .betweenBlocks(next: next)
    guard let url = sessionLog else { return }
    reduceInBackground([url]) { [weak self] result in self?.estimate = result.report }
  }

  private func sessionFinished() {
    activity = .idle
    taskRunner = nil
    logs = Storage.sessionLogs()
    if let url = sessionLog {
      selected = [url]
      reduceSelected()
    }
  }

  // MARK: reports

  func reduceSelected() {
    let urls = Array(selected).sorted { $0.lastPathComponent < $1.lastPathComponent }
    guard !urls.isEmpty else { return }
    reduceForReport(urls)
  }

  /// Reduces `urls` and shows the result as the report. `reportURLs` changes with the report and its logs, when the
  /// reduction completes, so a panel saved while a reduction runs applies to the report on screen, not to the one
  /// pending.
  private func reduceForReport(_ urls: [URL]) {
    reduceInBackground(urls) { [weak self] result in
      self?.reportURLs = urls
      self?.report = result.report
      self?.reportLogs = result.logs
      self?.reportPanel = result.panel
      self?.reportPanelProblem = result.panelProblem
    }
  }

  /// What a background reduction produced. `panelProblem` says why the display's saved panel description, which no
  /// longer decodes, was left out of the reduction.
  private struct Reduced {
    var report: ObserverReport?
    var logs: [TrialLog]
    var panel: PanelConstruction?
    var panelProblem: String?
  }

  private func reduceInBackground(_ urls: [URL], done: @escaping @MainActor (Reduced) -> Void) {
    reducing = true
    Task.detached {
      var result = Reduced(report: nil, logs: [], panel: nil, panelProblem: nil)
      var failure: String?
      do {
        let logs = try urls.map { url -> TrialLog in
          guard let data = FileManager.default.contents(atPath: url.path) else {
            throw NotchedError(.file, "cannot read the log")
          }
          return try TrialLog.parse([UInt8](data))
        }
        // the display's saved panel description, whichever logs are chosen
        var panel: PanelConstruction?
        var problem: String?
        do { panel = try logs.first.flatMap { try Storage.loadPanel($0.header.key) } } catch { problem = "\(error)" }
        result = Reduced(
          report: try reduceObserverLogs(logs, panel: panel), logs: logs, panel: panel, panelProblem: problem)
      } catch {
        failure = "\(error)"
      }
      let r = result
      let failed = failure
      await MainActor.run {
        self.reducing = false
        if let m = failed { self.message = "Reduction failed: \(m)" }
        done(r)
      }
    }
  }

  func export(profile: Profile) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "\(profile.id).json"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do { try Data(try profile.fileBytes()).write(to: url, options: .atomic) } catch {
      message = "Could not save: \(error)"
    }
  }

  /// Stores a panel description file for the display of the reported sessions and reduces them again with it.
  func choosePanel() {
    guard let key = reportLogs.first?.header.key else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.message = "A panel description: technology and subpixel layout, with how the layout was verified"
    guard panel.runModal() == .OK, let url = panel.url, let data = FileManager.default.contents(atPath: url.path) else {
      return
    }
    do {
      try Storage.savePanel([UInt8](data), key: key)
      // the logs the report came from, not the current selection, which may be another display's
      reduceForReport(reportURLs)
    } catch {
      message = "Not a panel description: \(error)"
    }
  }

  func exportLogs() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.prompt = "Export logs here"
    guard panel.runModal() == .OK, let dir = panel.url else { return }
    for url in selected {
      try? FileManager.default.copyItem(at: url, to: dir.appendingPathComponent(url.lastPathComponent))
    }
  }

  func inspect() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    guard panel.runModal() == .OK, let url = panel.url, let data = FileManager.default.contents(atPath: url.path) else {
      return
    }
    do {
      let r = try validateProfile(bytes: [UInt8](data))
      guard r.ok, let p = r.profile else {
        message = "Not a valid profile: " + r.problems.prefix(3).joined(separator: "; ")
        return
      }
      inspected = p
    } catch {
      message = "Not a profile: \(error)"
    }
  }
}

/// A probe over `start` for a cut-out of `kind`: a hole on the top edge probes every row.
func makeProbe(start: RowMask, kind: CutoutKind) -> Probe {
  Probe(start: start, rows: defaultProbeRows(start, kind: kind))
}

/// What a finished probe makes: the reasons it cannot seed a session, or the seed profile, stating a hole on the top edge
/// when `kind` is a hole and a notch otherwise.
enum ProbeSeedOutcome {
  case problems([String])
  case seed(Profile)
}

func probeSeedOutcome(
  _ probe: Probe, kind: CutoutKind, key: ProfileKey, fingerprint: Fingerprint, contributor: String, date: String
) throws -> ProbeSeedOutcome {
  let problems = probe.seedProblems(updated: date, kind: kind)
  guard problems.isEmpty else { return .problems(problems) }
  return .seed(
    try seedProfile(
      from: probe.result(updated: date), key: key, fingerprint: fingerprint, method: .probe, contributor: contributor,
      date: date, cutout: kind == .hole ? .hole(.topEdge) : nil))
}
