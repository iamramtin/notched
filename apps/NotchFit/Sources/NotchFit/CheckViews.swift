// The edge check's words, in SwiftUI: a card in the middle of the black screen, and a label by each corner the profile
// does not measure. The line itself is the window's picture; nothing here covers it.
import NotchFitCore
import NotchedCore
import SwiftUI

/// The mark of a segment in the summary.
private func symbol(_ entry: VisualCheckEntry) -> String {
  switch entry.result {
  case .fits: "fits"
  case .doesNotFit: entry.misfit.map { "does not fit: \($0.rawValue)" } ?? "does not fit"
  case .notChecked: "not checked"
  }
}

struct CheckCard: View {
  @ObservedObject var model: CheckModel
  static let width = 520.0

  var body: some View {
    let marking = model.marking
    VStack(alignment: .leading, spacing: 10) {
      Text("EDGE CHECK").font(.system(size: 9, weight: .semibold)).tracking(0.8).foregroundStyle(Palette.gold)
      Text(model.header).font(.system(size: 11, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
      Text(model.displayLine).font(.system(size: 11)).foregroundStyle(Palette.secondary)
      styleLine
      Divider().overlay(Palette.hairline)
      if let result = model.result {
        resultView(result)
      } else {
        phaseView(marking)
      }
      if marking.confirmingCancel && model.result == nil {
        notice("Close without saving? esc again closes · any other key resumes")
      }
    }
    .foregroundStyle(Color.white)
    .padding(16)
    .frame(width: Self.width, alignment: .leading)
    .fitCard()
  }

  private var styleLine: some View {
    let judging = model.style.forJudging
    return Text(edgeCheckStyleLabel(model.style))
      .font(.system(size: 11.5, weight: judging ? .regular : .semibold))
      .foregroundStyle(judging ? Palette.secondary : Palette.ring)
      .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private func phaseView(_ marking: CheckMarking) -> some View {
    switch marking.phase {
    case .looking:
      if model.style.forJudging {
        Text("Look at the line, all the way round.").font(.system(size: 13, weight: .semibold))
        bullets([
          "One continuous line, with no break.", "No unlit pixels between the line and the housing.",
          "No second line with a dark row between it and the first.", "No step where the cut-out meets the top edge.",
        ])
        if !model.labels.isEmpty {
          Text("A dashed corner is not measured by this profile and is not judged.").font(.system(size: 11))
            .foregroundStyle(Palette.secondary)
        }
        keys([("⏎", "mark each segment"), ("esc", "close")])
      } else {
        Text("Nothing is marked on a glow line.").font(.system(size: 13, weight: .semibold))
        keys([("⏎", "close"), ("esc", "close")])
      }
    case .marking:
      let segment = marking.current
      Text("Segment \(marking.index + 1) of \(marking.segments.count): \(segment?.spoken ?? "")")
        .font(.system(size: 13, weight: .semibold))
      Text("The part of the line in gold. Does it fit the housing?").font(.system(size: 11.5))
        .foregroundStyle(Palette.secondary)
      keys([("F", "fits"), ("N", "does not fit"), ("space", "skip"), ("⌫", "back"), ("esc", "close")])
    case .misfit:
      Text("\(marking.current?.spoken ?? "") does not fit. How?").font(.system(size: 13, weight: .semibold))
      VStack(alignment: .leading, spacing: 4) {
        misfit("G", .gap)
        misfit("H", .hidden)
        misfit("D", .doubled)
        misfit("S", .step)
      }
      keys([("⏎", "no misfit named"), ("⌫", "back"), ("esc", "close")])
    case .summary:
      Text("Marks").font(.system(size: 13, weight: .semibold))
      VStack(alignment: .leading, spacing: 3) {
        ForEach(Array(marking.entries.enumerated()), id: \.offset) { _, entry in
          HStack(alignment: .firstTextBaseline) {
            Text(entry.segment.spoken).font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
              .frame(width: 150, alignment: .leading)
            Text(symbol(entry)).font(.system(size: 12, weight: .semibold))
          }
        }
      }
      Text("Saves to \(model.checksPath). A record is an opinion: it never changes the profile.")
        .font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
      keys([("⏎", "save record"), ("⌫", "back"), ("esc", "close")])
    }
  }

  @ViewBuilder private func resultView(_ result: CheckResult) -> some View {
    switch result {
    case .saved(let path):
      Text("Record saved").font(.system(size: 13, weight: .semibold))
      Text(path).font(.system(size: 11, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
      Text("The profile is unchanged. ⏎ or esc closes.").font(.system(size: 11)).foregroundStyle(Palette.secondary)
    case .failed(let reason):
      Text("Not saved").font(.system(size: 13, weight: .semibold))
      Text(reason).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
      Text("Nothing was written. ⏎ or esc closes.").font(.system(size: 11)).foregroundStyle(Palette.secondary)
    }
  }

  private func misfit(_ key: String, _ misfit: VisualCheckMisfit) -> some View {
    HStack(spacing: 8) {
      KeyCap(keys: key)
      Text("\(misfit.rawValue): \(misfit.seen)").font(.system(size: 11.5))
    }
  }

  private func bullets(_ lines: [String]) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(lines, id: \.self) { Text("· \($0)").font(.system(size: 11.5)).foregroundStyle(Palette.secondary) }
    }
  }

  private func keys(_ hints: [(String, String)]) -> some View {
    FlowKeys(keys: hints.map { KeyHint(keys: $0.0, action: $0.1) })
  }

  private func notice(_ text: String) -> some View {
    Text(text).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.ring)
      .fixedSize(horizontal: false, vertical: true)
      .padding(8).frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 8).fill(Palette.gold.opacity(0.16)))
  }
}

/// A label by one corner the profile does not measure.
struct CornerLabel: View {
  let label: UnmeasuredCornerLabel
  static let width = 190.0

  var body: some View {
    Text(label.text).font(.system(size: 10.5)).foregroundStyle(Color(white: 0.7))
      .multilineTextAlignment(
        label.corner == .topLeft || label.corner == .bottomLeft ? .leading : .trailing
      )
      .frame(width: Self.width)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// Everything in the window apart from the line: the card in the middle, and a label by each unmeasured corner.
struct CheckRootView: View {
  @ObservedObject var model: CheckModel
  /// How far a label stands in from the screen's edges, points: clear of the dashes.
  static let inset = 48.0

  var body: some View {
    ZStack {
      Color.clear
      CheckCard(model: model)
      ForEach(model.labels, id: \.corner) { label in
        CornerLabel(label: label)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Self.alignment(of: label.corner))
          .padding(Self.inset)
      }
    }
  }

  static func alignment(of corner: PanelCornerName) -> SwiftUI.Alignment {
    switch corner {
    case .topLeft: .topLeading
    case .topRight: .topTrailing
    case .bottomRight: .bottomTrailing
    case .bottomLeft: .bottomLeading
    }
  }
}
