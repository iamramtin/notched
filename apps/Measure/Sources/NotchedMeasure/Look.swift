// Mimeo's look for the window: paper, ink, amber, 28 pt buttons with corners 10.
import SwiftUI

enum Look {
  /// Paper, #fbfaf7: the window.
  static let paper = Color(.sRGB, red: 0xfb / 255, green: 0xfa / 255, blue: 0xf7 / 255)
  /// Ink, #1c1a17: text on paper and on amber.
  static let ink = Color(.sRGB, red: 0x1c / 255, green: 0x1a / 255, blue: 0x17 / 255)
  /// Amber, #e8962e: the primary button and selection.
  static let amber = Color(.sRGB, red: 0xe8 / 255, green: 0x96 / 255, blue: 0x2e / 255)
  /// The card border on paper: ink at 16%.
  static let border = ink.opacity(0.16)
  static let buttonHeight = 28.0
  static let buttonCorner = 10.0
}

/// A button 28 pt high with corners 10: amber with ink text when primary, ink at 8% otherwise.
struct LookButtonStyle: ButtonStyle {
  var primary = false
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 13, weight: .semibold))
      .foregroundStyle(Look.ink)
      .padding(.horizontal, 12).frame(height: Look.buttonHeight)
      .background(
        RoundedRectangle(cornerRadius: Look.buttonCorner, style: .continuous)
          .fill(primary ? Look.amber : Look.ink.opacity(0.08))
      )
      .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
  }
}

extension View {
  /// Paper and ink under the whole window, amber as the accent, and the look's buttons.
  func measureLook() -> some View {
    self
      .buttonStyle(LookButtonStyle())
      .tint(Look.amber)
      .foregroundStyle(Look.ink)
      .scrollContentBackground(.hidden)
      .background(Look.paper)
      .environment(\.colorScheme, .light)
  }

  /// The primary action: amber.
  func primaryAction() -> some View { buttonStyle(LookButtonStyle(primary: true)) }
}
