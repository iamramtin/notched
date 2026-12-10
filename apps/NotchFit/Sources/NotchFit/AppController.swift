// The app's course: check the display, ask for the handle, run the fit, save the seed, show the toast.
import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedProfiles
import SwiftUI

/// Today as YYYY-MM-DD in the local calendar.
func today() -> String {
  let f = DateFormatter()
  f.locale = Locale(identifier: "en_US_POSIX")
  f.calendar = Calendar(identifier: .gregorian)
  f.dateFormat = "yyyy-MM-dd"
  return f.string(from: Date())
}

/// A borderless card window that closes on Return or Esc.
final class CardWindow: NSWindow {
  var onClose: () -> Void = {}
  override var canBecomeKey: Bool { true }
  override func keyDown(with event: NSEvent) {
    if [36, 76, 53].contains(event.keyCode) { onClose() } else { super.keyDown(with: event) }
  }
}

/// The toast's window, which may lie above other windows but never takes the keyboard.
final class ToastWindow: NSWindow {
  override var canBecomeKey: Bool { false }
}

@MainActor
final class AppController {
  private let seeds: URL
  private let handleOverride: String?
  /// The check's options, or why they could not be read; nil when the app is not asked to check.
  private let check: Result<CheckOptions, NotchedError>?
  private var fit: FitWindowController?
  var checking: CheckWindowController?
  private var card: CardWindow?
  private var toast: ToastWindow?
  private var dismiss: DispatchWorkItem?

  /// - Parameter arguments: `--handle NAME` remembers a handle without asking; `--seeds DIR` saves and reads seeds in
  ///   DIR instead of the default seeds folder; `--check` runs the edge check instead of the fit (`CheckOptions`).
  init(arguments: [String]) {
    if arguments.contains("--check") {
      check = Result { try CheckOptions(arguments: arguments) }.mapError {
        $0 as? NotchedError ?? NotchedError(.usage, "\($0)")
      }
    } else {
      check = nil
    }
    func value(_ flag: String) -> String? {
      arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }
    handleOverride = value("--handle")
    if let dir = value("--seeds") {
      seeds = URL(fileURLWithPath: (dir as NSString).expandingTildeInPath, isDirectory: true)
    } else {
      let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      _ = try? SeedsFolder.migrate(applicationSupport: support)
      seeds = seedsDirectory(applicationSupport: support)
    }
  }

  func start() {
    if let check { return startCheck(check) }
    switch DisplayVerdict(displays: activeDisplayFacts()) {
    case .noBuiltInDisplay: show(.noBuiltInDisplay)
    case .noNotch: show(.noNotch)
    case .scaled: show(.scaled)
    case .ready(let display): begin(display)
    }
  }

  // MARK: the fit

  private func begin(_ display: DisplayFacts) {
    if let h = handleOverride, isValidHandle(h) { HandleStore.remember(h) }
    guard let handle = HandleStore.resolve() else {
      NSApp.terminate(nil)
      return
    }
    guard let notchPoints = display.fingerprint.reportedNotch, let toPanel = display.geometry.panelToPoints.inverse
    else {
      show(.noNotch)
      return
    }
    let session = Self.fitSession(
      display: display, notch: toPanel.apply(notchPoints), notchPoints: notchPoints,
      existing: existingSeed(display.key, in: seeds), existingHole: existingHoleSeed(display.key, in: seeds),
      seedFileExists: seedFileExists(display.key, in: seeds),
      holeFileExists: holeSeedFileExists(display.key, in: seeds))
    let url = seedURL(display.key, in: seeds)
    let holeURL = holeSeedURL(display.key, in: seeds)
    let g = display.geometry
    let context = ReviewContext(
      display:
        "\(display.name) · \(display.key.modelIdentifier) · \(Int(g.pointWidth)) × \(Int(g.pointHeight)) pt (default size)",
      seedPath: (url.path as NSString).abbreviatingWithTildeInPath,
      previousName: previousURL(of: url).lastPathComponent,
      holePath: (holeURL.path as NSString).abbreviatingWithTildeInPath,
      holePreviousName: previousURL(of: holeURL).lastPathComponent)
    let controller = FitWindowController(display: display, model: FitModel(session: session, review: context))
    controller.onSave = { [weak self] session in self?.save(session, display: display, handle: handle) }
    controller.onClose = { NSApp.terminate(nil) }
    fit = controller
    controller.show()
  }

  /// The fit's starting state: from the display's saved seed when there is one, its parameters and its corners, so a
  /// refit keeps and shows the corners already fitted and saving keeps them; a hole fit from the saved hole file,
  /// whose corners are the ones kept when there is no seed.
  static func fitSession(
    display: DisplayFacts, notch reported: Rect<PanelPixels>, notchPoints: Rect<DisplayPoints>, existing: Profile?,
    existingHole: Profile?, seedFileExists: Bool, holeFileExists: Bool
  ) -> FitSession {
    let started = HandFit.start(
      panelWidth: display.key.panelWidth, panelHeight: display.key.panelHeight, reported: notchPoints,
      scale: display.geometry.scale)
    let reading = existing.map { HandFit.start(reading: $0) }
    let start = reading?.fit ?? started
    // a hole fit starts from the hole file saved before, if any; it never starts from, or replaces, the seed
    let region = FitLayout(geometry: display.geometry).holeRegion
    let holeStart = existingHole.flatMap { HoleFit.start(from: $0, within: region) }
    return FitSession(
      reported: reported, start: start, replacesSeed: seedFileExists,
      seedUnread: reading?.unreadableApart ?? false, startedFromSeed: reading?.fit != nil,
      hole: holeStart
        ?? HoleFit.start(
          panelWidth: display.key.panelWidth, panelHeight: display.key.panelHeight, reportedDepth: reported.maxY,
          within: region),
      replacesHoleFile: holeFileExists, panelCorners: (existing ?? existingHole).map { PanelCornerFit.start(from: $0) })
  }

  private func save(_ session: FitSession, display: DisplayFacts, handle: String) {
    do {
      let profile = try session.profile(
        key: display.key, fingerprint: display.fingerprint, date: today(), contributor: handle)
      let report = try validateProfile(bytes: try profile.fileBytes())
      guard report.ok else {
        throw NotchedError(
          .profile, "the fit does not make a valid seed: " + report.problems.prefix(3).joined(separator: "; "))
      }
      // a hole fit goes to its own file: it never writes or replaces the display's seed
      let isHole = session.kind == .hole
      let url = isHole ? try saveHoleSeed(profile, in: seeds) : try saveSeed(profile, in: seeds)
      fit?.close()
      fit = nil
      let toast =
        isHole
        ? SavedToast(
          model: display.key.modelIdentifier, width: Int(session.hole.width), depth: Int(session.hole.height),
          hole: true)
        : SavedToast(model: display.key.modelIdentifier, width: Int(session.fit.width), depth: Int(session.fit.depth))
      showToast(toast, file: url, display: display)
    } catch {
      fit?.close()
      fit = nil
      show(
        EdgeCase(
          title: "Could not save the seed", tag: "Not saved", body: "\(error)",
          note: "Nothing was written. NotchFit closes on ⏎ or esc.", opensDisplaySettings: false))
    }
  }

  // MARK: cards

  func show(_ edge: EdgeCase) {
    let view = EdgeCaseCard(
      edge: edge,
      openSettings: {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
          NSWorkspace.shared.open(url)
        }
        NSApp.terminate(nil)
      },
      close: { NSApp.terminate(nil) })
    let hosting = NSHostingView(rootView: view.padding(24))
    let size = hosting.fittingSize
    let window = CardWindow(
      contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.level = .floating
    window.isReleasedWhenClosed = false
    window.onClose = { NSApp.terminate(nil) }
    window.contentView = hosting
    let screen = NSScreen.screens.first(where: { builtIn($0) }) ?? NSScreen.main ?? NSScreen.screens[0]
    // under the notch, below the menu bar, where the outline would have been
    window.setFrameOrigin(
      CGPoint(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.maxY - size.height - 12))
    card = window
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  private func builtIn(_ screen: NSScreen) -> Bool {
    guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else {
      return false
    }
    return CGDisplayIsBuiltin(id) != 0
  }

  private func showToast(_ content: SavedToast, file: URL, display: DisplayFacts) {
    let view = ToastCard(
      toast: content,
      openMeasure: {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.iamramtin.notched.measure") {
          NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
        NSApp.terminate(nil)
      },
      showInFinder: {
        NSWorkspace.shared.activateFileViewerSelecting([file])
        NSApp.terminate(nil)
      },
      close: { NSApp.terminate(nil) })
    let hosting = NSHostingView(rootView: view.padding(20))
    let size = hosting.fittingSize
    let window = ToastWindow(
      contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.level = .floating
    window.isReleasedWhenClosed = false
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.contentView = hosting
    let screen = NSScreen.screens.first(where: { builtIn($0) }) ?? NSScreen.main ?? NSScreen.screens[0]
    // the card's own edge sits 12 pt in from the visible frame's corner: the view's 20 pt padding holds the shadow
    window.setFrameOrigin(
      CGPoint(x: screen.visibleFrame.maxX - size.width + 8, y: screen.visibleFrame.minY - 8))
    toast = window
    window.orderFrontRegardless()
    let work = DispatchWorkItem { NSApp.terminate(nil) }
    dismiss = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
  }
}
