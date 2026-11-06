// The Settings window: opening at login, where captures go and what they're called, the shortcuts and any problem
// with them, and the clients allowed to capture. Everything else stays in the config file.
import AppKit
import MimeoCapture
import MimeoCore
import NotchedCore
import ServiceManagement
import SwiftUI

@MainActor
@Observable
final class SettingsModel {
  let store: ConfigStore
  let hotkeys: () -> [Hotkeys.Entry]
  let changed: () -> Void
  var folder = ""
  var template = ""
  var recordingTemplate = ""
  var templateProblem: String?
  var loginStatus = SMAppService.mainApp.status
  var loginProblem: String?
  var grants: [(key: String, decision: GrantDecision)] = []
  var shortcuts: [Hotkeys.Entry] = []

  init(store: ConfigStore, hotkeys: @escaping () -> [Hotkeys.Entry], changed: @escaping () -> Void) {
    self.store = store
    self.hotkeys = hotkeys
    self.changed = changed
    reload()
  }

  func reload() {
    let s = store.settings().settings
    folder = s.folder
    template = s.screenshotTemplate.text
    recordingTemplate = s.recordingTemplate.text
    templateProblem = nil
    loginStatus = SMAppService.mainApp.status
    grants = store.grants().sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    shortcuts = hotkeys()
  }

  var opensAtLogin: Bool {
    get { loginStatus == .enabled || loginStatus == .requiresApproval }
    set {
      do {
        if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        loginProblem = nil
      } catch {
        loginProblem = error.localizedDescription
      }
      loginStatus = SMAppService.mainApp.status
    }
  }

  func save(_ path: [String], _ value: String) {
    do {
      try store.set(path, .string(value))
      changed()
    } catch {
      templateProblem = "\(error)"
    }
  }

  /// Saves a name template, screenshots' under output.template and recordings' under recording.template.
  func saveTemplate(recording: Bool = false) {
    let text = recording ? recordingTemplate : template
    do {
      _ = try NameTemplate(text)
      save(recording ? ["recording", "template"] : ["output", "template"], text)
    } catch let e as NotchedError {
      templateProblem = e.message
    } catch {
      templateProblem = "\(error)"
    }
  }

  func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = "Use Folder"
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    folder = url.path
    save(["output", "folder"], folder)
  }

  func revoke(_ key: String) {
    try? store.setGrant(key, nil)
    reload()
  }
}

struct SettingsView: View {
  @Bindable var model: SettingsModel

  var body: some View {
    Form {
      Section("General") {
        Toggle("Open at Login", isOn: $model.opensAtLogin)
        if model.loginStatus == .requiresApproval {
          Text("Allow Mimeo in System Settings › General › Login Items.").font(.caption)
            .foregroundStyle(.secondary)
        }
        if let p = model.loginProblem { Text(p).font(.caption).foregroundStyle(.red) }
      }
      Section("Files") {
        LabeledContent("Folder") {
          HStack {
            Text(model.folder.isEmpty ? "The folder macOS saves screenshots to" : model.folder)
              .lineLimit(1).truncationMode(.middle).foregroundStyle(model.folder.isEmpty ? .secondary : .primary)
            Button("Choose…") { model.chooseFolder() }
            if !model.folder.isEmpty {
              Button("Default") {
                model.folder = ""
                model.save(["output", "folder"], "")
              }
            }
          }
        }
        HStack {
          TextField("Screenshot name", text: $model.template).onSubmit { model.saveTemplate() }
          Button("Save") { model.saveTemplate() }
        }
        HStack {
          TextField("Recording name", text: $model.recordingTemplate).onSubmit { model.saveTemplate(recording: true) }
          Button("Save") { model.saveTemplate(recording: true) }
        }
        Text("Fields: {date}, {time}, {kind}, {display}, {region}").font(.caption).foregroundStyle(.secondary)
        if let p = model.templateProblem { Text(p).font(.caption).foregroundStyle(.red) }
      }
      Section("Shortcuts") {
        ForEach(Array(model.shortcuts.enumerated()), id: \.offset) { _, e in
          VStack(alignment: .leading, spacing: 2) {
            HStack {
              Text(e.label).monospaced()
              Spacer()
              Text(actions(e.binding)).foregroundStyle(.secondary)
            }
            if let p = e.problem { Text(p).font(.caption).foregroundStyle(.orange) }
          }
        }
        Text("Change shortcuts with [[hotkeys.binding]] in the config file.").font(.caption)
          .foregroundStyle(.secondary)
      }
      Section("Clients") {
        if model.grants.isEmpty {
          Text(
            "No client has asked yet. The mimeo command line and mimeo-mcp each ask once, the first time they capture."
          )
          .foregroundStyle(.secondary)
        }
        ForEach(model.grants, id: \.key) { g in
          HStack {
            Text(g.key).monospaced().lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(g.decision == .allow ? "Allowed" : "Denied")
              .foregroundStyle(g.decision == .allow ? Color.green : Color.red)
            Button("Revoke") { model.revoke(g.key) }
          }
        }
      }
      Section {
        HStack {
          Text("Other settings are in the config file.").foregroundStyle(.secondary)
          Spacer()
          Button("Open Settings File") { NSWorkspace.shared.open(model.store.file) }
        }
      }
    }
    .formStyle(.grouped)
    .frame(width: 520)
    .fixedSize(horizontal: false, vertical: true)
  }

  func actions(_ b: HotkeyBinding) -> String {
    [b.tap.map { "tap: \($0.rawValue)" }, b.hold.map { "hold: \($0.rawValue)" }].compactMap { $0 }
      .joined(separator: " · ")
  }
}

extension AppController {
  @objc func showSettings() {
    if let w = settingsWindow {
      (w.contentViewController as? NSHostingController<SettingsView>)?.rootView.model.reload()
      NSApp.activate(ignoringOtherApps: true)
      w.makeKeyAndOrderFront(nil)
      return
    }
    let model = SettingsModel(
      store: store, hotkeys: { [weak self] in self?.hotkeys.entries ?? [] },
      changed: { [weak self] in self?.reloadHotkeys() })
    let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
    w.title = "Mimeo Settings"
    w.styleMask = [.titled, .closable]
    w.isReleasedWhenClosed = false
    w.center()
    settingsWindow = w
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
  }
}
