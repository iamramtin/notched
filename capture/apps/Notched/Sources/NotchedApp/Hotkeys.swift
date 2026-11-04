// Global shortcuts with Carbon's hot keys, which need no Accessibility permission and report both press and release,
// so one shortcut can do one thing tapped and another held. Registration failures, and shortcuts macOS also uses,
// are reported rather than lost.
import AppKit
import Carbon.HIToolbox
import NotchedCore

@MainActor
final class Hotkeys {
  /// What each registered shortcut is, and any problem with it.
  struct Entry {
    let binding: HotkeyBinding
    let label: String
    /// Why it isn't registered, or what else uses it; nil when it works.
    let problem: String?
  }

  private(set) var entries: [Entry] = []
  private var machine = HoldMachine(bindings: [:], holdSeconds: 0.4)
  private var refs: [EventHotKeyRef] = []
  private var timers: [Int: DispatchWorkItem] = [:]
  private var handler: EventHandlerRef?
  private let perform: (Action) -> Void
  private let isRecording: () -> Bool
  private static let signature: OSType = 0x4E_74_63_68  // "Ntch"

  init(perform: @escaping (Action) -> Void, isRecording: @escaping () -> Bool) {
    self.perform = perform
    self.isRecording = isRecording
    var specs = [
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
    ]
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, data in
        guard let event, let data else { return OSStatus(eventNotHandledErr) }
        var id = EventHotKeyID()
        GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &id)
        let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
        let hotkeys = Unmanaged<Hotkeys>.fromOpaque(data).takeUnretainedValue()
        MainActor.assumeIsolated { hotkeys.event(Int(id.id), pressed: pressed) }
        return noErr
      }, specs.count, &specs, Unmanaged.passUnretained(self).toOpaque(), &handler)
  }

  /// Registers `bindings` in place of the current ones.
  func install(_ bindings: [HotkeyBinding], holdSeconds: Double) {
    for r in refs { UnregisterEventHotKey(r) }
    refs = []
    for t in timers.values { t.cancel() }
    timers = [:]
    entries = []
    var registered: [Int: HotkeyBinding] = [:]
    let system = systemShortcuts()
    for (n, b) in bindings.enumerated() {
      guard let combo = parseKeyCombo(b.keys) else {
        entries.append(Entry(binding: b, label: b.keys, problem: "not a shortcut"))
        continue
      }
      let label = keyLabel(combo)
      var ref: EventHotKeyRef?
      let status = RegisterEventHotKey(
        combo.keyCode, combo.modifiers, EventHotKeyID(signature: Self.signature, id: UInt32(n + 1)),
        GetApplicationEventTarget(), 0, &ref)
      guard status == noErr, let ref else {
        let why =
          status == OSStatus(eventHotKeyExistsErr)
          ? "another app has registered it" : "macOS refused it (error \(status))"
        entries.append(Entry(binding: b, label: label, problem: why))
        continue
      }
      refs.append(ref)
      registered[n + 1] = b
      let clash = system.contains { $0.code == combo.keyCode && $0.modifiers == combo.modifiers }
      entries.append(
        Entry(
          binding: b, label: label,
          problem: clash
            ? "macOS also uses it (System Settings › Keyboard › Keyboard Shortcuts); turn that one off for Notched to get it"
            : nil))
    }
    machine = HoldMachine(bindings: registered, holdSeconds: holdSeconds)
  }

  var problems: [String] { entries.compactMap { e in e.problem.map { "\(e.label): \($0)" } } }

  private func event(_ id: Int, pressed: Bool) {
    let effects = pressed ? machine.press(id, recording: isRecording()) : machine.release(id)
    apply(effects)
  }

  private func apply(_ effects: [HotkeyEffect]) {
    for e in effects {
      switch e {
      case .perform(let a): perform(a)
      case .startHoldTimer(let id, let seconds):
        let work = DispatchWorkItem { [weak self] in
          MainActor.assumeIsolated {
            guard let self else { return }
            self.timers[id] = nil
            self.apply(self.machine.holdElapsed(id))
          }
        }
        timers[id]?.cancel()
        timers[id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
      case .cancelHoldTimer(let id):
        timers.removeValue(forKey: id)?.cancel()
      }
    }
  }

  /// The macOS shortcuts that are turned on, as key codes and Carbon modifier masks.
  private func systemShortcuts() -> [(code: UInt32, modifiers: UInt32)] {
    var array: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&array) == noErr, let list = array?.takeRetainedValue() as? [[String: Any]] else {
      return []
    }
    return list.compactMap { d in
      guard (d[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
        let code = d[kHISymbolicHotKeyCode as String] as? Int,
        let mods = d[kHISymbolicHotKeyModifiers as String] as? Int
      else { return nil }
      return (UInt32(code), UInt32(mods) & (Modifier.command | Modifier.shift | Modifier.option | Modifier.control))
    }
  }
}
