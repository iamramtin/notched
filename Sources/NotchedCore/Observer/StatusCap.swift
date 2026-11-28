// What caps the status an observer reduction gives. The evidence decides the status it supports (`eligibleStatus`);
// each cap names a reason the profile is held lower, so a reader sees why and not only that.
import Foundation

/// Why observer evidence is held below the status it supports.
public enum StatusCapReason: String, Sendable, CaseIterable {
  /// The answers came from a simulated observer.
  case simulatedObserver = "simulated-observer"
  /// No photo verified the panel's subpixel layout, or no panel description was given.
  case subpixelLayoutUnverified = "subpixel-layout-unverified"
  /// The layout a photo verified is not `rgb-stripe` or `bgr-stripe`, or differs from the layout the logs assumed (a
  /// log with no named layout never matches).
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
/// - A photo-verified layout caps at `seed` too unless it is named `rgb-stripe` or `bgr-stripe` and is the layout every
///   log assumed; a log with no named layout (an evenly lit pixel, or format 1) always caps.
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
          "the panel's subpixel layout is not verified by a photo; a wrong stripe order can move a side edge by up to 0.24 px for BGR stripes, unseen by calibration (docs/measuring.md, Subpixel layout)"
      ))
    return caps
  }
  let assumed = Set(logs.map(\.header.subpixels.panelLayoutName))
  if !(["rgb-stripe", "bgr-stripe"].contains(layout.name) && assumed == [layout.name]) {
    let names = assumed.map { $0 ?? "no named layout" }.sorted().joined(separator: ", ")
    caps.append(
      StatusCap(
        reason: .subpixelLayoutMismatch, status: .seed,
        detail:
          "the logs assume \(names), the photo verifies \(layout.name); only rgb-stripe and bgr-stripe can lift the cap"
      ))
  }
  return caps
}
