// A seeded generator for synthetic evidence, so a synthetic photo or scan is identical on every run.
import Foundation

/// SplitMix64 (Steele, Lea, Flood 2014).
public struct SplitMix64: RandomNumberGenerator, Sendable {
  private var state: UInt64

  public init(seed: UInt64) { state = seed }

  public mutating func next() -> UInt64 {
    state &+= 0x9e37_79b9_7f4a_7c15
    var z = state
    z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
    z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
    return z ^ (z >> 31)
  }

  /// Uniform on (0, 1), never exactly 0 or 1.
  public mutating func unit() -> Double { (Double(next() >> 11) + 0.5) / Double(UInt64(1) << 53) }

  /// Standard normal (Box-Muller).
  public mutating func gaussian() -> Double {
    let u = unit()
    let v = unit()
    return (-2 * log(u)).squareRoot() * cos(2 * Double.pi * v)
  }
}
