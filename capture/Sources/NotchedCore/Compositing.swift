// The notch copy: black drawn over a captured image in proportion to how much of each pixel the cut-out covers, as
// the panel shows it, from a NotchAtlas profile's coverage raster for the display mode. Only a profile measured or
// better is used; otherwise the reason is returned and only the raw capture is written.
import Foundation
import NotchAtlasCore

/// Why a capture got no notch copy.
public enum NotchRefusal: Error, Equatable, Sendable {
  /// notch.copy is off.
  case turnedOff
  /// No profile for this display.
  case noProfile
  /// The profile is below measured.
  case notAuthoritative(ProfileStatus)
  /// The profile is for another display.
  case otherDisplay
  /// The profile's digest does not match its content.
  case unsealed
  /// The capture does not include the notch.
  case outsideCapture

  public var code: String {
    switch self {
    case .turnedOff: return "off"
    case .noProfile: return "no-profile"
    case .notAuthoritative: return "not-authoritative"
    case .otherDisplay: return "other-display"
    case .unsealed: return "unsealed"
    case .outsideCapture: return "outside"
    }
  }

  public var message: String {
    switch self {
    case .turnedOff: return "notch.copy is off"
    case .noProfile: return "no NotchAtlas profile for this display"
    case .notAuthoritative(let s):
      return "the display's profile is \(s.rawValue); the notch is filled in only from a profile measured or better"
    case .otherDisplay: return "the profile is for another display"
    case .unsealed: return "the profile's digest does not match its content"
    case .outsideCapture: return "the capture does not include the notch"
    }
  }
}

/// What to fill in for one capture: the coverage raster, and where the capture lies in the framebuffer.
public struct NotchPlan: Sendable {
  public let profile: AuthoritativeProfile
  public let raster: CoverageRaster
  /// The captured rectangle, in framebuffer pixels.
  public let capture: PixelRect
}

/// The operation that draws the copy, for its record.
public let notchOperation = "black-over/1"

/// Decides whether a capture of `capture` (framebuffer pixels of `mode`) on `display` gets a notch copy.
public func notchPlan(
  enabled: Bool, profile: Profile?, display: ProfileKey, mode: DisplayMode, capture: PixelRect
) -> Result<NotchPlan, NotchRefusal> {
  guard enabled else { return .failure(.turnedOff) }
  guard let profile else { return .failure(.noProfile) }
  guard profile.key == display else { return .failure(.otherDisplay) }
  let trusted: AuthoritativeProfile
  switch authoritative(profile) {
  case .success(let a): trusted = a
  case .failure: return .failure(.notAuthoritative(profile.status))
  }
  guard let raster = try? coverageRaster(profile, mode: mode) else { return .failure(.unsealed) }
  guard !raster.bounds.intersection(capture).isEmpty else { return .failure(.outsideCapture) }
  return .success(NotchPlan(profile: trusted, raster: raster, capture: capture))
}

/// Draws black over BGRA8 pixels (premultiplied or not: alpha is left as it is) by the plan's coverage: each
/// covered pixel's coverage rounds to an 8-bit alpha a, as CoverageRaster.alpha does, and each colour channel c
/// becomes (c·(255 − a) + 127) / 255 in integers. Returns how many pixels changed.
@discardableResult
public func drawNotch(_ plan: NotchPlan, pixels: inout [UInt8], bytesPerRow: Int, width: Int, height: Int) -> Int {
  let area = plan.raster.bounds.intersection(plan.capture)
  guard !area.isEmpty else { return 0 }
  var changed = 0
  for y in area.y..<area.maxY {
    for x in area.x..<area.maxX {
      let a = Int((plan.raster.value(x: x, y: y) * 255).rounded())
      guard a > 0 else { continue }
      let px = x - plan.capture.x
      let py = y - plan.capture.y
      guard px >= 0, py >= 0, px < width, py < height else { continue }
      let o = py * bytesPerRow + px * 4
      for c in 0..<3 { pixels[o + c] = UInt8((Int(pixels[o + c]) * (255 - a) + 127) / 255) }
      changed += 1
    }
  }
  return changed
}

/// The record a notch copy carries in its metadata, and that results report: whether it was drawn, and from what.
public func notchRecord(_ outcome: Result<NotchPlan, NotchRefusal>, mode: DisplayMode) -> JSONValue {
  switch outcome {
  case .success(let plan):
    let p = plan.profile.profile
    return .object([
      "applied": .bool(true), "profile": .string(p.id), "digest": .string(p.digest),
      "status": .string(p.status.rawValue), "error": p.json["error"] ?? .null,
      "derivation": plan.raster.derivation.json, "operation": .string(notchOperation),
      "mode": .string(mode.description),
    ])
  case .failure(let r):
    return .object([
      "applied": .bool(false), "refusal": .string(r.code), "reason": .string(r.message),
      "mode": .string(mode.description),
    ])
  }
}
