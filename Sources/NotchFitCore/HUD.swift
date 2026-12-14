// What the HUD says: every string, from the session, so the window only lays it out.
import Foundation
import NotchedCore

/// One step in the stage strip.
public struct StageStep: Equatable, Sendable {
  public enum State: Equatable, Sendable { case done, current, upcoming }
  public var number: Int
  public var title: String
  public var state: State

  public init(number: Int, title: String, state: State) {
    self.number = number
    self.title = title
    self.state = state
  }
}

/// A key and what it does.
public struct KeyHint: Equatable, Sendable {
  public var keys: String
  public var action: String

  public init(keys: String, action: String) {
    self.keys = keys
    self.action = action
  }
}

/// A value shown beside the target: the other one in the stage, or the corner mode.
public struct HUDChip: Equatable, Sendable {
  public var title: String
  public var selected: Bool

  public init(title: String, selected: Bool) {
    self.title = title
    self.selected = selected
  }
}

/// The HUD of a fitting stage.
public struct HUDContent: Equatable, Sendable {
  public var stages: [StageStep]
  /// What the next key moves, such as "Width, both sides".
  public var target: String
  /// The target's value in panel px, such as "370 px".
  public var value: String
  public var detail: String
  public var chips: [HUDChip]
  /// How far one key press moves it.
  public var step: String
  public var pointerHint: String
  public var keys: [KeyHint]
  /// One sentence saying what a correct fit looks like in this stage.
  public var goal: String
  /// One line per misfit, saying which key fixes it. Empty on Review, which fits nothing.
  public var misfits: [String]
  /// What a hand fit is worth: set on the Review stage, where saving happens, and empty elsewhere.
  public var caption: String
  /// A question the user must answer with a key, or nil.
  public var notice: String?
}

/// The caption the Review stage carries.
public let trustCaption = "hand fit, saves as a seed, below measured"

private func px(_ v: Double) -> String { "\(Int(v)) px" }

private func squareness(_ e: Double) -> String { String(format: "%.1f", e) }

extension FitSession {
  public var hud: HUDContent {
    let sequence = Stage.sequence(for: kind)
    let position = sequence.firstIndex(of: stage) ?? 0
    let stages = sequence.enumerated().map { index, s in
      StageStep(
        number: index + 1, title: s.title,
        state: index < position ? .done : (index == position ? .current : .upcoming))
    }
    var content = HUDContent(
      stages: stages, target: "", value: "", detail: "", chips: [], step: "1 px", pointerHint: "", keys: [],
      goal: "", misfits: [], caption: stage == .review ? trustCaption : "", notice: nil)
    if kind == .hole { return holeHUD(content) }
    let f = fit
    let apart = f.sides == .apart
    let own = f.values(of: side)
    let sideName = side == .left ? "left side" : "right side"
    switch stage {
    case .box:
      content.keys = [
        KeyHint(keys: "← →", action: apart ? "edge left / right" : "narrow / widen"),
        KeyHint(keys: "↑ ↓", action: "shallower / deeper"),
        KeyHint(keys: "⇧", action: "4 px"), KeyHint(keys: "⏎", action: "lock"), KeyHint(keys: "⌫", action: "reset"),
        KeyHint(keys: "B", action: "blink"), KeyHint(keys: "esc", action: "cancel"),
      ]
      content.goal = "Goal: every orange mark visible and touching the black notch."
      let out = side == .left ? "←" : "→"
      let `in` = side == .left ? "→" : "←"
      content.misfits =
        (apart
          ? [
            "A mark disappears at the \(sideName)'s edge: move it out (\(out)).",
            "A gap between mark and black at the \(sideName)'s edge: move it in (\(`in`)).",
          ]
          : [
            "A mark disappears: widen (→).",
            "A gap between mark and black: narrow (←).",
          ])
        + [
          "A mark under the notch disappears: deeper (↓).",
          "A gap under the black: shallower (↑).",
        ]
      if target == .depth {
        content.target = "Depth"
        content.value = px(f.depth)
        content.detail = "reported \(px(reported.maxY)) · width \(px(f.width))"
        content.pointerHint = "Pointer near the bottom · drag sets the depth, keys refine"
        content.chips = [
          HUDChip(title: "Width \(px(f.width))", selected: false), HUDChip(title: "Depth", selected: true),
        ]
      } else if apart {
        content.target = "Width, \(sideName)"
        content.value = px(f.width)
        content.detail =
          "edges \(Int(f.left)) and \(Int(f.right)) · the \(sideName)'s edge moves · started at \(px(start.width)), \(Int(start.left)) to \(Int(start.right))"
        content.pointerHint = "Pointer near a side · drag sets that side's edge, keys refine"
        content.chips = [
          HUDChip(title: "Width", selected: true), HUDChip(title: "Depth \(px(f.depth))", selected: false),
        ]
      } else {
        content.target = "Width, both sides"
        content.value = px(f.width)
        content.detail =
          f.width == start.width && f.left == start.left && !seedUnread
          ? "start: \(startedFromSeed ? "the saved seed" : "reported width, recentred") · edges \(Int(f.left)) and \(Int(f.right))"
          : "edges \(Int(f.left)) and \(Int(f.right)) · started at \(px(start.width)), \(Int(start.left)) to \(Int(start.right))"
        content.step = "1 px a side"
        content.pointerHint = "Pointer near a side · drag sets the width, keys refine"
        content.chips = [
          HUDChip(title: "Width", selected: true), HUDChip(title: "Depth \(px(f.depth))", selected: false),
        ]
      }
    case .corners:
      content.keys = [
        KeyHint(keys: "← →", action: f.circular ? "smaller / larger" : "narrower / wider"),
        KeyHint(keys: "↑ ↓", action: f.circular ? "smaller / larger" : "shorter / taller"),
        KeyHint(keys: "E", action: f.circular ? "elliptical" : "circular"), KeyHint(keys: "⇧", action: "4 px"),
        KeyHint(keys: "⏎", action: "lock"), KeyHint(keys: "⌫", action: "back"), KeyHint(keys: "B", action: "blink"),
        KeyHint(keys: "esc", action: "cancel"),
      ]
      content.goal = "Goal: every orange mark visible and touching the black round each lower corner."
      content.misfits =
        f.circular
        ? [
          "A mark disappears in the corner: smaller radius (← or ↑).",
          "A gap between mark and black in the corner: larger radius (→ or ↓).",
        ]
        : [
          "A mark disappears in the corner: narrower (←) or shorter (↑).",
          "A gap between mark and black in the corner: wider (→) or taller (↓).",
        ]
      content.target = apart ? "Lower corner, \(sideName)" : "Lower corners, both"
      content.value = "\(Int(own.cornerX)) × \(Int(own.cornerY)) px"
      content.detail = f.circular ? "circular · radius x and y linked" : "elliptical · radius x and y apart"
      content.pointerHint = "Pointer inside a lower corner · drag sets the radius, keys refine"
      content.chips = [
        HUDChip(title: "Circular", selected: f.circular), HUDChip(title: "Elliptical", selected: !f.circular),
      ]
    case .shoulders:
      content.keys = [
        KeyHint(keys: "← →", action: "smaller / larger"), KeyHint(keys: "⇧", action: "4 px"),
        KeyHint(keys: "⏎", action: "lock"), KeyHint(keys: "⌫", action: "back"), KeyHint(keys: "B", action: "blink"),
        KeyHint(keys: "esc", action: "cancel"),
      ]
      content.goal = "Goal: every orange mark visible and touching the black where the notch meets the top edge."
      content.misfits = [
        "A mark disappears near the top: larger radius (→).",
        "A gap between mark and black near the top: smaller radius (←).",
      ]
      content.target = apart ? "Shoulder, \(sideName)" : "Shoulders, both"
      content.value = px(own.shoulder)
      content.detail =
        own.shoulder == 0
        ? "minimum, 0 px · the side runs straight to the top edge"
        : "quarter-round · minimum 0 px, maximum \(px(f.maximumShoulder(of: side)))"
      content.pointerHint = "Pointer beside the top of a side · drag sets the radius, keys refine"
      content.chips = [HUDChip(title: "Quarter-round", selected: true)]
    case .review:
      content.target = "Review"
      content.goal = "Goal: the values match the fit you saw; then save."
      content.keys = [
        KeyHint(keys: "⏎", action: "save"), KeyHint(keys: "D", action: "detail"), KeyHint(keys: "⌫", action: "back"),
        KeyHint(keys: "esc", action: "cancel"),
      ]
    case .place, .size:
      break
    case .detail:
      content.target = "Corner squareness, both"
      content.value = squareness(f.exponent)
      content.detail =
        f.exponent == HandFit.roundExponent ? "round, as a circle or ellipse" : "squarer corners, the same radii"
      content.goal = "Goal: every orange mark visible and touching the black round each corner, between the radii."
      content.misfits = [
        "A mark disappears at the corner's diagonal: squarer (→).",
        "A gap between mark and black at the corner's diagonal: rounder (←).",
      ]
      content.step = "0.1"
      content.pointerHint = "Keys only · makes the corners meet the sides and the bottom more squarely"
      content.chips = [HUDChip(title: "Squareness", selected: true)]
      content.keys = [
        KeyHint(keys: "← →", action: "rounder / squarer"), KeyHint(keys: "⇧", action: "0.5"),
        KeyHint(keys: "⏎", action: "review"),
        KeyHint(keys: "⌫", action: "review"), KeyHint(keys: "B", action: "blink"),
        KeyHint(keys: "esc", action: "cancel"),
      ]
    }
    if stage == .box {
      content.keys.append(KeyHint(keys: "H", action: "hole"))
      if seedUnread {
        content.detail += " · the saved seed has its sides apart and could not be rebuilt: this start is mirrored"
      }
    }
    if [.box, .corners, .shoulders].contains(stage) {
      if apart {
        content.keys += [KeyHint(keys: "S", action: "mirror"), KeyHint(keys: "⇥", action: "other side")]
        content.chips += [
          HUDChip(title: "Left side", selected: side == .left), HUDChip(title: "Right side", selected: side == .right),
        ]
      } else {
        content.keys.append(KeyHint(keys: "S", action: "sides apart"))
      }
    }
    if confirmingCancel {
      content.notice = "Close without saving? esc again closes · any other key resumes"
    } else if confirmingReplace {
      content.notice =
        "A seed for this display is saved. ⏎ again replaces it; the old one is kept as the previous seed."
    }
    return content
  }
}

extension FitSession {
  /// The HUD while a hole is fitted: Place, Size, and Review.
  fileprivate func holeHUD(_ base: HUDContent) -> HUDContent {
    var content = base
    let h = hole
    let r = min(h.width, h.height) / 2
    let shape =
      h.width == h.height
      ? "circle, radius \(px(r))" : "stadium, radius \(px(r)), straight \(px(abs(h.width - h.height)))"
    switch stage {
    case .place:
      content.target = "Position"
      content.value = "x \(Int(h.left)) · y \(Int(h.top))"
      content.detail = "box x \(Int(h.left)) to \(Int(h.right)) · y \(Int(h.top)) to \(Int(h.bottom)) · \(shape)"
      content.pointerHint = "Pointer on or near the hole · drag moves it, keys refine"
      content.chips = [
        HUDChip(title: "Place", selected: true),
        HUDChip(title: "Size \(Int(h.width)) × \(Int(h.height))", selected: false),
      ]
      content.goal = "Goal: every orange mark visible and touching the black hole."
      content.misfits = [
        "Marks disappear on one side and a gap opens on the other: move towards the side that disappears (← → ↑ ↓).",
        "Marks disappear all round or a gap all round: go to Size (⏎).",
      ]
      content.keys = [
        KeyHint(keys: "← → ↑ ↓", action: "move left / right / up / down"), KeyHint(keys: "⇧", action: "4 px"),
        KeyHint(keys: "⏎", action: "lock"),
        KeyHint(keys: "⌫", action: "reset"), KeyHint(keys: "H", action: "notch"), KeyHint(keys: "B", action: "blink"),
        KeyHint(keys: "esc", action: "cancel"),
      ]
    case .size:
      let height = holeTarget == .edge(.bottom)
      content.target = height ? "Height" : "Width"
      content.value = "\(Int(h.width)) × \(Int(h.height)) px"
      content.detail = shape
      content.pointerHint = "Pointer near an edge · drag sets that edge, keys refine"
      content.goal = "Goal: every orange mark visible and touching the black hole, all round."
      content.misfits = [
        "A mark disappears: widen (→) or heighten (↓).",
        "A gap between mark and black: narrow (←) or shorten (↑).",
      ]
      content.chips = [
        HUDChip(title: "Circle", selected: h.circle), HUDChip(title: "Stadium", selected: !h.circle),
      ]
      content.keys = [
        KeyHint(keys: "← →", action: "narrow / widen"), KeyHint(keys: "↑ ↓", action: "shorten / heighten"),
        KeyHint(keys: "E", action: h.circle ? "stadium" : "circle"), KeyHint(keys: "⇧", action: "4 px"),
        KeyHint(keys: "⏎", action: "lock"), KeyHint(keys: "⌫", action: "back"), KeyHint(keys: "B", action: "blink"),
        KeyHint(keys: "esc", action: "cancel"),
      ]
    default:
      content.target = "Review"
      content.goal = "Goal: the values match the fit you saw; then save."
      content.keys = [
        KeyHint(keys: "⏎", action: "save"), KeyHint(keys: "⌫", action: "back"), KeyHint(keys: "esc", action: "cancel"),
      ]
    }
    if confirmingCancel {
      content.notice = "Close without saving? esc again closes · any other key resumes"
    } else if confirmingReplace {
      content.notice =
        "A hole fit for this display is saved. ⏎ again replaces it; the old one is kept as the previous file. It is not the display's seed."
    }
    return content
  }

  /// The rows of the Review screen for a hole.
  fileprivate var holeReviewRows: [ReviewRow] {
    let h = hole
    let r = min(h.width, h.height) / 2
    return [
      ReviewRow(
        label: "Centre", value: "x \(String(format: "%g", h.centre.x)) · y \(String(format: "%g", h.centre.y))",
        detail: "of the box, panel px"),
      ReviewRow(
        label: "Box", value: "\(Int(h.width)) × \(Int(h.height)) px",
        detail: "x \(Int(h.left)) to \(Int(h.right)) · y \(Int(h.top)) to \(Int(h.bottom))"),
      ReviewRow(
        label: "Shape", value: h.width == h.height ? "circle" : "stadium",
        detail: h.width == h.height
          ? "radius \(px(r))"
          : "radius \(px(r)), straight \(px(abs(h.width - h.height))), "
            + (h.width > h.height ? "horizontal" : "vertical")),
      ReviewRow(
        label: "Reported", value: px(reported.width),
        detail: "the notch macOS reports, for scale; it sizes only the default start"),
    ]
  }
}

/// What the Review screen lists. The window supplies the facts only it knows.
public struct ReviewContext: Equatable, Sendable {
  /// Such as "Built-in Retina Display · Mac17,2 · 1512 × 982 pt (default size)".
  public var display: String
  /// The seed file, as shown: `~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.json`.
  public var seedPath: String
  public var previousName: String
  /// The hole file, as shown, beside the seed: `.../Mac17,2-3024x1964.hole.json`.
  public var holePath: String
  public var holePreviousName: String

  public init(
    display: String, seedPath: String, previousName: String, holePath: String = "", holePreviousName: String = ""
  ) {
    self.display = display
    self.seedPath = seedPath
    self.previousName = previousName
    self.holePath = holePath
    self.holePreviousName = holePreviousName
  }
}

/// One row of the Review screen.
public struct ReviewRow: Equatable, Sendable {
  public var label: String
  public var value: String
  public var detail: String

  public init(label: String, value: String, detail: String) {
    self.label = label
    self.value = value
    self.detail = detail
  }
}

extension FitSession {
  /// The rows of the Review screen: the fit's values, and what it started from and what macOS reports.
  public var reviewRows: [ReviewRow] {
    if kind == .hole { return holeReviewRows }
    let f = fit
    let apart = f.sides == .apart
    var rows = [
      ReviewRow(
        label: "Centre", value: px(f.centre),
        detail: apart
          ? "the panel's centre, fixed; the two sides are set apart"
          : "the panel's centre, fixed; every value applies to both sides"),
      ReviewRow(
        label: "Width", value: px(f.width),
        detail:
          "edges \(Int(f.left)) and \(Int(f.right)) · started at \(px(start.width)), \(Int(start.left)) to \(Int(start.right))"
      ),
      ReviewRow(
        label: "Depth", value: px(f.depth),
        detail: f.depth == reported.maxY ? "as reported" : "reported \(px(reported.maxY))"),
    ]
    func corner(_ label: String, _ v: NotchShape.Side) -> ReviewRow {
      ReviewRow(
        label: label, value: "\(Int(v.cornerX)) × \(Int(v.cornerY)) px", detail: f.circular ? "circular" : "elliptical")
    }
    if apart {
      rows += [
        corner("Left corner", f.values(of: .left)), corner("Right corner", f.values(of: .right)),
        ReviewRow(label: "Left shoulder", value: px(f.values(of: .left).shoulder), detail: "quarter-round"),
        ReviewRow(label: "Right shoulder", value: px(f.values(of: .right).shoulder), detail: "quarter-round"),
      ]
    } else {
      rows += [
        corner("Lower corners", f.values(of: .right)),
        ReviewRow(label: "Shoulders", value: px(f.shoulder), detail: "quarter-round"),
      ]
    }
    rows += [
      ReviewRow(
        label: "Corner shape", value: squareness(f.exponent),
        detail: f.exponent == HandFit.roundExponent ? "round" : "squarer than round"),
      ReviewRow(
        label: "Reported", value: px(reported.width),
        detail:
          "\(Int(reported.minX)) to \(Int(reported.maxX)), centre \(Int(reported.minX + reported.width / 2)), as macOS gives it"
      ),
    ]
    return rows
  }

  /// The line under a hole's rows: what the file is, where it goes, and what it is not.
  public static let holeReviewStatus =
    "seed · method hand-fit, schema 0.4, cut-out hole · no measured error · saved apart from the display's seed, which it never replaces · not checked on a real display with a hole."

  /// The line under the rows of what is being fitted.
  public var reviewStatusLine: String { kind == .hole ? Self.holeReviewStatus : Self.reviewStatus }

  /// The line under the rows: what the file is, and what it is not.
  public static let reviewStatus =
    "seed · method hand-fit, schema 0.3 · no measured error · not shown as the outline. Only a Notched Measure session or a camera reduction can make it measured."
}
