// A simulated observer: answers observer trials from a known contour, so tests can check that reduction recovers it.
// Each answer follows a psychometric function around what the observer would truly see: the hardware edge moved by
// parallax for the eye's position, or the test bar's visible fraction under the real contour. Configurable bias,
// spread, lapse (optionally growing with fatigue), "can't tell" answers, a local-dimming gain at the reference, and a
// display transfer curve that differs from the one the stimuli assume.
import Foundation

public struct SimulatedObserver: Sendable {
  /// The cut-out's true orthographic contour.
  public var truth: [Point<PanelPixels>]
  /// The occluding edge's height above the pixels, panel pixels.
  public var depth: Double = 0
  /// The open eye's position: x and y over the panel, z its distance, panel pixels.
  public var eye: CameraCentre
  /// Vernier: the observer's bias (outward positive, px) and spread (px).
  public var vernierBias = 0.0
  public var vernierSigma = 0.15
  /// Matching: bias in visible fraction and spread.
  public var matchingBias = 0.0
  public var matchingSigma = 0.08
  public var lapse = 0.02
  /// Added to the lapse rate per trial: fatigue.
  public var lapseGrowth = 0.0
  /// The share of near-threshold trials answered "can't tell".
  public var cantTell = 0.0
  /// The backlight's gain at the reference bar relative to the test bar: local dimming lowers the light where the
  /// surroundings are dark, as they are around the test bar.
  public var referenceGain = 1.0
  /// The light the display actually emits for a requested linear level: identity when the app's transfer
  /// function matches the display.
  public var transfer: @Sendable (Double) -> Double = { $0 }
  /// The eye's distance from the panel, panel pixels.
  public var distance = 5000.0
  /// Reflection alignment error: standard deviation of the eye's position from the ring, per axis, panel pixels.
  public var alignmentError = 50.0
  /// A constant offset of the eye from wherever it aligns, panel pixels: a systematic head offset.
  public var headOffset = Vector<PanelPixels>(dx: 0, dy: 0)
  private var rng: SplitMix64
  private var trial = 0

  public init(truth: [Point<PanelPixels>], eye: CameraCentre, seed: UInt64) {
    self.truth = truth
    self.eye = eye
    rng = SplitMix64(seed: seed)
  }

  /// Moves the eye to the ring at `ring`, with the alignment error and the head offset.
  public mutating func align(to ring: Point<PanelPixels>) {
    eye = CameraCentre(
      x: ring.x + headOffset.dx + alignmentError * rng.gaussian(),
      y: ring.y + headOffset.dy + alignmentError * rng.gaussian(),
      z: distance)
  }

  /// The contour as this eye sees it: each point moved away from the eye by d·tan θ.
  public var apparent: [Point<PanelPixels>] {
    guard depth > 0 else { return truth }
    return truth.map { $0 + eye.slope(at: $0) * (-depth) }
  }

  /// The true point of subjective equality for `p`, before the observer's bias: the edge's offset along the normal
  /// (vernier) or the test bar's visible fraction (matching).
  public func truePSE(_ p: SamplePoint) -> Double {
    switch p.task {
    case .vernierCalibration: return p.known ?? 0
    case .matchingCalibration: return visibleFraction(at: p.point, normal: p.normal, delta: p.known ?? 0)
    case .vernier:
      return crossingOffset(apparent, from: p.point, along: p.normal) ?? 0
    case .matching:
      let c = p.point
      let n = p.normal
      let box = PixelRect(x: Int(c.x.rounded(.down)) - 4, y: Int(c.y.rounded(.down)) - 4, width: 9, height: 9)
      let e = rasterize(Primitive.bar(centre: c, axis: n, length: 3, width: 1, level: 1).polygon, bounds: box)
      let h = rasterize(apparent, bounds: box)
      let total = e.reduce(0, +)
      return zip(e, h).reduce(0) { $0 + $1.0 * (1 - $1.1) } / max(total, 1e-12)
    }
  }

  /// The answer to one trial at stimulus value `x`.
  public mutating func answer(_ p: SamplePoint, x: Double) -> Answer {
    trial += 1
    let lapseNow = min(1, lapse + lapseGrowth * Double(trial))
    var mu: Double
    var sigma: Double
    var value = x
    if p.task.isVernier {
      mu = truePSE(p) + vernierBias
      sigma = vernierSigma
    } else {
      // the test bar is white at the test's gain; the reference emits transfer(x) at the reference's gain
      mu = truePSE(p) + matchingBias
      value = transfer(x) * referenceGain
      sigma = matchingSigma
    }
    if cantTell > 0, abs(value - mu) < sigma / 2, rng.unit() < cantTell { return .cantTell }
    if rng.unit() < lapseNow { return rng.unit() < 0.5 ? .positive : .negative }
    return rng.unit() < normalCDF((value - mu) / sigma) ? .positive : .negative
  }
}

/// Runs a whole session with `observer` answering, at 1.75 s per trial; before each block the eye aligns to the
/// block's ring and the alignment is confirmed.
public func simulateSession(header: SessionHeader, observer: inout SimulatedObserver) throws -> ObserverRun {
  var run = try ObserverRun(header: header)
  var block = 0
  while let t = run.next() {
    if t.block != block {
      block = t.block
      observer.align(to: run.ring(block: block))
      run.confirmAlignment()
    }
    run.record(observer.answer(t.point, x: t.x), milliseconds: 1750)
  }
  return run
}
