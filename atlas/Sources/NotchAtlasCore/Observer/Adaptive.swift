// The adaptive procedure: the Psi method (Kontsevich and Tyler, 1999), a Bayesian method of the QUEST family that
// places each trial where it is expected to reduce the uncertainty about both μ and σ most. QUEST places trials at
// the threshold estimate only, which leaves the slope poorly known and widens the fitted interval.
//
// Parameters, per task:
// - a uniform prior over μ on the grid `mus` and a uniform prior over ln σ on the grid `sigmas`;
// - the lapse rate fixed at `lapse` for placement (the fit estimates it from the data);
// - candidate stimuli on the grid `stimuli`, for V in 1/16 px steps, for M in 1/64 intensity steps;
// - each trial goes to the candidate that minimises the expected entropy of the posterior over (μ, σ).
import Foundation

public struct PsiGrid: Equatable, Sendable {
  public let mus: [Double]
  public let sigmas: [Double]
  public let stimuli: [Double]
  public let lapse: Double

  public init(mus: [Double], sigmas: [Double], stimuli: [Double], lapse: Double) {
    self.mus = mus
    self.sigmas = sigmas
    self.stimuli = stimuli
    self.lapse = lapse
  }

  /// Vernier offsets in panel pixels: μ in ±3 px at 1/16 px, σ from 0.03 to 1.5 px, stimuli in ±3.5 px at 1/16 px.
  public static let vernier = PsiGrid(
    mus: stride(from: -3.0, through: 3.0, by: 1.0 / 16).map { $0 },
    sigmas: (0..<10).map { 0.03 * pow(50, Double($0) / 9) },
    stimuli: stride(from: -3.5, through: 3.5, by: 1.0 / 16).map { $0 }, lapse: 0.02)

  /// Matching intensities, linear light 0 to 1: μ at 1/64, σ from 0.01 to 0.5, stimuli at 1/64.
  public static let matching = PsiGrid(
    mus: stride(from: 0.0, through: 1.0, by: 1.0 / 64).map { $0 },
    sigmas: (0..<10).map { 0.01 * pow(50, Double($0) / 9) },
    stimuli: stride(from: 0.0, through: 1.0, by: 1.0 / 64).map { $0 }, lapse: 0.02)
}

/// One staircase: its posterior over (μ, σ), updated by each answer.
public struct PsiStaircase: Sendable {
  public let grid: PsiGrid
  /// The stimulus values are offsets from `centre`.
  public let centre: Double
  private var posterior: [Double]
  /// p[s][m][k]: the probability of the positive answer at stimulus s given μ m and σ k.
  private let table: [[Double]]
  public private(set) var answered: Int = 0

  public init(grid: PsiGrid, centre: Double = 0) {
    self.grid = grid
    self.centre = centre
    let cells = grid.mus.count * grid.sigmas.count
    posterior = [Double](repeating: 1 / Double(cells), count: cells)
    table = grid.stimuli.map { x in
      var row = [Double](repeating: 0, count: cells)
      for (m, mu) in grid.mus.enumerated() {
        for (k, s) in grid.sigmas.enumerated() {
          row[m * grid.sigmas.count + k] = Psychometric(mu: mu, sigma: s, lapse: grid.lapse).p(x)
        }
      }
      return row
    }
  }

  /// The next stimulus, absolute (centre + grid value): the one with the least expected posterior entropy. Ties go to
  /// the lowest index, so the choice is deterministic.
  public var next: Double {
    var best = (entropy: Double.infinity, index: 0)
    for (s, row) in table.enumerated() {
      var pPos = 0.0
      for c in posterior.indices { pPos += posterior[c] * row[c] }
      let pNeg = 1 - pPos
      var hPos = 0.0
      var hNeg = 0.0
      for c in posterior.indices where posterior[c] > 0 {
        let a = posterior[c] * row[c] / max(pPos, 1e-300)
        let b = posterior[c] * (1 - row[c]) / max(pNeg, 1e-300)
        if a > 0 { hPos -= a * log(a) }
        if b > 0 { hNeg -= b * log(b) }
      }
      let h = pPos * hPos + pNeg * hNeg
      if h < best.entropy - 1e-12 { best = (h, s) }
    }
    return centre + grid.stimuli[best.index]
  }

  /// Updates the posterior with the answer at absolute stimulus `x` (snapped to the grid).
  public mutating func record(x: Double, positive: Bool) {
    let rel = x - centre
    let s = grid.stimuli.indices.min { abs(grid.stimuli[$0] - rel) < abs(grid.stimuli[$1] - rel) }!
    var total = 0.0
    for c in posterior.indices {
      posterior[c] *= positive ? table[s][c] : 1 - table[s][c]
      total += posterior[c]
    }
    if total > 0 { for c in posterior.indices { posterior[c] /= total } }
    answered += 1
  }

  /// The posterior means of μ (absolute) and σ.
  public var estimate: Psychometric {
    var mu = 0.0
    var lnSigma = 0.0
    for (m, muValue) in grid.mus.enumerated() {
      for (k, s) in grid.sigmas.enumerated() {
        let w = posterior[m * grid.sigmas.count + k]
        mu += w * muValue
        lnSigma += w * log(s)
      }
    }
    return Psychometric(mu: centre + mu, sigma: exp(lnSigma), lapse: grid.lapse)
  }
}
