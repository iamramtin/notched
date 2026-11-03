// NotchAtlasMac: display identification on macOS (model, panel, vendor, product, reported notch). Reads display
// facts only; never requests Screen Recording or microphone access.
import NotchAtlasCore

/// Module identity.
public enum NotchAtlasMac {
  /// Version of the core library this module was built against.
  public static let coreVersion = NotchAtlas.version
}
