// The cards that are not the fit: why it cannot run, and the toast after a save.
import AppKit
import SwiftUI

/// Why the fit cannot run, with what to do.
struct EdgeCase: Equatable {
  var title: String
  var tag: String
  var body: String
  var note: String
  /// Whether the card offers Displays settings.
  var opensDisplaySettings: Bool

  static let noNotch = EdgeCase(
    title: "No notch on this display", tag: "None reported",
    body:
      "macOS reports no safe area at the top of the built-in display, so there is no edge to fit. NotchFit draws nothing over the menu bar and closes on ⏎ or esc.",
    note:
      "Nothing is fitted against a guess: with no reported rectangle there is no start box and no key to save under.",
    opensDisplaySettings: false)

  static let noBuiltInDisplay = EdgeCase(
    title: "No built-in display", tag: "Lid closed",
    body:
      "The built-in display is not active, so there is no notch to fit. Open the lid and run NotchFit again. An external display is never fitted.",
    note: "A closed lid counts as no built-in display. NotchFit closes on ⏎ or esc.", opensDisplaySettings: false)

  static let scaled = EdgeCase(
    title: "Switch to the default size", tag: "Scaled display mode",
    body:
      "The built-in display runs at a scaled size, so a 1 px dot would land across two panel pixels at part brightness and no edge can be judged to the pixel.",
    note:
      "Only the default size puts each framebuffer pixel on one panel pixel, the condition Notched Measure also sets. Fitting is blocked, not approximated. A saved profile is in panel pixels, so it serves every mode afterwards.",
    opensDisplaySettings: true)
}

struct EdgeCaseCard: View {
  let edge: EdgeCase
  var openSettings: () -> Void = {}
  var close: () -> Void = {}
  static let width = 448.0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      TagPill(text: edge.tag)
      Text(edge.title).font(.system(size: Token.Size.title, weight: .semibold))
      Text(edge.body).font(.system(size: Token.Size.control)).fixedSize(
        horizontal: false, vertical: true)
      Text(edge.note).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary).fixedSize(
        horizontal: false, vertical: true)
      HStack(spacing: 8) {
        if edge.opensDisplaySettings {
          Button("Open Displays Settings", action: openSettings).buttonStyle(CardButtonStyle(primary: true))
        }
        Button(action: close) {
          HStack(spacing: 5) {
            Text("Close")
            KeyCap(keys: "esc")
          }
        }.buttonStyle(CardButtonStyle(primary: !edge.opensDisplaySettings))
      }
    }
    .foregroundStyle(Palette.paper)
    .padding(16)
    .frame(width: Self.width, alignment: .leading)
    .fitCard()
  }
}

/// A card's button: 28 pt high, corners 10; amber with ink text when primary.
struct CardButtonStyle: ButtonStyle {
  var primary = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: Token.Size.control, weight: .semibold))
      .foregroundStyle(primary ? Palette.ink : Palette.paper)
      .padding(.horizontal, 12).frame(height: 28)
      .background(
        RoundedRectangle(cornerRadius: Token.Radius.control, style: .continuous).fill(
          primary ? Palette.gold : Token.controlFill)
      )
      .opacity(configuration.isPressed ? 0.7 : 1)
  }
}

/// A tag: amber at 25% with text #f7c78a.
struct TagPill: View {
  let text: String
  var body: some View {
    Text(text).font(.system(size: Token.Size.body, weight: .semibold)).foregroundStyle(Palette.tagText)
      .padding(.horizontal, 8).padding(.vertical, 2)
      .background(Capsule().fill(Token.noticeFill))
  }
}

/// What the toast says after a save.
struct SavedToast: Equatable {
  var model: String
  var width: Int
  /// A notch's depth, or a hole's height.
  var depth: Int
  /// Whether a hole was saved, to its own file apart from the seed.
  var hole = false

  var title: String { hole ? "Hole fit saved" : "Seed saved" }
  var tag: String { hole ? "Hole" : "Seed" }
  var detail: String { "\(model) · hand fit\(hole ? ", hole" : "") · \(width) × \(depth) px" }
  var note: String { hole ? Self.holeNote : Self.note }
  static let note =
    "Below measured and not shown as the outline. A Notched Measure session started from it measures the edge and reports its error."
  static let holeNote =
    "Saved beside the seeds as its own file, never as the display's seed. Notched Measure does not read it."
}

/// A toast: a card at the bottom right of the display, a tag, the detail, a note, and two actions.
struct ToastCard: View {
  let toast: SavedToast
  var openMeasure: () -> Void = {}
  var showInFinder: () -> Void = {}
  var close: () -> Void = {}
  static let width = 448.0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 6) {
        Text(toast.title).font(.system(size: Token.Size.title, weight: .semibold)).padding(.trailing, 24)
        HStack(spacing: 8) {
          TagPill(text: toast.tag)
          Text(toast.detail).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary).monospacedDigit()
        }
      }
      Text(toast.note).font(.system(size: Token.Size.body)).foregroundStyle(Palette.secondary)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        if !toast.hole {
          Button("Open in Notched Measure", action: openMeasure).buttonStyle(CardButtonStyle(primary: true))
        }
        Button("Show in Finder", action: showInFinder).buttonStyle(CardButtonStyle(primary: toast.hole))
      }
    }
    .foregroundStyle(Palette.paper)
    .padding(16)
    .frame(width: Self.width, alignment: .leading)
    .fitCard()
    .overlay(alignment: .topTrailing) {
      Button(action: close) {
        Image(systemName: "xmark").font(.system(size: Token.Size.tag, weight: .bold)).foregroundStyle(Palette.secondary)
          .frame(width: 20, height: 20).background(Circle().fill(Token.controlFill))
      }
      .buttonStyle(.plain).padding(10).accessibilityLabel("Close")
    }
  }
}
