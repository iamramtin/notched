// What caps the status an observer reduction gives. The evidence decides the status it supports (`eligibleStatus`);
// each cap names a reason the profile is held lower, so a reader sees why and not only that.
import Foundation

/// Why observer evidence is held below the status it supports.
public enum StatusCapReason: String, Sendable, CaseIterable {
  /// The answers came from a simulated observer.
  case simulatedObserver = "simulated-observer"
  /// No photo verified the panel's subpixel layout, or no panel description was given.
  case subpixelLayoutUnverified = "subpixel-layout-unverified"
  /// The layout a photo verified differs from the layout the logs assumed.
  case subpixelLayoutMismatch = "subpixel-layout-mismatch"
}

/// A reason the status is held at or below `status`, with a sentence saying why.
public struct StatusCap: Equatable, Sendable {
  public let reason: StatusCapReason
  public let status: ProfileStatus
  public let detail: String

  public init(reason: StatusCapReason, status: ProfileStatus, detail: String) {
    self.reason = reason
    self.status = status
    self.detail = detail
  }

  public var json: JSONValue {
    .object(["reason": .string(reason.rawValue), "status": .string(status.rawValue), "detail": .string(detail)])
  }
}

/// The caps observer evidence places on a status; pure.
///
/// - A simulated log caps at `seed`.
/// - Without a panel description whose subpixel layout a photo verified, the cap is `seed`: a wrong stripe order moves
///   side edges by a systematic amount that calibration cannot see (docs/measuring.md, Subpixel layout).
/// - A photo-verified layout whose name differs from the layout any log assumed caps at `seed` too.
func observerStatusCaps(_ logs: [TrialLog], panel: PanelConstruction?) -> [StatusCap] {
  var caps: [StatusCap] = []
  if logs.contains(where: { $0.header.simulated }) {
    caps.append(
      StatusCap(
        reason: .simulatedObserver, status: .seed, detail: "the answers came from a simulated observer"))
  }
  guard let layout = panel?.subpixelLayout, case .photo = layout.verification else {
    caps.append(
      StatusCap(
        reason: .subpixelLayoutUnverified, status: .seed,
        detail:
          "the panel's subpixel layout is not verified by a photo; a wrong layout can move side edges by up to 0.39 px, unseen by calibration (docs/measuring.md, Subpixel layout)"
      ))
    return caps
  }
  let assumed = Set(logs.map { $0.header.subpixels.panelLayoutName ?? "uniform" })
  if assumed != [layout.name] {
    caps.append(
      StatusCap(
        reason: .subpixelLayoutMismatch, status: .seed,
        detail: "the logs assume \(assumed.sorted().joined(separator: ", ")), the photo verifies \(layout.name)"))
  }
  return caps
}
