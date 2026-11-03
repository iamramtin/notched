// Derived artefacts: pure functions of a profile. Each returns a Derivation naming the profile, by id and digest,
// and the operation and parameters that produced it, so any artefact can be traced and regenerated.

/// How a derived artefact was made.
public struct Derivation: Equatable, Sendable {
  public let profileID: String
  public let profileDigest: String
  /// Operation name and version, such as `coverage-raster/1`.
  public let operation: String
  public let parameters: [String: JSONValue]
  public let libraryVersion: String

  public init(profile: Profile, operation: String, parameters: [String: JSONValue]) {
    profileID = profile.id
    profileDigest = profile.digest
    self.operation = operation
    self.parameters = parameters
    libraryVersion = NotchAtlas.version
  }

  public var json: JSONValue {
    .object([
      "profileID": .string(profileID), "profileDigest": .string(profileDigest), "operation": .string(operation),
      "parameters": .object(parameters), "libraryVersion": .string(libraryVersion),
    ])
  }

  /// Whether this derivation was made from `profile` as it is now.
  public func matches(_ profile: Profile) -> Bool { profile.id == profileID && profile.digest == profileDigest }
}

/// The derivation needs a sealed profile: its digest must match its content.
func requireSealed(_ profile: Profile) throws {
  guard try profile.computedDigest() == profile.digest else {
    throw AtlasError(.profile, "profile \(profile.id): digest does not match its content; seal it before deriving")
  }
}
