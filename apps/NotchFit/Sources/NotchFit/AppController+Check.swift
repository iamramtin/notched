// The edge check's course: the display, the profile, the line, the marks, the record.
import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedProfiles

extension AppController {
  /// Opens the check, or the card that says why it cannot run.
  func startCheck(_ parsed: Result<CheckOptions, NotchedError>) {
    let options: CheckOptions
    switch parsed {
    case .failure(let error):
      return show(.checkProblem(error.message))
    case .success(let value):
      options = value
    }
    guard let display = activeDisplayFacts().first(where: \.isBuiltIn) else {
      return show(.checkNoBuiltInDisplay)
    }
    // a record names the OS build, and a build that cannot be read has no honest stand-in; a glow check saves no record
    let build = kernelOSBuild() ?? ""
    if options.style.forJudging && build.isEmpty { return show(.checkNoOSBuild) }
    let profile: Profile
    do {
      var folders = options.profiles.map { [expand($0)] } ?? []
      folders.append(seedsFolder(options).path)
      guard
        let chosen = try chooseCheckProfile(
          for: display.key, displayHasNotch: display.fingerprint.reportedNotch != nil, reference: options.profile,
          folders: folders, published: BundledProfiles.all)
      else { return show(.checkNoProfile(display.key)) }
      profile = chosen
    } catch let error as NotchedError {
      return show(.checkProblem(error.message))
    } catch {
      return show(.checkProblem("\(error)"))
    }
    let mode = DisplayMode(width: display.geometry.framebufferWidth, height: display.geometry.framebufferHeight)
    if let problem = edgeLineModeProblem(for: mode, profile: profile) { return show(.checkScaled(problem.message)) }
    let image: EdgeLineImage
    do {
      image = options.style == .crisp ? try edgeLine(profile, mode: mode) : try edgeLineGlow(profile, mode: mode)
    } catch {
      return show(.checkProblem("\((error as? NotchedError)?.message ?? "\(error)")"))
    }
    // a glow check saves nothing, so it asks for no handle
    var handle = ""
    if options.style.forJudging {
      if let h = options.handle, isValidHandle(h) { HandleStore.remember(h) }
      guard let resolved = HandleStore.resolve() else {
        NSApp.terminate(nil)
        return
      }
      handle = resolved
    }
    let checks = checksFolder(options)
    let g = display.geometry
    let model = CheckModel(
      profile: profile, image: image,
      displayLine:
        "\(display.name) · \(display.key.modelIdentifier) · mode \(mode) (the panel's own) · macOS build \(build.isEmpty ? "unknown" : build)",
      checksPath: (checks.path as NSString).abbreviatingWithTildeInPath)
    let controller = CheckWindowController(display: display, model: model)
    controller.onSave = { [weak self] marking in
      self?.saveCheck(
        marking, model: model, mode: g, build: build, handle: handle, style: options.style, folder: checks)
    }
    controller.onClose = { NSApp.terminate(nil) }
    checking = controller
    controller.show()
  }

  /// Builds the record from the marks and writes it; the model shows where, or why not. The profile is only read.
  private func saveCheck(
    _ marking: CheckMarking, model: CheckModel, mode g: DisplayGeometry, build: String, handle: String,
    style: EdgeLineStyle, folder: URL
  ) {
    do {
      let record = try marking.record(
        of: model.profile,
        mode: VisualCheck.Mode(
          framebufferWidth: g.framebufferWidth, framebufferHeight: g.framebufferHeight, native: g.isNative,
          scale: g.scale), osBuild: build, handle: handle, date: today(), style: style)
      let url = try saveCheckRecord(record, in: folder)
      model.result = .saved(path: (url.path as NSString).abbreviatingWithTildeInPath)
    } catch {
      model.result = .failed(reason: (error as? NotchedError)?.message ?? "\(error)")
    }
  }

  private func expand(_ path: String) -> String { (path as NSString).expandingTildeInPath }

  /// The seeds folder the check reads besides the published profiles: `--seeds`, or the default one.
  private func seedsFolder(_ options: CheckOptions) -> URL {
    if let dir = options.seeds { return URL(fileURLWithPath: expand(dir), isDirectory: true) }
    return seedsDirectory(
      applicationSupport: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
  }

  /// Where a record is saved: `--checks`, or `Application Support/Notched/checks`.
  private func checksFolder(_ options: CheckOptions) -> URL {
    if let dir = options.checks { return URL(fileURLWithPath: expand(dir), isDirectory: true) }
    return VisualCheckFolder.url(
      applicationSupport: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
  }
}
