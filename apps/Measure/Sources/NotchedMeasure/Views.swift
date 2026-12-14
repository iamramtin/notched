// The main window: display and settings, the seed, sessions, the live estimate, the report, and the inspector. No
// view edits a result by hand.
import AppKit
import NotchedCore
import SwiftUI

@main
struct MeasureApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate
  @State private var model = AppModel()

  var body: some Scene {
    WindowGroup("Notched Measure") {
      ContentView(model: model).frame(minWidth: 760, minHeight: 620)
    }
  }
}

/// Brings the window to the front at launch and whenever the app is opened again. macOS 15 keeps an app launched from
/// a terminal or script inactive, behind the active app, and lets it neither activate itself nor order its windows
/// above that app's. So until the app is first activated (a click on its window), the window floats above other
/// apps' windows; it returns to the normal level as soon as the app is active.
final class AppDelegate: NSObject, NSApplicationDelegate {
  private var observer: NSObjectProtocol?

  func applicationDidFinishLaunching(_ notification: Notification) {
    observer = NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in
      MainActor.assumeIsolated {
        for w in NSApp.windows where w.level == .floating && w.canBecomeMain { w.level = .normal }
      }
    }
    DispatchQueue.main.async { Self.bringToFront() }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    DispatchQueue.main.async { Self.bringToFront() }
    return true
  }

  @MainActor static func bringToFront() {
    NSApp.activate()
    for w in mainWindows { w.orderFrontRegardless() }
    // activation can be refused, or taken back by the app that was active; check once it has settled
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      guard !NSApp.isActive else { return }
      for w in mainWindows {
        w.level = .floating
        w.orderFrontRegardless()
      }
    }
  }

  @MainActor private static var mainWindows: [NSWindow] {
    NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }
  }
}

struct ContentView: View {
  @Bindable var model: AppModel

  var body: some View {
    TabView {
      MeasureTab(model: model).tabItem { Text("Measure") }
      ReportTab(model: model).tabItem { Text("Report") }
      InspectorTab(model: model).tabItem { Text("Inspector") }
    }
    .padding()
    .measureLook()
    .onAppear { DispatchQueue.main.async { AppDelegate.bringToFront() } }
    .alert(
      model.message ?? "", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })
    ) {
      Button("OK") { model.message = nil }
    }
  }
}

struct MeasureTab: View {
  @Bindable var model: AppModel

  var body: some View {
    Form {
      Section("Display") {
        if let f = model.facts {
          LabeledContent("Model", value: f.key.modelIdentifier)
          LabeledContent("Panel", value: "\(f.key.panelWidth)×\(f.key.panelHeight) px")
          LabeledContent("Mode", value: "\(f.geometry.framebufferWidth)×\(f.geometry.framebufferHeight) px")
          if let n = f.fingerprint.reportedNotch {
            LabeledContent("Reported notch", value: "\(fmt(n.width))×\(fmt(n.height)) pt at x \(fmt(n.x))")
          }
          LabeledContent("Colour profile", value: model.space?.name ?? "unknown")
        }
        if let p = model.problem { Text(p).foregroundStyle(.red) }
        Button("Check again") { model.refresh() }
      }
      Section("Observer") {
        TextField("Handle", text: $model.handle, prompt: Text("Type a name: letters, digits, - or _"))
          .textFieldStyle(.roundedBorder)
        Picker("Display glass", selection: $model.glass) {
          Text("Not chosen").tag(Optional<CoverGlass>.none)
          Text("Glossy").tag(Optional<CoverGlass>.some(.glossy))
          Text("Nano-texture (matte)").tag(Optional<CoverGlass>.some(.nanoTexture))
        }
        if model.glass == .nanoTexture {
          Text(
            "Nano-texture glass shows no reflection, so sessions use a fixed head position and every interval is widened by the parallax it could carry."
          )
          .font(.caption)
        }
      }
      Section("Seed") {
        if model.availableSeedKinds.contains(.hole) {
          Picker("Seed", selection: $model.seedKind) {
            Text("Notch").tag(CutoutKind.notch)
            Text("Hole").tag(CutoutKind.hole)
          }
          .pickerStyle(.segmented)
          .disabled(model.activity != .idle)
          Text(
            "Hole sessions are tested on simulated observers only; the app cannot tell whether this display has a hole."
          )
          .font(.caption)
        }
        if let s = model.seed {
          Text(
            "Seed \(s.id): \(s.contour.count) vertices, from \(s.measurements.first?.method.rawValue ?? "unknown"). A seed starts a session; it is never presented as the outline."
          )
        } else {
          Text(
            "No seed yet. The probe makes one: a few hundred quick yes-or-no questions about a blinking dot at the notch's edge. It explains itself on screen, with a practice dot first. NotchFit makes a quicker one by hand."
          )
        }
        HStack {
          Button("Run probe") { model.startProbe() }.primaryAction().disabled(!model.ready || model.seedKind == .hole)
          Button("Probe from a row-mask file…") {
            if let url = askMaskFile(model, action: "Probe") { model.startProbe(from: url) }
          }.disabled(!model.ready || model.seedKind == .hole)
          Button("Import a row-mask file as seed…") {
            if let url = askMaskFile(model, action: "Import") { model.importSeed(url) }
          }.disabled(model.facts == nil || model.seedKind == .hole)
        }
      }
      Section("Session") {
        switch model.activity {
        case .betweenBlocks(let next):
          Text("Block \(next - 1) done. Rest the eyes, then continue with block \(next).")
          if let e = model.estimate {
            EstimateView(report: e, reported: drawsNotchFacts(kind: reportKind(e)) ? reportedPixels : nil)
              .frame(height: 220)
          } else if model.reducing {
            ProgressView("Updating the estimate")
          }
          Button("Continue with block \(next)") { model.continueSession() }.primaryAction()
        case .measuring:
          Text("A session is running on the built-in display.")
        case .probing:
          Text("The probe is running on the built-in display.")
        case .showingTarget:
          Text("A camera target is showing on the built-in display. Esc closes it.")
        case .idle:
          Text(
            model.seedKind == .hole
              ? "Eight blocks, in a dark room, one eye open, about 50 cm from the screen. No session length has been measured for a hole."
              : "About 90 minutes in eight blocks of about 11 minutes, in a dark room, one eye open, about 50 cm from the screen."
          )
          Button("Start a session") { model.startSession() }
            .primaryAction()
            .disabled(!model.sessionNeeds.isEmpty)
          if !model.sessionNeeds.isEmpty {
            Text("To start a session: \(model.sessionNeeds.joined(separator: "; ")).").font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      }
      Section("Camera target") {
        Text(
          "Shows the frames of a camera session file full screen, one to one on the panel, to photograph for edge integration or photometry. → and ← change frames, H shows the hint line (keep it hidden for each photo), Esc closes. Nothing is recorded and nothing is measured."
        )
        .font(.caption)
        Button("Show camera target…") {
          if let url = openFile() { model.showCameraTarget(url) }
        }
        .disabled(!model.ready || model.activity != .idle)
      }
    }
    .formStyle(.grouped)
  }

  var reportedPixels: Rect<PanelPixels>? {
    guard let f = model.facts, let n = f.fingerprint.reportedNotch else { return nil }
    let s = f.fingerprint.scale
    return Rect(x: n.x * s, y: n.y * s, width: n.width * s, height: n.height * s)
  }
}

struct ReportTab: View {
  @Bindable var model: AppModel

  var body: some View {
    HSplitView {
      List(model.logs, id: \.self, selection: $model.selected) { url in Text(url.lastPathComponent) }
        .frame(minWidth: 200)
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Button("Reduce selected") { model.reduceSelected() }.primaryAction().disabled(
            model.selected.isEmpty || model.reducing)
          Button("Export logs…") { model.exportLogs() }.disabled(model.selected.isEmpty)
          if model.reducing { ProgressView().controlSize(.small) }
        }
        if let r = model.report {
          ReportView(model: model, report: r)
        } else {
          Text("Select one session, or sessions from different days, and reduce.").foregroundStyle(.secondary)
        }
        Spacer()
      }
      .frame(minWidth: 480)
    }
  }
}

/// The report's line about the panel description: the layout and its photo, how to give one, or why the saved one was
/// not used.
func panelLine(_ panel: PanelConstruction?, problem: String? = nil) -> String {
  if let problem { return "Panel: the saved description was not used (\(problem)); choose another to lift the cap" }
  guard let layout = panel?.subpixelLayout else {
    return "Panel: no layout stated; choose a panel description to lift the cap"
  }
  switch layout.verification {
  case .none: return "Panel: \(layout.name), not verified by a photo"
  case .photo(let digest): return "Panel: \(layout.name), verified by photo \(digest.dropFirst(7).prefix(12))"
  }
}

struct ReportView: View {
  let model: AppModel
  let report: ObserverReport

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 6) {
        EstimateView(report: report, reported: nil).frame(height: 220)
        Text(
          "Status: \(report.profile?.status.rawValue ?? "none") (the evidence supports \(report.eligibleStatus.rawValue))"
        ).bold()
        ForEach(report.statusCaps, id: \.reason.rawValue) { cap in
          Text("Capped at \(cap.status.rawValue): \(cap.reason.rawValue). \(cap.detail)").foregroundStyle(.orange)
        }
        Text(panelLine(model.reportPanel, problem: model.reportPanelProblem))
        Text("Instrument verification: none (observer method)")
        if let w = report.summary.width { Text("Width \(fmt(w.value)) px, 95% \(fmt(w.lower)) to \(fmt(w.upper))") }
        if let c = report.summary.centre {
          Text(centreLine(c, centredP: report.centred.p, kind: reportKind(report)))
        }
        Text("Bounds per segment (95%)").font(.headline)
        ForEach(report.segmentBounds, id: \.segment.rawValue.hashValue) { b in
          Text("\(b.segment.rawValue), \(b.task.rawValue): \(fmt(b.bound)) px over \(b.points) points")
        }
        Text("Calibration").font(.headline)
        ForEach(report.summary.vernier, id: \.configuration) { v in
          Text(
            "\(v.configuration): bias \(fmt(v.bias.value)) px (95% \(fmt(v.bias.lower)) to \(fmt(v.bias.upper))), spread \(fmt(v.sigma)) px"
          )
        }
        let m = report.summary.matching
        Text("M0: known = \(fmt(m.offset)) + \(fmt(m.gain)) × matched; largest bias \(fmt(m.maxBias))")
        Text("Checks").font(.headline)
        ForEach(report.checks, id: \.name) { c in
          Text("\(c.passed ? "Pass" : "Fail") \(c.name): \(c.detail)").foregroundStyle(
            c.passed ? Color.primary : Color.red)
        }
        HStack {
          Button("Panel description…") { model.choosePanel() }
          if let p = report.profile { Button("Export profile…") { model.export(profile: p) } }
        }
      }
      .textSelection(.enabled)
    }
  }
}

struct InspectorTab: View {
  @Bindable var model: AppModel

  var body: some View {
    VStack(alignment: .leading) {
      Button("Open a profile…") { model.inspect() }
      if let p = model.inspected {
        ProfileShape(profile: p).frame(height: 260)
        Text("\(p.id)").bold()
        Text(
          "Status \(p.status.rawValue)\(p.status.isAuthoritative ? "" : " (not authoritative)"); instrument verification \(p.instrumentVerification.rawValue); alignment \(p.alignment.rawValue)"
        )
        Text(
          "Error, 95th percentile: straight \(p.error.contourMax95Straight.map(fmt) ?? "not measured"), corner \(p.error.contourMax95Corner.map(fmt) ?? "not measured") px"
        )
        Text(p.measurements.map { "\($0.method.rawValue) \($0.date) by \($0.contributor)" }.joined(separator: "; "))
      }
      Spacer()
    }
  }
}

/// The kind of cut-out a report is of: the profile's, and when a failed blocking check left no profile, the kind of the
/// segments its estimates lie on.
func reportKind(_ report: ObserverReport) -> CutoutKind {
  cutoutKind(profileKind: report.profile?.cutout?.kind, segments: report.estimates.map(\.point.segment))
}

/// `profileKind` when a profile has one, otherwise a hole when any of `segments` belongs to a hole's contour, else a
/// notch.
func cutoutKind(profileKind: CutoutKind?, segments: [ContourSegment]) -> CutoutKind {
  profileKind ?? (segments.contains(where: \.isHole) ? .hole : .notch)
}

/// Whether a report of a cut-out of this kind states notch facts: the reported notch rectangle to draw, and a centring
/// on the panel. A hole has neither.
func drawsNotchFacts(kind: CutoutKind?) -> Bool { kind != .hole }

/// The report's centre line: for a notch, with its p-value for being centred on the panel; for a hole, the centre
/// alone.
func centreLine(_ c: Interval, centredP: Double, kind: CutoutKind?) -> String {
  let centre = "Centre \(fmt(c.value)) px, 95% \(fmt(c.lower)) to \(fmt(c.upper))"
  return drawsNotchFacts(kind: kind) ? centre + "; centred on the panel: p \(fmt(centredP))" : centre
}

/// The measured points with their 95% intervals along the normal, the contour, and the reported rectangle.
struct EstimateView: View {
  let report: ObserverReport
  let reported: Rect<PanelPixels>?

  var body: some View {
    Canvas { ctx, size in
      let contour = report.profile?.polygon ?? []
      let points = report.estimates.filter { !$0.point.task.isCalibration && $0.inRange }
      let all = contour + points.map(\.point.point)
      guard let fit = Fit(all, size: size) else { return }
      if let r = reported {
        ctx.stroke(Path(fit.rect(r)), with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
      }
      if !contour.isEmpty {
        var path = Path()
        path.addLines(contour.map(fit.point))
        path.closeSubpath()
        ctx.stroke(path, with: .color(.primary), lineWidth: 1)
      }
      for e in points {
        let a = e.point.point + e.point.normal * e.lower
        let b = e.point.point + e.point.normal * e.upper
        var bar = Path()
        bar.move(to: fit.point(a))
        bar.addLine(to: fit.point(b))
        ctx.stroke(bar, with: .color(e.point.task == .vernier ? .blue : .orange), lineWidth: 2)
      }
    }
  }
}

struct ProfileShape: View {
  let profile: Profile
  var body: some View {
    Canvas { ctx, size in
      guard let fit = Fit(profile.polygon, size: size) else { return }
      var path = Path()
      path.addLines(profile.polygon.map(fit.point))
      path.closeSubpath()
      ctx.fill(path, with: .color(.primary.opacity(0.8)))
    }
  }
}

/// Panel pixels to a view, keeping the aspect ratio, with a margin.
struct Fit {
  let x0: Double, y0: Double, k: Double
  init?(_ pts: [Point<PanelPixels>], size: CGSize) {
    guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(), let minY = pts.map(\.y).min(),
      let maxY = pts.map(\.y).max()
    else { return nil }
    let m = 6.0
    x0 = minX - m
    y0 = minY - m
    k = min(Double(size.width) / (maxX - minX + 2 * m), Double(size.height) / (maxY - minY + 2 * m))
  }
  func point(_ p: Point<PanelPixels>) -> CGPoint { CGPoint(x: (p.x - x0) * k, y: (p.y - y0) * k) }
  func rect(_ r: Rect<PanelPixels>) -> CGRect {
    CGRect(x: (r.x - x0) * k, y: (r.y - y0) * k, width: r.width * k, height: r.height * k)
  }
}

func fmt(_ v: Double) -> String { String(format: "%.3f", v) }

/// Asks for a row-mask file by its path, typed or pasted (`~` allowed), with Finder as the other way; the last
/// path is offered again. Returns nil when cancelled.
@MainActor
func askMaskFile(_ model: AppModel, action: String) -> URL? {
  let alert = NSAlert()
  alert.messageText = "Row-mask file"
  alert.informativeText = "Type or paste the file's path, such as ~/masks/Mac17,2-3024x1964.json."
  let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 24))
  field.stringValue = model.maskFilePath
  field.placeholderString = "~/masks/Mac17,2-3024x1964.json"
  field.lineBreakMode = .byTruncatingMiddle
  alert.accessoryView = field
  alert.addButton(withTitle: action)
  alert.addButton(withTitle: "Cancel")
  alert.addButton(withTitle: "Choose in Finder…")
  alert.window.initialFirstResponder = field
  switch alert.runModal() {
  case .alertFirstButtonReturn:
    model.maskFilePath = field.stringValue
    guard let url = model.maskFileURL else { return nil }
    return url
  case .alertThirdButtonReturn:
    guard let url = openFile() else { return nil }
    model.maskFilePath = url.path
    return url
  default:
    return nil
  }
}

@MainActor
func openFile() -> URL? {
  let panel = NSOpenPanel()
  panel.allowedContentTypes = [.json]
  // a mask file may sit in a hidden folder, which the panel hides otherwise
  panel.showsHiddenFiles = true
  return panel.runModal() == .OK ? panel.url : nil
}
