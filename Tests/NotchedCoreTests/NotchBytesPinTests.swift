// The notch sample plan and the observer reduction of a notch session, pinned byte for byte: hole support goes into the
// same functions, and a notch's plan and profile must come out as they did before it.
import Foundation
@_spi(Testing) import NotchedCore
import Testing

@Suite(.serialized) struct NotchBytesPinTests {
  /// SHA-256 of the session header's canonical JSON (the plan, the start contour, the key) for `ObserverRig.start`.
  static let planDigest = "sha256:1476fb205b932585938f345b1ffdb06b16c03cf6a607979c299f80d8e3bd32cb"
  /// SHA-256 of the observer profile's file bytes for session seed 1, with this library's version text and the
  /// profile's own digest value (which covers the version) replaced, so a version bump alone does not move the pin.
  static let profileDigest = "sha256:ac126409f7452278c85ae7906d2481092a2411ef423109cf074a08dbb8cd7d0b"

  @Test func notchPlanAndReductionKeepTheirBytes() throws {
    let header = try ObserverRig.header(seed: 1, tool: "pin")
    let plan = SHA256.hash(try ObserverRun(header: header).headerLine()).prefixed
    #expect(plan == Self.planDigest)
    let profile = try #require(try reduceObserverLogs([ObserverRig.log(seed: 1, tool: "pin")]).profile)
    let text = String(decoding: try profile.fileBytes(), as: UTF8.self)
      .replacingOccurrences(of: Notched.version, with: "VERSION")
      .replacingOccurrences(
        of: #""digest": "sha256:[0-9a-f]{64}""#, with: #""digest": "DIGEST""#, options: .regularExpression)
    let digest = SHA256.hash(Array(text.utf8)).prefixed
    #expect(digest == Self.profileDigest)
  }
}
