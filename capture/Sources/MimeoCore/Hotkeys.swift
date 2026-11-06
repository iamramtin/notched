// Tap and hold: one shortcut can do one thing tapped and another held. The decisions are kept apart from the
// keyboard so they can be tested; the app feeds in presses, releases, and elapsed hold timers, and carries out the
// effects.

/// What the app does in response to a shortcut event.
public enum HotkeyEffect: Equatable, Sendable {
  case perform(Action)
  /// Call `holdElapsed(id)` after `seconds`, unless cancelled.
  case startHoldTimer(id: Int, seconds: Double)
  case cancelHoldTimer(id: Int)
}

/// Tap and hold decisions for registered shortcuts, by id.
///
/// - A shortcut with no hold action runs its tap action on the press.
/// - With a hold action, the press waits: a release within `holdSeconds` runs the tap action, staying down that long
///   runs the hold action, and the release after it does nothing.
/// - While a recording runs, a press of any shortcut with `record` as its tap or hold action stops the recording at
///   once, so a tap stops a recording started by a hold.
/// - Repeated presses before a release (key repeat) are ignored.
public struct HoldMachine: Sendable {
  public var bindings: [Int: HotkeyBinding]
  public var holdSeconds: Double
  /// Shortcuts down, and whether their press has already been acted on.
  private var down: [Int: Bool] = [:]

  public init(bindings: [Int: HotkeyBinding], holdSeconds: Double) {
    self.bindings = bindings
    self.holdSeconds = holdSeconds
  }

  public mutating func press(_ id: Int, recording: Bool) -> [HotkeyEffect] {
    guard down[id] == nil, let b = bindings[id] else { return [] }
    if recording && (b.tap == .record || b.hold == .record) {
      down[id] = true
      return [.perform(.record)]
    }
    guard b.hold != nil else {
      down[id] = true
      return b.tap.map { [.perform($0)] } ?? []
    }
    down[id] = false
    return [.startHoldTimer(id: id, seconds: holdSeconds)]
  }

  public mutating func holdElapsed(_ id: Int) -> [HotkeyEffect] {
    guard down[id] == false, let hold = bindings[id]?.hold else { return [] }
    down[id] = true
    return [.perform(hold)]
  }

  public mutating func release(_ id: Int) -> [HotkeyEffect] {
    guard let acted = down.removeValue(forKey: id) else { return [] }
    guard !acted else { return [] }
    return [.cancelHoldTimer(id: id)] + (bindings[id]?.tap.map { [.perform($0)] } ?? [])
  }
}
