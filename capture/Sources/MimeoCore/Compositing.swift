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
  /// The recording is scaled down to fit the codec, so its pixels are not the panel's.
  case scaledRecording

  public var code: String {
    switch self {
    case .turnedOff: return "off"
    case .noProfile: return "no-profile"
    case .notAuthoritative: return "not-authoritative"
    case .otherDisplay: return "other-display"
    case .unsealed: return "unsealed"
    case .outsideCapture: return "outside"
    case .scaledRecording: return "scaled"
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
    case .scaledRecording: return "the recording is scaled down to fit the codec, so its pixels are not the panel's"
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
  let mask = NotchMask(plan)
  return pixels.withUnsafeMutableBytes {
    mask.draw(into: $0.baseAddress!, bytesPerRow: bytesPerRow, width: width, height: height)
  }
}

/// A plan's coverage as 8-bit alpha over the part of the capture it covers: worked out once, then drawn into any
/// number of frames of that capture.
public struct NotchMask: Sendable {
  /// Where the mask lies, in the capture's own pixels.
  public let rect: PixelRect
  /// One alpha per pixel of `rect`, row by row.
  public let alpha: [UInt8]

  public init(rect: PixelRect, alpha: [UInt8]) {
    precondition(alpha.count == rect.width * rect.height, "one alpha per pixel")
    self.rect = rect
    self.alpha = alpha
  }

  public init(_ plan: NotchPlan) {
    let area = plan.raster.bounds.intersection(plan.capture)
    rect = PixelRect(
      x: area.x - plan.capture.x, y: area.y - plan.capture.y, width: max(0, area.width),
      height: max(0, area.height))
    var alpha = [UInt8](repeating: 0, count: rect.width * rect.height)
    if !area.isEmpty {
      for y in area.y..<area.maxY {
        for x in area.x..<area.maxX {
          alpha[(y - area.y) * rect.width + x - area.x] = UInt8((plan.raster.value(x: x, y: y) * 255).rounded())
        }
      }
    }
    self.alpha = alpha
  }

  /// Draws black over BGRA8 pixels at `base`, as `drawNotch` does. Returns how many pixels changed.
  @discardableResult
  public func draw(into base: UnsafeMutableRawPointer, bytesPerRow: Int, width: Int, height: Int) -> Int {
    let p = base.assumingMemoryBound(to: UInt8.self)
    var changed = 0
    for my in 0..<rect.height {
      let y = rect.y + my
      guard y >= 0, y < height else { continue }
      for mx in 0..<rect.width {
        let a = Int(alpha[my * rect.width + mx])
        let x = rect.x + mx
        guard a > 0, x >= 0, x < width else { continue }
        let o = y * bytesPerRow + x * 4
        for c in 0..<3 { p[o + c] = UInt8((Int(p[o + c]) * (255 - a) + 127) / 255) }
        changed += 1
      }
    }
    return changed
  }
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
