// Whether the built-in display can be fitted, and if not, why. The fit runs only on the built-in display, at its
// default size, where one framebuffer pixel is one panel pixel.
import NotchedCore
import NotchedMac

enum DisplayVerdict: Equatable {
  /// The built-in display reports a notch and runs at the panel's own size.
  case ready(DisplayFacts)
  /// No built-in display is active: a closed lid counts.
  case noBuiltInDisplay
  /// macOS reports no notch on the built-in display.
  case noNotch(DisplayFacts)
  /// A scaled mode: a mirrored built-in display at another size counts too.
  case scaled(DisplayFacts)

  init(displays: [DisplayFacts]) {
    guard let built = displays.first(where: \.isBuiltIn) else {
      self = .noBuiltInDisplay
      return
    }
    if built.fingerprint.reportedNotch == nil {
      self = .noNotch(built)
    } else if !built.geometry.isNative {
      self = .scaled(built)
    } else {
      self = .ready(built)
    }
  }
}
