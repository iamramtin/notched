// Shortcut specs from the config ("cmd+shift+d", "hyper+r") as key codes and modifier masks for Carbon's
// RegisterEventHotKey. Key codes are positions on the keyboard (Carbon's kVK_ANSI_* values), not characters, so a
// shortcut stays on the same key whatever the layout. The values are written out here, so this builds on Linux; a
// macOS test checks them against Carbon's.
import Foundation

public struct KeyCombo: Equatable, Hashable, Sendable {
  public var keyCode: UInt32
  public var modifiers: UInt32
  public var spec: String
}

/// Carbon's modifier masks.
public enum Modifier {
  public static let command: UInt32 = 1 << 8
  public static let shift: UInt32 = 1 << 9
  public static let option: UInt32 = 1 << 11
  public static let control: UInt32 = 1 << 12
  /// Caps Lock set up as Hyper sends all four.
  public static let hyper: UInt32 = command | shift | option | control
}

/// Key names and their Carbon virtual key codes.
public let keyCodes: [String: UInt32] = [
  "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07, "c": 0x08, "v": 0x09,
  "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10, "t": 0x11, "1": 0x12, "2": 0x13, "3": 0x14,
  "4": 0x15, "6": 0x16, "5": 0x17, "9": 0x19, "7": 0x1A, "8": 0x1C, "0": 0x1D, "o": 0x1F, "u": 0x20, "i": 0x22,
  "p": 0x23, "l": 0x25, "j": 0x26, "k": 0x28, "n": 0x2D, "m": 0x2E,
  "return": 0x24, "tab": 0x30, "space": 0x31,
  "f1": 0x7A, "f2": 0x78, "f3": 0x63, "f4": 0x76, "f5": 0x60, "f6": 0x61, "f7": 0x62, "f8": 0x64, "f9": 0x65,
  "f10": 0x6D, "f11": 0x67, "f12": 0x6F,
]

/// Parses "cmd+shift+d", "ctrl+opt+cmd+r", "hyper+r". Modifiers: cmd (command), shift, opt (option, alt), ctrl
/// (control), hyper. One key: a letter, a digit, f1 to f12, space, return, or tab. At least one modifier, as a bare
/// letter would take that key from every app. Nil for anything else.
public func parseKeyCombo(_ spec: String) -> KeyCombo? {
  var modifiers: UInt32 = 0
  var key: UInt32?
  for part in spec.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
    switch part {
    case "cmd", "command": modifiers |= Modifier.command
    case "shift": modifiers |= Modifier.shift
    case "opt", "option", "alt": modifiers |= Modifier.option
    case "ctrl", "control": modifiers |= Modifier.control
    case "hyper": modifiers |= Modifier.hyper
    default:
      guard key == nil, let code = keyCodes[part] else { return nil }
      key = code
    }
  }
  guard let key, modifiers != 0 else { return nil }
  return KeyCombo(keyCode: key, modifiers: modifiers, spec: spec)
}

/// "⌘⇧D", "Hyper+R": how menus show a combo.
public func keyLabel(_ combo: KeyCombo) -> String {
  let name = keyCodes.first(where: { $0.value == combo.keyCode })?.key.uppercased() ?? "?"
  if combo.modifiers == Modifier.hyper { return "Hyper+\(name)" }
  var s = ""
  if combo.modifiers & Modifier.control != 0 { s += "⌃" }
  if combo.modifiers & Modifier.option != 0 { s += "⌥" }
  if combo.modifiers & Modifier.shift != 0 { s += "⇧" }
  if combo.modifiers & Modifier.command != 0 { s += "⌘" }
  return s + name
}
