// Psychometric functions and their fit. A two-alternative judgement ("outward or inward", "reference brighter or
// not") follows p(x) = λ/2 + (1 − λ) Φ((x − μ) / σ): μ is the point of subjective equality, σ the observer's spread,
// and λ the lapse rate, the share of answers given at random.
import Foundation

/// The standard normal cumulative distribution.
public func normalCDF(_ z: Double) -> Double { 0.5 * erfc(-z / 2.0.squareRoot()) }

public struct Psychometric: Equatable, Sendable {
  public var mu: Double
  public var sigma: Double
  public var lapse: Double

  public init(mu: Double, sigma: Double, lapse: Double) {
    self.mu = mu
    self.sigma = sigma
    self.lapse = lapse
  }

  /// The probability of the "positive" answer at stimulus `x`.
  public func p(_ x: Double) -> Double { lapse / 2 + (1 - lapse) * normalCDF((x - mu) / sigma) }
}

/// One judgement: the stimulus value and whether the answer was the positive one.
public struct Judgement: Equatable, Sendable {
  public let x: Double
  public let positive: Bool
  public init(x: Double, positive: Bool) {
    self.x = x
    self.positive = positive
  }
}

/// Bounds and starting values for the fit.
public struct FitOptions: Equatable, Sendable {
  /// The lapse rate is fitted within [0, maximumLapse].
  public var maximumLapse: Double = 0.06
  public var minimumSigma: Double = 0.005
  public var maximumSigma: Double = 5
  /// Bootstrap resamples for the interval.
  public var resamples: Int = 200
  public init() {}
}

public struct PsychometricFit: Equatable, Sendable {
  public let function: Psychometric
  /// The 95% interval of μ, from the bootstrap's 2.5th and 97.5th percentiles.
  public let lower: Double
  public let upper: Double
  public let trials: Int
  /// The standard error implied by the interval: its width over 3.92.
  public var standardError: Double { (upper - lower) / 3.92 }

  @_spi(Testing) public init(function: Psychometric, lower: Double, upper: Double, trials: Int) {
    self.function = function
    self.lower = lower
    self.upper = upper
    self.trials = trials
  }
}

/// The negative log-likelihood of `data` under `f`.
func negativeLogLikelihood(_ data: [Judgement], _ f: Psychometric) -> Double {
  var s = 0.0
  for j in data {
    let p = min(1 - 1e-12, max(1e-12, f.p(j.x)))
    s -= j.positive ? log(p) : log(1 - p)
  }
  return s
}

/// The maximum-likelihood function for `data`, by Nelder-Mead over (μ, ln σ, lapse), started from `start`. The lapse
/// is kept in [0, maximumLapse] and σ in its bounds by clamping inside the objective.
public func fitPsychometric(_ data: [Judgement], start: Psychometric, options o: FitOptions = FitOptions())
  -> Psychometric
{
  func clamp(_ v: [Double]) -> Psychometric {
    Psychometric(
      mu: v[0], sigma: min(o.maximumSigma, max(o.minimumSigma, exp(v[1]))), lapse: min(o.maximumLapse, max(0, v[2])))
  }
  func objective(_ v: [Double]) -> Double {
    // a penalty outside the bounds keeps the simplex inside them
    let f = clamp(v)
    let outside = abs(v[2] - f.lapse) + abs(v[1] - log(f.sigma))
    return negativeLogLikelihood(data, f) + 1000 * outside
  }
  let x0 = [start.mu, log(max(o.minimumSigma, start.sigma)), min(o.maximumLapse, max(0, start.lapse))]
  let best = nelderMead(objective, start: x0, steps: [0.1, 0.3, 0.01], iterations: 400)
  return clamp(best)
}

/// Fits `data` and bootstraps the interval of μ: `resamples` resamples of the trials with replacement, from a
/// generator seeded by `seed`, so the result is the same every time.
public func fitWithInterval(
  _ data: [Judgement], start: Psychometric, seed: UInt64, options o: FitOptions = FitOptions()
)
  -> PsychometricFit
{
  let f = fitPsychometric(data, start: start, options: o)
  guard data.count > 1 else {
    return PsychometricFit(function: f, lower: -.infinity, upper: .infinity, trials: data.count)
  }
  var rng = SplitMix64(seed: seed)
  var mus: [Double] = []
  mus.reserveCapacity(o.resamples)
  for _ in 0..<o.resamples {
    let sample = (0..<data.count).map { _ in data[Int(rng.next() % UInt64(data.count))] }
    mus.append(fitPsychometric(sample, start: f, options: o).mu)
  }
  mus.sort()
  let lo = mus[Int((0.025 * Double(mus.count)).rounded(.down))]
  let hi = mus[min(mus.count - 1, Int((0.975 * Double(mus.count)).rounded(.up)))]
  return PsychometricFit(function: f, lower: lo, upper: hi, trials: data.count)
}

/// Nelder-Mead minimisation with the standard coefficients; deterministic.
func nelderMead(_ f: ([Double]) -> Double, start: [Double], steps: [Double], iterations: Int) -> [Double] {
  let n = start.count
  var simplex = [start]
  for i in 0..<n {
    var v = start
    v[i] += steps[i]
    simplex.append(v)
  }
  var values = simplex.map(f)
  for _ in 0..<iterations {
    let order = values.indices.sorted { values[$0] < values[$1] }
    simplex = order.map { simplex[$0] }
    values = order.map { values[$0] }
    if abs(values[n] - values[0]) < 1e-10 * (abs(values[0]) + 1e-10) { break }
    var centroid = [Double](repeating: 0, count: n)
    for v in simplex.dropLast() { for i in 0..<n { centroid[i] += v[i] / Double(n) } }
    func along(_ t: Double) -> [Double] { (0..<n).map { centroid[$0] + t * (simplex[n][$0] - centroid[$0]) } }
    let reflected = along(-1)
    let fr = f(reflected)
    if fr < values[0] {
      let expanded = along(-2)
      let fe = f(expanded)
      if fe < fr {
        simplex[n] = expanded
        values[n] = fe
      } else {
        simplex[n] = reflected
        values[n] = fr
      }
    } else if fr < values[n - 1] {
      simplex[n] = reflected
      values[n] = fr
    } else {
      let contracted = fr < values[n] ? along(-0.5) : along(0.5)
      let fc = f(contracted)
      if fc < min(fr, values[n]) {
        simplex[n] = contracted
        values[n] = fc
      } else {
        for k in 1...n {
          simplex[k] = (0..<n).map { simplex[0][$0] + 0.5 * (simplex[k][$0] - simplex[0][$0]) }
          values[k] = f(simplex[k])
        }
      }
    }
  }
  return simplex[values.indices.min { values[$0] < values[$1] }!]
}
