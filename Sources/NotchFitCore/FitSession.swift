// FitSession: the stages and the keys, as a value. The window feeds it key presses and pointer positions and draws
// what it holds; nothing here touches AppKit.
import Foundation
import NotchedCore

/// A key NotchFit reacts to.
public enum FitKey: Equatable, Sendable {
  case left, right, up, down
  /// Return: lock the stage; in Review, save.
  case lock
  /// Backspace: back one stage; in Box, reset the box.
  case back
  case escape
  /// D: in Review, refine the corners' squareness.
  case refine
  /// E: circular or elliptical corners.
  case toggleCorners
  /// B: blink the dots.
  case blink
  /// S: set the notch's sides apart, or mirror them again.
  case sides
  /// Tab: while the sides are apart, the other side.
  case nextSide
  /// Any other key.
  case other
}

/// What a key press asks the window to do beyond redrawing.
public enum FitEvent: Equatable, Sendable {
  case none
  /// Save the fit.
  case save
  /// Close without saving.
  case close
}

public struct FitSession: Equatable, Sendable {
  /// What macOS reports, in panel px, off the centre line as it comes: kept apart from `start` and `fit`.
  public let reported: Rect<PanelPixels>
  /// Where the fit began: the reported box recentred, or an existing seed's parameters.
  public let start: HandFit
  public private(set) var fit: HandFit
  public private(set) var stage = Stage.box
  public private(set) var target = Target.width
  /// The side the keys move while the sides are apart.
  public private(set) var side = Side.right
  /// Whether a seed file exists that saving would replace.
  public let replacesSeed: Bool
  /// Esc was pressed once: the next Esc closes, any other key resumes.
  public private(set) var confirmingCancel = false
  /// Return was pressed once in Review with a seed to replace: the next Return saves.
  public private(set) var confirmingReplace = false
  /// Whether the dots blink (0.4 s on, 0.4 s off).
  public private(set) var blinking = false

  /// - Parameters:
  ///   - reported: the rectangle macOS reports, in panel px.
  ///   - start: the starting fit: the reported box recentred, or an existing seed's parameters.
  ///   - replacesSeed: whether a seed for this display is already saved.
  public init(reported: Rect<PanelPixels>, start: HandFit, replacesSeed: Bool) {
    self.reported = reported
    self.start = start
    fit = start
    self.replacesSeed = replacesSeed
  }

  /// The step a key moves a value by: 1 px, or 4 px with shift.
  public static func step(shift: Bool) -> Double { shift ? 4 : 1 }

  /// Follows the pointer: the target changes to the zone under it, nothing else.
  public mutating func hover(at point: Point<PanelPixels>) {
    guard let t = fit.target(at: point, stage: stage) else { return }
    target = t
    if fit.sides == .apart { side = fit.side(at: point) }
  }

  /// A drag with the button held: sets the value the zone under the pointer owns.
  public mutating func drag(to point: Point<PanelPixels>) {
    guard let t = fit.target(at: point, stage: stage) else { return }
    target = t
    if fit.sides == .apart { side = fit.side(at: point) }
    fit = fit.settingTarget(t, at: point)
  }

  /// Applies a key press. Returns what the window must do besides redrawing.
  public mutating func press(_ key: FitKey, shift: Bool = false) -> FitEvent {
    if confirmingCancel {
      if key == .escape { return .close }
      confirmingCancel = false
      return .none
    }
    if key != .lock { confirmingReplace = false }
    let step = Self.step(shift: shift)
    switch key {
    case .escape:
      confirmingCancel = true
    case .blink:
      blinking.toggle()
    case .sides:
      if [.box, .corners, .shoulders].contains(stage) {
        if fit.sides == .mirrored { fit.split() } else { fit.mirror(from: side) }
      }
    case .nextSide:
      if fit.sides == .apart, [.box, .corners, .shoulders].contains(stage) { side = side.other }
    case .refine:
      if stage == .review {
        stage = .detail
        target = .squareness
      }
    case .lock:
      return lock()
    case .back:
      goBack()
    case .toggleCorners:
      if stage == .corners {
        fit.toggleCircular()
        target = fit.circular ? .cornerRadius : .cornerX
      }
    case .left, .right, .up, .down:
      move(key, by: step)
    case .other:
      break
    }
    return .none
  }

  private mutating func lock() -> FitEvent {
    switch stage {
    case .box:
      stage = .corners
      target = fit.circular ? .cornerRadius : .cornerX
    case .corners:
      stage = .shoulders
      target = .shoulder
    case .shoulders:
      stage = .review
    case .review:
      if replacesSeed && !confirmingReplace {
        confirmingReplace = true
      } else {
        return .save
      }
    case .detail:
      stage = .review
    }
    return .none
  }

  private mutating func goBack() {
    switch stage {
    case .box:
      fit = fit.resettingBox(to: start)
      target = .width
    case .corners:
      stage = .box
      target = .width
    case .shoulders:
      stage = .corners
      target = fit.circular ? .cornerRadius : .cornerX
    case .review:
      stage = .shoulders
      target = .shoulder
    case .detail:
      stage = .review
    }
  }

  private mutating func move(_ key: FitKey, by step: Double) {
    let sign: Double = (key == .left || key == .up) ? -1 : 1
    let horizontal = key == .left || key == .right
    if fit.sides == .apart, moveApart(sign: sign, horizontal: horizontal, by: step) { return }
    switch stage {
    case .box:
      if horizontal {
        target = .width
        fit.setHalfWidth(fit.halfWidth + sign * step)
      } else {
        target = .depth
        fit.setDepth(fit.depth + sign * step)
      }
    case .corners:
      if fit.circular {
        target = .cornerRadius
        fit.setCircularCorner(fit.cornerX + sign * step)
      } else if horizontal {
        target = .cornerX
        fit.setCornerX(fit.cornerX + sign * step)
      } else {
        target = .cornerY
        fit.setCornerY(fit.cornerY + sign * step)
      }
    case .shoulders:
      if horizontal {
        target = .shoulder
        fit.setShoulder(fit.shoulder + sign * step)
      }
    case .review:
      break
    case .detail:
      target = .squareness
      fit.setExponent(fit.exponent + sign * (step == 1 ? 0.1 : 0.5))
    }
  }

  /// A key press while the sides are apart: moves the focused side's own value. False for the stages that have no
  /// value of a side's own, which then move as they do mirrored.
  private mutating func moveApart(sign: Double, horizontal: Bool, by step: Double) -> Bool {
    let own = fit.values(of: side)
    switch stage {
    case .box:
      guard horizontal else { return false }
      // the arrows move the edge where they point: left is towards smaller x on either side
      target = .width
      let edge = side == .left ? fit.left : fit.right
      fit.setEdge(side, x: edge + sign * step)
    case .corners:
      if fit.circular {
        target = .cornerRadius
        fit.setCircularCorner(own.cornerX + sign * step, side: side)
      } else if horizontal {
        target = .cornerX
        fit.setCornerX(own.cornerX + sign * step, side: side)
      } else {
        target = .cornerY
        fit.setCornerY(own.cornerY + sign * step, side: side)
      }
    case .shoulders:
      guard horizontal else { return true }
      target = .shoulder
      fit.setShoulder(own.shoulder + sign * step, side: side)
    case .review, .detail:
      return false
    }
    return true
  }

  /// The marks for the value the next key moves: both mirrored places, or the focused side's alone.
  public var marks: [TargetMark] {
    fit.sides == .apart ? fit.marks(for: target, side: side) : fit.marks(for: target)
  }
}
