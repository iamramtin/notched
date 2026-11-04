// A simulated observer: answers observer trials from a known contour, so tests can check that reduction recovers it.
// Each answer follows a psychometric function around what the observer would truly see: the light the panel's
// subpixel apertures send past the hardware edge (moved by parallax for the eye's position), or past a calibration
// point's subpixel cut. Configurable bias, spread, lapse (optionally growing with fatigue), "can't tell" answers, a
// local-dimming gain at the reference, and a display transfer curve that differs from the one the stimuli assume.
//
// Vernier spread grows with the gap between the two windows:
//
//   σ(g) = √(σ₀² + (w·g)²)
//
// with σ₀ the spread for abutting windows and w a Weber fraction. Vernier thresholds stay at a few arcseconds for gaps
// up to about 4 to 5 arcmin and rise in proportion to the gap beyond (Westheimer and McKee 1977, "Spatial
// configurations for visual hyperacuity", Vision Research 17). For separated targets the threshold is a roughly
// constant fraction of the separation: about 0.7% for vernier offsets of Gabor patches (Whitaker, Bradley, Barrett,
// and McGraw 2002, "Isolation of stimulus characteristics contributing to Weber's law for position", Vision
// Research 42), and 2% to 4% for bisection and spatial intervals (Levi and Klein 1992, "'Weber's law' for position:
// the role of spatial frequency and contrast", Vision Research 32). The default w = 0.01 assumes a spread about 1.5
// times a 0.7% threshold. At 50 cm a panel pixel of 0.1 mm subtends about 41 arcsec, so σ₀ = 0.15 px is about 6
// arcsec, and 5 arcmin is about 7 px. These are assumptions about a typical observer; the V0 points measure the real
// one at each vertex point's own gap.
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
  /// σ₀: the vernier spread for abutting windows, px.
  public var vernierSigma = 0.15
  /// w: the vernier spread's growth per pixel of gap between the windows, a Weber fraction.
  public var vernierGapSlope = 0.01
  /// The panel's true subpixel layout, which the observer's eye sees.
  public var panel = SubpixelLayout.assumed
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
  private var cache: [String: Double] = [:]

  public init(truth: [Point<PanelPixels>], eye: CameraCentre, seed: UInt64) {
    self.truth = truth
    self.eye = eye
    rng = SplitMix64(seed: seed)
  }

  /// Moves the eye to the ring at `ring`, with the alignment error and the head offset.
  public mutating func align(to ring: Point<PanelPixels>) {
    cache = [:]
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

  /// The true point of subjective equality for `p`, before the observer's bias: the rendered offset whose light
  /// matches the reference window's (vernier), or the test bar's visible share of light (matching), through the
  /// panel's subpixels.
  public func truePSE(_ p: SamplePoint) -> Double {
    switch p.task {
    case .vernierCalibration: return vernierEquivalent(p, occluder: nil, layout: panel, cut: virtualHousing(p))
    case .matchingCalibration: return barFraction(p, occluder: nil, layout: panel, cut: virtualHousing(p))
    case .vernier: return vernierEquivalent(p, occluder: apparent, layout: panel)
    case .matching: return barFraction(p, occluder: apparent, layout: panel)
    }
  }

  /// The vernier spread at `p`'s gap: √(σ₀² + (w·g)²).
  public func vernierSpread(_ p: SamplePoint) -> Double {
    let g = vernierGap(p)
    return (vernierSigma * vernierSigma + pow(vernierGapSlope * g, 2)).squareRoot()
  }

  /// `truePSE`, remembered for the current eye position.
  mutating func cachedPSE(_ p: SamplePoint) -> Double {
    let key = "\(p.id)|\(eye.x)|\(eye.y)|\(eye.z)"
    if let v = cache[key] { return v }
    let v = truePSE(p)
    cache[key] = v
    return v
  }

  /// The answer to one trial at stimulus value `x`.
  public mutating func answer(_ p: SamplePoint, x: Double) -> Answer {
    trial += 1
    let lapseNow = min(1, lapse + lapseGrowth * Double(trial))
    var mu: Double
    var sigma: Double
    var value = x
    if p.task.isVernier {
      mu = cachedPSE(p) + vernierBias
      sigma = vernierSpread(p)
    } else {
      // the test bar is white at the test's gain; the reference emits transfer(x) at the reference's gain
      mu = cachedPSE(p) + matchingBias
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
