// The gate between a profile and anything that presents its geometry as the real outline.

/// A profile at `measured` or better. The only way to get one is `authoritative(_:)`, so code that composites or
/// publishes geometry as real can require this type and never see a `reported` or `seed` profile.
public struct AuthoritativeProfile: Equatable, Sendable {
  public let profile: Profile
  public var status: ProfileStatus { profile.status }
  fileprivate init(_ profile: Profile) { self.profile = profile }
}

/// `profile` as authoritative, or why not: a profile error naming its status.
public func authoritative(_ profile: Profile) -> Result<AuthoritativeProfile, NotchedError> {
  guard profile.status.isAuthoritative else {
    return .failure(
      NotchedError(
        .profile,
        "profile \(profile.id) has status \(profile.status.rawValue); measured or better is needed to present it as the real outline"
      ))
  }
  return .success(AuthoritativeProfile(profile))
}
