// The HUD and the Review card, in SwiftUI. Always dark, with a hairline border and a soft shadow, so they read the
// same over a light or a dark menu bar and wallpaper.
import NotchFitCore
import NotchedCore
import SwiftUI

enum Palette {
  /// Gold, #e8962e.
  static let gold = Color(.sRGB, red: 0xe8 / 255, green: 0x96 / 255, blue: 0x2e / 255)
  /// The dots' colour, #f6c27a.
  static let ring = Color(.sRGB, red: 0xf6 / 255, green: 0xc2 / 255, blue: 0x7a / 255)
  static let card = Color(.sRGB, red: 0.08, green: 0.08, blue: 0.09, opacity: 0.96)
  static let hairline = Color.white.opacity(0.14)
  static let secondary = Color.white.opacity(0.62)
  static let slack = Color(.sRGB, red: 0x55 / 255, green: 0x55 / 255, blue: 0x5c / 255)
}

/// The dark card every fitting screen sits on.
struct CardBackground: ViewModifier {
  func body(content: Content) -> some View {
    content
      .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
      .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
      .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
      .environment(\.colorScheme, .dark)
  }
}

extension View {
  func fitCard() -> some View { modifier(CardBackground()) }
}

struct StageStrip: View {
  let stages: [StageStep]
  var body: some View {
    HStack(spacing: 6) {
      ForEach(stages, id: \.number) { s in
        HStack(spacing: 5) {
          ZStack {
            Circle().fill(s.state == .current ? Palette.gold : Color.white.opacity(s.state == .done ? 0.28 : 0.1))
            if s.state == .done {
              Image(systemName: "checkmark").font(.system(size: 7, weight: .bold)).foregroundStyle(.white)
            } else {
              Text("\(s.number)").font(.system(size: 9, weight: .bold))
                .foregroundStyle(s.state == .current ? Color.black : Palette.secondary)
            }
          }
          .frame(width: 16, height: 16)
          Text(s.title).font(.system(size: 11, weight: s.state == .current ? .semibold : .regular))
            .foregroundStyle(s.state == .current ? Color.white : Palette.secondary).lineLimit(1)
        }
        if s.number < stages.count { Spacer(minLength: 2) }
      }
    }
  }
}

struct KeyCap: View {
  let keys: String
  var body: some View {
    Text(keys).font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(Color.white)
      .padding(.horizontal, 5).padding(.vertical, 1.5)
      .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.14)))
  }
}

struct HUDCard: View {
  let hud: HUDContent
  static let width = 420.0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      StageStrip(stages: hud.stages)
      Divider().overlay(Palette.hairline)
      VStack(alignment: .leading, spacing: 3) {
        Text("TARGET").font(.system(size: 9, weight: .semibold)).tracking(0.8).foregroundStyle(Palette.secondary)
        HStack(alignment: .firstTextBaseline) {
          Text(hud.target).font(.system(size: 13, weight: .semibold))
          Spacer()
          Text(hud.value).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
            .foregroundStyle(Palette.gold)
        }
        Text(hud.detail).font(.system(size: 11)).foregroundStyle(Palette.secondary).monospacedDigit()
          .fixedSize(horizontal: false, vertical: true)
      }
      HStack(spacing: 6) {
        ForEach(Array(hud.chips.enumerated()), id: \.offset) { _, chip in
          Text(chip.title).font(.system(size: 11, weight: chip.selected ? .semibold : .regular)).lineLimit(1)
            .foregroundStyle(chip.selected ? Color.black : Palette.secondary)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Capsule().fill(chip.selected ? Palette.ring : Color.white.opacity(0.1)))
        }
        Spacer()
        Text(hud.step).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white).monospacedDigit()
      }
      Text(hud.pointerHint).font(.system(size: 11)).foregroundStyle(Palette.secondary)
        .fixedSize(horizontal: false, vertical: true)
      FlowKeys(keys: hud.keys)
      if let notice = hud.notice {
        Text(notice).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.ring)
          .fixedSize(horizontal: false, vertical: true)
          .padding(8).frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 8).fill(Palette.gold.opacity(0.16)))
      }
      Text(hud.caption).font(.system(size: 10.5)).foregroundStyle(Palette.secondary)
    }
    .foregroundStyle(Color.white)
    .padding(14)
    .frame(width: Self.width, alignment: .leading)
    .fitCard()
  }
}

/// The key hints in rows that wrap.
struct FlowKeys: View {
  let keys: [KeyHint]
  var body: some View {
    let columns = [GridItem(.adaptive(minimum: 110), spacing: 8, alignment: .leading)]
    LazyVGrid(columns: columns, alignment: .leading, spacing: 5) {
      ForEach(Array(keys.enumerated()), id: \.offset) { _, k in
        HStack(spacing: 5) {
          KeyCap(keys: k.keys)
          Text(k.action).font(.system(size: 11)).foregroundStyle(Palette.secondary)
        }
      }
    }
  }
}

/// The whole outline at 2.5 times its size on the screen: the housing's silhouette in grey, the dots, and the centre
/// line it mirrors about.
struct OutlinePreview: View {
  let fit: HandFit
  /// Points per panel pixel: 2.5 times a panel pixel's 0.5 pt.
  static let pointsPerPixel = 1.25
  /// The most the picture may be wide, in points; a wider notch is drawn smaller to fit.
  static let maximumWidth = 480.0

  var body: some View {
    let pad = 6.0
    let shape = fit.shape
    let reach = fit.halfWidth + fit.shoulder
    let k = min(Self.pointsPerPixel, Self.maximumWidth / (2 * reach))
    let size = CGSize(width: 2 * reach * k + 2 * pad, height: fit.depth * k + 2 * pad)
    Canvas { context, _ in
      func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x - fit.centre + reach) * k + pad, y: y * k + pad) }
      var path = Path()
      for (i, v) in shape.contour(step: 0.5).enumerated() {
        let pt = p(v.x, v.y)
        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
      }
      path.closeSubpath()
      context.fill(path, with: .color(Palette.slack))
      for d in fit.dots {
        let origin = p(Double(d.column), Double(d.row))
        context.fill(Path(CGRect(origin: origin, size: CGSize(width: k, height: k))), with: .color(Palette.ring))
      }
      var centre = Path()
      centre.move(to: p(fit.centre, -4))
      centre.addLine(to: p(fit.centre, fit.depth + 6))
      context.stroke(
        centre, with: .color(Palette.gold.opacity(0.8)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
    }
    .frame(width: size.width, height: size.height)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color.black))
  }
}

/// A hole at 2.5 times its size: the housing's silhouette in grey and the dots.
struct HolePreview: View {
  let hole: HoleFit
  static let pointsPerPixel = 1.25
  static let maximumWidth = 480.0

  var body: some View {
    let pad = 6.0
    let k = min(Self.pointsPerPixel, Self.maximumWidth / hole.width)
    let size = CGSize(width: hole.width * k + 2 * pad, height: hole.height * k + 2 * pad)
    Canvas { context, _ in
      func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x - hole.left) * k + pad, y: (y - hole.top) * k + pad) }
      var path = Path()
      for (i, v) in hole.outline(step: 0.5).enumerated() {
        let pt = p(v.x, v.y)
        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
      }
      path.closeSubpath()
      context.fill(path, with: .color(Palette.slack))
      for d in hole.dots {
        let origin = p(Double(d.column), Double(d.row))
        context.fill(Path(CGRect(origin: origin, size: CGSize(width: k, height: k))), with: .color(Palette.ring))
      }
    }
    .frame(width: size.width, height: size.height)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color.black))
  }
}

struct ReviewCard: View {
  let session: FitSession
  let context: ReviewContext
  static let width = 520.0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      StageStrip(stages: session.hud.stages)
      Divider().overlay(Palette.hairline)
      HStack {
        Text("Review outline").font(.system(size: 14, weight: .semibold))
        Spacer()
        Text(session.kind == .hole ? "Hole file · Hand fit" : "Seed · Hand fit").font(
          .system(size: 11, weight: .semibold)
        ).foregroundStyle(Palette.ring)
      }
      Text(context.display).font(.system(size: 11)).foregroundStyle(Palette.secondary)
      HStack {
        Spacer()
        if session.kind == .hole { HolePreview(hole: session.hole) } else { OutlinePreview(fit: session.fit) }
        Spacer()
      }
      VStack(spacing: 5) {
        ForEach(Array(session.reviewRows.enumerated()), id: \.offset) { _, row in
          HStack(alignment: .firstTextBaseline) {
            Text(row.label).font(.system(size: 11.5)).foregroundStyle(Palette.secondary).frame(
              width: 96, alignment: .leading)
            Text(row.value).font(.system(size: 12.5, weight: .semibold)).monospacedDigit().frame(
              width: 84, alignment: .leading)
            Text(row.detail).font(.system(size: 11)).foregroundStyle(Palette.secondary)
              .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
          }
        }
      }
      VStack(alignment: .leading, spacing: 3) {
        Text("Saves to").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.secondary)
        Text(session.kind == .hole ? context.holePath : context.seedPath).font(.system(size: 11, design: .monospaced))
          .fixedSize(horizontal: false, vertical: true)
        if session.kind == .hole {
          if session.replacesHoleFile {
            Text("A hole file already there is copied to \(context.holePreviousName) first, after a second ⏎.")
              .font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
          }
        } else if session.replacesSeed {
          Text("A seed already there is copied to \(context.previousName) first, after a second ⏎.")
            .font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      Text(session.reviewStatusLine).font(.system(size: 11)).foregroundStyle(Palette.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if let notice = session.hud.notice {
        Text(notice).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.ring)
          .fixedSize(horizontal: false, vertical: true)
          .padding(8).frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 8).fill(Palette.gold.opacity(0.16)))
      }
      FlowKeys(
        keys: (session.kind == .hole
          ? []
          : [KeyHint(keys: "D", action: "Detail")]) + [
            KeyHint(keys: "⌫", action: "Back"), KeyHint(keys: "esc", action: "Cancel"),
            KeyHint(
              keys: "⏎",
              action: session.kind == .hole
                ? (session.confirmingReplace ? "Replace hole file" : "Save hole file")
                : (session.confirmingReplace ? "Replace seed" : "Save seed")),
          ])
    }
    .foregroundStyle(Color.white)
    .padding(14)
    .frame(width: Self.width, alignment: .leading)
    .fitCard()
  }
}

/// Everything in the window apart from the picture: the HUD or the Review card, placed under the apron.
struct FitRootView: View {
  @ObservedObject var model: FitModel
  let layout: FitLayout

  var body: some View {
    let session = model.session
    ZStack(alignment: .top) {
      Color.clear
      Group {
        if session.stage == .review {
          ReviewCard(session: session, context: model.review)
        } else {
          HUDCard(hud: session.hud)
        }
      }
      .opacity(model.arrowHeld ? 0.4 : 1)
      .animation(.easeOut(duration: 0.12), value: model.arrowHeld)
      .padding(.top, layout.hudTop(bottom: session.shapeBottom))
    }
    .frame(width: FitLayout.width, height: FitLayout.height, alignment: .top)
  }
}
