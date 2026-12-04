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
    libraryVersion = Notched.version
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
    throw NotchedError(.profile, "profile \(profile.id): digest does not match its content; seal it before deriving")
  }
}

/// A display's notch seed file holds a notch: a hole is read from its own file (`seedFileName` of kind hole), and a
/// profile with no cut-out has no contour to seed from. Throws a `profile` error naming the kind.
public func requireNotchSeed(_ profile: Profile) throws {
  let kind = profile.resolvedCutout.kind
  guard kind == .notch else {
    throw NotchedError(
      .profile,
      "profile \(profile.id) has cutout kind \(kind.rawValue): a notch seed file holds a notch; a hole seed is read from its own `.hole.json` file"
    )
  }
}

/// The derivation needs a contour: a cut-out of kind none has none. Throws a `profile` error naming the cause.
public func requireContour(_ profile: Profile) throws {
  if profile.resolvedCutout.kind == .noCutout {
    throw NotchedError(.profile, "profile \(profile.id) has cutout kind none: it has no contour")
  }
  if profile.contour.isEmpty { throw NotchedError(.profile, "profile \(profile.id) has no contour") }
}
