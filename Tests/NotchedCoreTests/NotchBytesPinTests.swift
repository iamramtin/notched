// The notch sample plan and the observer reduction of a notch session, pinned byte for byte: hole support goes into the
// same functions, and a notch's plan and profile must come out as they did before it.
import Foundation
@_spi(Testing) import NotchedCore
import Testing

@Suite(.serialized) struct NotchBytesPinTests {
  /// SHA-256 of the session header's canonical JSON (the plan, the start contour, the key) for `ObserverRig.start`.
  static let planDigest = "sha256:1476fb205b932585938f345b1ffdb06b16c03cf6a607979c299f80d8e3bd32cb"
  /// The version text that stands in for this library's version in the pinned profile, so a version bump alone does
  /// not move the pin.
  static let pinnedVersion = "0.0.0"
  /// SHA-256 of the observer profile's file bytes for session seed 1, sealed again with the library's version in its
  /// measurements replaced by `pinnedVersion`. The profile's own digest stays in the bytes and is pinned with them.
  static let profileDigest = "sha256:2deac13105d8f09ca367a43bce412e8b670f40f9f7c065e9671665d173ae549c"

  @Test func notchPlanAndReductionKeepTheirBytes() throws {
    let header = try ObserverRig.header(seed: 1, tool: "pin")
    let plan = SHA256.hash(try ObserverRun(header: header).headerLine()).prefixed
    #expect(plan == Self.planDigest)
    let profile = try #require(try reduceObserverLogs([ObserverRig.log(seed: 1, tool: "pin")]).profile)
    var fixed = profile
    fixed.measurements = fixed.measurements.map { m in
      var m = m
      if m.version == Notched.version { m.version = Self.pinnedVersion }
      return m
    }
    let digest = SHA256.hash(try fixed.sealed().fileBytes()).prefixed
    #expect(digest == Self.profileDigest)
  }
}
