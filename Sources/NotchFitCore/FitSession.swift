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
  /// Esc: opens the quit card; on the card, quits.
  case escape
  /// R: discard the fit in memory and begin again at the first stage.
  case startOver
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
  /// H: switch between fitting a notch and a hole, in the first stage only.
  case mode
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

/// What is being fitted.
public enum FitKind: Equatable, Sendable {
  case notch, hole
}

public struct FitSession: Equatable, Sendable {
  /// What macOS reports, in panel px, off the centre line as it comes: kept apart from `start` and `fit`.
  public let reported: Rect<PanelPixels>
  /// Where the fit began: the reported box recentred, or an existing seed's parameters.
  public let start: HandFit
  public private(set) var fit: HandFit
  public private(set) var stage = Stage.box
  public private(set) var target = Target.width
  /// Whether a notch or a hole is being fitted. Switching keeps both fits.
  public private(set) var kind = FitKind.notch
  /// The hole fit, kept while a notch is fitted.
  public private(set) var hole: HoleFit
  /// Where the hole fit began.
  public let holeStart: HoleFit
  public private(set) var holeTarget = HoleTarget.move
  /// Whether a hole file exists that saving a hole fit would replace. A hole fit is saved apart from the display's
  /// seed, so this never concerns the seed.
  public let replacesHoleFile: Bool
  /// The side the keys move while the sides are apart.
  public private(set) var side = Side.right
  /// Whether a seed file exists that saving would replace.
  public let replacesSeed: Bool
  /// Whether the saved seed has its sides apart but could not be rebuilt, so the fit started mirrored.
  public let seedUnread: Bool
  /// Whether the start is the fit the saved seed describes, not the reported box recentred.
  public let startedFromSeed: Bool
  /// The quit card is open: Esc quits, R starts over, Return keeps fitting, and every other key waits.
  public private(set) var confirmingCancel = false
  /// Return was pressed once in Review with a seed to replace: the next Return saves.
  public private(set) var confirmingReplace = false
  /// Whether the dots blink (0.4 s on, 0.4 s off).
  public private(set) var blinking = false

  /// - Parameters:
  ///   - reported: the rectangle macOS reports, in panel px.
  ///   - start: the starting fit: the reported box recentred, or an existing seed's parameters.
  ///   - replacesSeed: whether a seed for this display is already saved.
  ///   - seedUnread: whether the saved seed has its sides apart but could not be rebuilt.
  ///   - startedFromSeed: whether `start` is the fit the saved seed describes.
  ///   - hole: the hole fit to start from; by default a circle sized from the reported depth.
  ///   - replacesHoleFile: whether a hole file for this display is already saved.
  public init(
    reported: Rect<PanelPixels>, start: HandFit, replacesSeed: Bool, seedUnread: Bool = false,
    startedFromSeed: Bool = false, hole: HoleFit? = nil, replacesHoleFile: Bool = false
  ) {
    self.seedUnread = seedUnread
    self.startedFromSeed = startedFromSeed
    self.reported = reported
    self.start = start
    fit = start
    self.replacesSeed = replacesSeed
    let holeStart =
      hole
      ?? HoleFit.start(panelWidth: start.panelWidth, panelHeight: start.panelHeight, reportedDepth: reported.maxY)
    self.hole = holeStart
    self.holeStart = holeStart
    self.replacesHoleFile = replacesHoleFile
  }

  /// The step a key moves a value by: 1 px, or 4 px with shift.
  public static func step(shift: Bool) -> Double { shift ? 4 : 1 }

  /// Follows the pointer: the target changes to the zone under it, nothing else.
  public mutating func hover(at point: Point<PanelPixels>) {
    if kind == .hole {
      if let t = hole.target(at: point, stage: stage) { holeTarget = t }
      return
    }
    guard let t = fit.target(at: point, stage: stage) else { return }
    target = t
    if fit.sides == .apart { side = fit.side(at: point) }
  }

  /// A drag with the button held: sets the value the zone under the pointer owns.
  public mutating func drag(to point: Point<PanelPixels>) {
    if kind == .hole {
      guard let t = hole.target(at: point, stage: stage) else { return }
      holeTarget = t
      hole = hole.settingTarget(t, at: point)
      return
    }
    guard let t = fit.target(at: point, stage: stage) else { return }
    target = t
    if fit.sides == .apart { side = fit.side(at: point) }
    fit = fit.settingTarget(t, at: point)
  }

  /// Applies a key press. Returns what the window must do besides redrawing.
  public mutating func press(_ key: FitKey, shift: Bool = false) -> FitEvent {
    if confirmingCancel {
      switch key {
      case .escape: return .close
      case .startOver: startOver()
      case .lock: confirmingCancel = false
      default: break
      }
      return .none
    }
    if key != .lock { confirmingReplace = false }
    let step = Self.step(shift: shift)
    switch key {
    case .escape:
      confirmingCancel = true
    case .startOver:
      startOver()
    case .blink:
      blinking.toggle()
    case .mode:
      if stage == (kind == .notch ? .box : .place) { switchKind() }
    case .sides:
      if kind == .notch, [.box, .corners, .shoulders].contains(stage) {
        if fit.sides == .mirrored { fit.split() } else { fit.mirror(from: side) }
      }
    case .nextSide:
      if kind == .notch, fit.sides == .apart, [.box, .corners, .shoulders].contains(stage) { side = side.other }
    case .refine:
      if kind == .notch, stage == .review {
        stage = .detail
        target = .squareness
      }
    case .lock:
      return lock()
    case .back:
      goBack()
    case .toggleCorners:
      if kind == .hole {
        if stage == .size { hole.toggleCircle() }
      } else if stage == .corners {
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

  /// Discards every value set since the start and returns to the first stage of a notch fit. What the session was
  /// made from (the reported box, the starts, and the seed facts) is kept, so nothing is asked again.
  public mutating func startOver() {
    fit = start
    stage = .box
    target = .width
    kind = .notch
    hole = holeStart
    holeTarget = .move
    side = .right
    confirmingCancel = false
    confirmingReplace = false
    blinking = false
  }

  private mutating func lock() -> FitEvent {
    if kind == .hole { return lockHole() }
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
    case .place, .size:
      break
    }
    return .none
  }

  private mutating func goBack() {
    if kind == .hole { return goBackHole() }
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
    case .place, .size:
      break
    }
  }

  private mutating func move(_ key: FitKey, by step: Double) {
    let sign: Double = (key == .left || key == .up) ? -1 : 1
    let horizontal = key == .left || key == .right
    if kind == .hole { return moveHole(sign: sign, horizontal: horizontal, by: step) }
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
    case .place, .size:
      break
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
    case .review, .detail, .place, .size:
      return false
    }
    return true
  }

  /// The marks for the value the next key moves: both mirrored places, or the focused side's alone.
  public var marks: [TargetMark] {
    if kind == .hole { return hole.marks(for: holeTarget) }
    return fit.sides == .apart ? fit.marks(for: target, side: side) : fit.marks(for: target)
  }

  // MARK: hole

  /// H: fit the other kind, from its first stage. Both fits are kept.
  private mutating func switchKind() {
    kind = kind == .notch ? .hole : .notch
    stage = kind == .notch ? .box : .place
    confirmingReplace = false
  }

  private mutating func lockHole() -> FitEvent {
    switch stage {
    case .place:
      stage = .size
      holeTarget = .edge(.right)
    case .size:
      stage = .review
    case .review:
      if replacesHoleFile && !confirmingReplace {
        confirmingReplace = true
      } else {
        return .save
      }
    default:
      stage = .place
    }
    return .none
  }

  private mutating func goBackHole() {
    switch stage {
    case .place:
      hole = holeStart
      holeTarget = .move
    case .size:
      stage = .place
      holeTarget = .move
    default:
      stage = .size
      holeTarget = .edge(.right)
    }
  }

  private mutating func moveHole(sign: Double, horizontal: Bool, by step: Double) {
    switch stage {
    case .place:
      holeTarget = .move
      if horizontal { hole.setLeft(hole.left + sign * step) } else { hole.setTop(hole.top + sign * step) }
    case .size:
      if horizontal {
        holeTarget = .edge(.right)
        hole.setWidth(hole.width + sign * step)
      } else {
        holeTarget = .edge(.bottom)
        hole.setHeight(hole.height + sign * step)
      }
    default:
      break
    }
  }

  /// The profile of what is being fitted: a notch seed, or a hole file's.
  public func profile(key: ProfileKey, fingerprint: Fingerprint, date: String, contributor: String) throws -> Profile {
    if kind == .hole {
      return try hole.profile(key: key, fingerprint: fingerprint, date: date, contributor: contributor)
    }
    return try fit.profile(key: key, fingerprint: fingerprint, date: date, contributor: contributor)
  }

  /// The picture over the panel for what is being fitted.
  public func raster(window: PixelRect, apronDistance: Double, dotsVisible: Bool = true) -> [UInt8] {
    kind == .hole
      ? hole.raster(window: window, apronDistance: apronDistance, dotsVisible: dotsVisible)
      : fit.raster(window: window, apronDistance: apronDistance, dotsVisible: dotsVisible)
  }

  /// The panel row of the fitted shape's lower edge: the notch's depth or the hole's bottom.
  public var shapeBottom: Double { kind == .hole ? hole.bottom : fit.depth }
}
