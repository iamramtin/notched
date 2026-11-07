// The gate between a profile and anything that presents its geometry as the real outline.

/// A profile at `measured` or better, or a `seed` the caller allowed by name. The only way to get one is
/// `authoritative(_:allowSeed:)`, so code that composites or publishes geometry as real can require this type and never
/// see a `reported` profile or a seed it did not allow. `status` always says which it is.
public struct AuthoritativeProfile: Equatable, Sendable {
  public let profile: Profile
  public var status: ProfileStatus { profile.status }
  fileprivate init(_ profile: Profile) { self.profile = profile }
}

/// `profile` as authoritative, or why not: a profile error naming its status. A `seed` passes only with `allowSeed`,
/// and keeps its status.
public func authoritative(_ profile: Profile, allowSeed: Bool = false) -> Result<AuthoritativeProfile, NotchedError> {
  guard profile.status.isAuthoritative || (allowSeed && profile.status == .seed) else {
    return .failure(
      NotchedError(
        .profile,
        "profile \(profile.id) has status \(profile.status.rawValue); measured or better is needed to present it as the real outline"
      ))
  }
  return .success(AuthoritativeProfile(profile))
}
