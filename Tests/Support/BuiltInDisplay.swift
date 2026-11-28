// Whether this machine has an active built-in display. Tests that read the display gate on it: a CI virtual machine
// and a Mac in clamshell mode have none, and the readers then answer with a `display` error.
#if os(macOS)
  import CoreGraphics

  /// The identifier of the active built-in display, or nil.
  public func activeBuiltInDisplayID() -> CGDirectDisplayID? {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(32, &ids, &count) == .success else { return nil }
    return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
  }
#endif

/// Whether a built-in display is active. Always false off macOS.
public let hasActiveBuiltInDisplay: Bool = {
  #if os(macOS)
    return activeBuiltInDisplayID() != nil
  #else
    return false
  #endif
}()
