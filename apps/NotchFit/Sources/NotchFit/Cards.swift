// The cards that are not the fit: why it cannot run, and the toast after a save.
import AppKit
import NotchedCore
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

extension EdgeCase {
  /// The check on a Mac with no active built-in display.
  static let checkNoBuiltInDisplay = EdgeCase(
    title: "No built-in display", tag: "Lid closed",
    body:
      "The built-in display is not active, so there is no screen to check. Open the lid and run the check again. An external display is never checked.",
    note: "A closed lid counts as no built-in display. The check closes on ⏎ or esc.", opensDisplaySettings: false)

  /// The check on a display no profile matches.
  static func checkNoProfile(_ key: ProfileKey) -> EdgeCase {
    EdgeCase(
      title: "No profile for this display", tag: "None to check",
      body:
        "No profile matches \(key.modelIdentifier), panel \(key.panelWidth)×\(key.panelHeight), among the published profiles and the seeds folder, so there is no outline to draw over the screen.",
      note:
        "Nothing is drawn as a profile. Fit one first: NotchFit without --check saves a seed, and its corner stage adds the panel's corners. --profile names a file or an id, and --profiles a folder.",
      opensDisplaySettings: false)
  }

  /// The check at a scaled mode: `message` names the mode, from `edgeLineModeProblem`.
  static func checkScaled(_ message: String) -> EdgeCase {
    EdgeCase(
      title: "Switch to the default size", tag: "Scaled display mode",
      body: message.prefix(1).uppercased() + message.dropFirst() + ".",
      note:
        "A one-pixel line across two panel pixels cannot be judged, so the check is refused, not drawn with a caveat. Only the default size puts each framebuffer pixel on one panel pixel.",
      opensDisplaySettings: true)
  }

  /// The check on a Mac whose OS build cannot be read: a record names the build, so nothing is drawn.
  static let checkNoOSBuild = EdgeCase(
    title: "The OS build cannot be read", tag: "Not started",
    body:
      "A check record names the macOS build it was made on, and this Mac's build cannot be read, so no record could be written. Nothing is drawn.",
    note: "Nothing was drawn or written. The check closes on ⏎ or esc.", opensDisplaySettings: false)

  /// The check could not start: a bad option, or a profile that cannot be read.
  static func checkProblem(_ message: String) -> EdgeCase {
    EdgeCase(
      title: "The check cannot start", tag: "Not started", body: message,
      note: "Nothing was drawn or written. The check closes on ⏎ or esc.", opensDisplaySettings: false)
  }
}

struct EdgeCaseCard: View {
  let edge: EdgeCase
  var openSettings: () -> Void = {}
  var close: () -> Void = {}
  static let width = 400.0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(edge.tag.uppercased()).font(.system(size: 9, weight: .semibold)).tracking(0.8)
        .foregroundStyle(Palette.gold)
      Text(edge.title).font(.system(size: 15, weight: .semibold))
      Text(edge.body).font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(
        horizontal: false, vertical: true)
      Text(edge.note).font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(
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
    .foregroundStyle(Color.white)
    .padding(16)
    .frame(width: Self.width, alignment: .leading)
    .fitCard()
  }
}

struct CardButtonStyle: ButtonStyle {
  var primary = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 12, weight: .semibold))
      .foregroundStyle(primary ? Color.black : Color.white)
      .padding(.horizontal, 10).padding(.vertical, 5)
      .background(Capsule().fill(primary ? Palette.ring : Color.white.opacity(0.14)))
      .opacity(configuration.isPressed ? 0.7 : 1)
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
  static let width = 300.0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 3) {
        Text(toast.title).font(.system(size: 12.5, weight: .semibold)).padding(.trailing, 18)
        HStack(spacing: 6) {
          Text(toast.tag).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(
            Color(red: 0.70, green: 0.43, blue: 0.07)
          )
          .padding(.horizontal, 6).padding(.vertical, 1)
          .background(Capsule().fill(Palette.gold.opacity(0.18)))
          Text(toast.detail).font(.system(size: 11.5)).foregroundStyle(.secondary).monospacedDigit()
        }
      }
      Text(toast.note).font(.system(size: 11.5)).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 6) {
        if !toast.hole {
          Button("Open in Notched Measure", action: openMeasure).buttonStyle(ToastButtonStyle(primary: true))
        }
        Button("Show in Finder", action: showInFinder).buttonStyle(ToastButtonStyle(primary: toast.hole))
      }
    }
    .padding(EdgeInsets(top: 12, leading: 12, bottom: 14, trailing: 12))
    .frame(width: Self.width, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
    .overlay(
      RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.gray.opacity(0.25), lineWidth: 0.5)
    )
    .overlay(alignment: .topTrailing) {
      Button(action: close) {
        Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
          .frame(width: 18, height: 18).background(Circle().fill(Color.gray.opacity(0.18)))
      }
      .buttonStyle(.plain).padding(6).accessibilityLabel("Close")
    }
    .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
  }
}

struct ToastButtonStyle: ButtonStyle {
  var primary: Bool
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 11.5, weight: .medium))
      .foregroundStyle(primary ? Color.black : Color.primary)
      .padding(.horizontal, 9).padding(.vertical, 4)
      .background(Capsule().fill(primary ? Palette.gold : Color.gray.opacity(0.2)))
      .opacity(configuration.isPressed ? 0.7 : 1)
  }
}
