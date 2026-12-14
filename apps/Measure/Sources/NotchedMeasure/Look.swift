// Mimeo's look for the window: paper, ink, amber, 28 pt buttons with corners 10.
import SwiftUI

enum Look {
  /// Paper: the window.
  static let paper = Token.paper
  /// Ink: text on paper and on amber.
  static let ink = Token.card
  /// Amber: the primary button and selection.
  static let amber = Token.gold
  /// The card border on paper: ink at 16%.
  static let border = Token.border
  static let buttonHeight = 28.0
  static let buttonCorner = Token.Radius.control
}

/// A button 28 pt high with corners 10: amber with ink text when primary, ink at 8% otherwise.
struct LookButtonStyle: ButtonStyle {
  var primary = false
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: Token.Size.control, weight: .semibold))
      .foregroundStyle(Look.ink)
      .padding(.horizontal, 12).frame(height: Look.buttonHeight)
      .background(
        RoundedRectangle(cornerRadius: Look.buttonCorner, style: .continuous)
          .fill(primary ? Look.amber : Token.inkFill)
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
