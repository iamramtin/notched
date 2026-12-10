// VisualCheck: what one person saw when a profile's outline was drawn over the real display, as a sealed record
// (`visual-check-1`). It is an opinion about a profile, never a measurement: it names the profile by id and digest,
// shares no mutable state with it, and never changes or raises it. The record's API takes a `Profile` by value to read
// its id, digest, and key, and returns none.

/// How the outline was drawn for the check.
public enum VisualCheckStyle: String, Sendable, CaseIterable {
  /// A hairline edge to judge by.
  case crisp
  /// A soft edge. Not for judging: a glow record marks no segment (`glow-not-for-judging`).
  case glow
}

/// The parts of the outline a check speaks about.
public enum VisualCheckSegment: String, Sendable, CaseIterable {
  case topEdge = "top-edge"
  case shoulderLeft = "shoulder-left"
  case shoulderRight = "shoulder-right"
  case cutoutSideLeft = "cutout-side-left"
  case cutoutSideRight = "cutout-side-right"
  case cutoutBottom = "cutout-bottom"
  /// The ring round a hole cut-out.
  case cutoutRing = "cutout-ring"
  case cornerTopLeft = "corner-top-left"
  case cornerTopRight = "corner-top-right"
  case cornerBottomRight = "corner-bottom-right"
  case cornerBottomLeft = "corner-bottom-left"
}

extension VisualCheckSegment {
  /// Whether a profile with `cutout` can have this segment: the top edge and the four corners any profile has; the
  /// shoulders, sides, and bottom only a notch; the ring only a hole. This is the kind-based table; whether a corner is
  /// measured, or a notch's contour has a shoulder, is not asked here.
  func canBelong(to cutout: Cutout) -> Bool {
    switch self {
    case .topEdge, .cornerTopLeft, .cornerTopRight, .cornerBottomRight, .cornerBottomLeft: true
    case .shoulderLeft, .shoulderRight, .cutoutSideLeft, .cutoutSideRight, .cutoutBottom: cutout.kind == .notch
    case .cutoutRing: cutout.kind == .hole
    }
  }
}

public enum VisualCheckResult: String, Sendable, CaseIterable {
  case fits
  case doesNotFit = "does-not-fit"
  case notChecked = "not-checked"
}

/// How an edge that does not fit misses.
public enum VisualCheckMisfit: String, Sendable, CaseIterable {
  /// Unlit visible pixels lie between the drawn edge and the housing: the profile hides too much.
  case gap
  /// The line is missing or partly under the housing: the profile hides too little.
  case hidden
  /// Two separate lines lie with a dark row between them: the profile's edge doubles back, or runs 2 px or more from
  /// the housing in two places. Unequal brightness on two neighbouring rows at a fractional edge is a fit, not this.
  case doubled
  /// The drawn edge jumps along the housing.
  case step
}

/// What a person saw at one segment.
public struct VisualCheckEntry: Equatable, Sendable {
  public let segment: VisualCheckSegment
  public let result: VisualCheckResult
  /// Only a segment that does not fit has one, and not every such segment states it.
  public let misfit: VisualCheckMisfit?

  public init(segment: VisualCheckSegment, result: VisualCheckResult, misfit: VisualCheckMisfit? = nil) {
    self.segment = segment
    self.result = result
    self.misfit = misfit
  }
}

/// A visual check of one profile on one display, in one mode, on one OS build, by one person on one date.
public struct VisualCheck: Equatable, Sendable {
  public static let schemaName = "visual-check-1"

  /// The id of the profile that was drawn.
  public let profileID: String
  /// The digest of the profile that was drawn: the exact bytes the person looked at.
  public let profileDigest: String
  /// The display the check was made on.
  public let display: ProfileKey
  public let mode: Mode
  /// `25B78`: `kern.osversion`.
  public let osBuild: String
  /// A pseudonymous handle.
  public let handle: String
  /// YYYY-MM-DD.
  public let date: String
  public let style: VisualCheckStyle
  public let segments: [VisualCheckEntry]
  /// `sha256:` and the hex SHA-256 of the compact canonical JSON without this field.
  public let digest: String

  public struct Mode: Equatable, Sendable {
    /// The framebuffer, pixels.
    public let framebufferWidth: Int
    public let framebufferHeight: Int
    /// Whether the framebuffer is the panel's own size.
    public let native: Bool
    /// Framebuffer pixels per point.
    public let scale: Double

    public init(framebufferWidth: Int, framebufferHeight: Int, native: Bool, scale: Double) {
      self.framebufferWidth = framebufferWidth
      self.framebufferHeight = framebufferHeight
      self.native = native
      self.scale = scale
    }
  }

  /// A sealed record of a check of `profile`: its id, digest, and key are read and the profile is left as it was.
  /// - Throws: when the values cannot be written in canonical form.
  public init(
    of profile: Profile, mode: Mode, osBuild: String, handle: String, date: String, style: VisualCheckStyle,
    segments: [VisualCheckEntry]
  ) throws {
    self = try VisualCheck(
      profileID: profile.id, profileDigest: profile.digest, display: profile.key, mode: mode, osBuild: osBuild,
      handle: handle, date: date, style: style, segments: segments, digest: ""
    ).sealed()
  }

  init(
    profileID: String, profileDigest: String, display: ProfileKey, mode: Mode, osBuild: String, handle: String,
    date: String, style: VisualCheckStyle, segments: [VisualCheckEntry], digest: String
  ) {
    self.profileID = profileID
    self.profileDigest = profileDigest
    self.display = display
    self.mode = mode
    self.osBuild = osBuild
    self.handle = handle
    self.date = date
    self.style = style
    self.segments = segments
    self.digest = digest
  }

  /// Why the record does not belong to `profile`: a different id, digest, or display key (`profile-mismatch`), or a
  /// segment the profile cannot have (`segment-not-in-profile`: the ring for a notch, a notch's shoulders, sides, or
  /// bottom for a hole or for no cut-out). Empty when it does. Reads the profile and changes nothing: a record is
  /// attached to a profile by these fields, never by editing it.
  public func problems(against profile: Profile) -> [String] {
    var out: [String] = []
    if profileID != profile.id { out.append("profile-mismatch: the record is of \(profileID), not \(profile.id)") }
    if profileDigest != profile.digest {
      out.append("profile-mismatch: the record is of the profile with digest \(profileDigest), not \(profile.digest)")
    }
    if display != profile.key { out.append("profile-mismatch: the record's display is not the profile's display") }
    let cutout = profile.resolvedCutout
    for entry in segments where !entry.segment.canBelong(to: cutout) {
      out.append(
        "segment-not-in-profile: the record marks \(entry.segment.rawValue), which a profile with cut-out kind \(cutout.kind.rawValue) does not have"
      )
    }
    return out
  }

  /// Why the record does not belong to any of `profiles`, the profiles found for it. The profile with its id and digest
  /// is looked for first and then one with its id alone, so a record of an earlier digest is named
  /// `profile-mismatch` only when no profile has its digest; when no profile has its id, `profile-not-found`. Empty
  /// when the record belongs to the profile found.
  public func problems(among profiles: [Profile]) -> [String] {
    let named = profiles.filter { $0.id == profileID }
    guard let found = named.first(where: { $0.digest == profileDigest }) ?? named.first else {
      return ["profile-not-found: no profile with the id \(profileID) was found"]
    }
    return problems(against: found)
  }
}

// MARK: JSON

extension VisualCheck {
  /// The record as JSON, `digest` included.
  public var json: JSONValue {
    var o = jsonWithoutDigest
    o["digest"] = .string(digest)
    return .object(o)
  }

  private var jsonWithoutDigest: [String: JSONValue] {
    [
      "schema": .string(Self.schemaName),
      "profileId": .string(profileID),
      "profileDigest": .string(profileDigest),
      "display": .object([
        "modelIdentifier": .string(display.modelIdentifier), "panelWidth": .integer(display.panelWidth),
        "panelHeight": .integer(display.panelHeight), "displayVendor": .integer(display.displayVendor),
        "displayProduct": .integer(display.displayProduct),
      ]),
      "mode": .object([
        "framebufferWidth": .integer(mode.framebufferWidth), "framebufferHeight": .integer(mode.framebufferHeight),
        "native": .bool(mode.native), "scale": .number(mode.scale),
      ]),
      "osBuild": .string(osBuild),
      "handle": .string(handle),
      "date": .string(date),
      "style": .string(style.rawValue),
      "segments": .array(
        segments.map { e in
          var o: [String: JSONValue] = ["segment": .string(e.segment.rawValue), "result": .string(e.result.rawValue)]
          if let misfit = e.misfit { o["misfit"] = .string(misfit.rawValue) }
          return .object(o)
        }),
    ]
  }

  /// SHA-256 of the compact canonical serialisation without the `digest` field.
  public func computedDigest() throws -> String {
    SHA256.hash(try JSONValue.object(jsonWithoutDigest).canonicalCompact()).prefixed
  }

  /// The record as it serialises: every number at 0.001 resolution, and `digest` computed. What a file holds.
  func sealed() throws -> VisualCheck {
    let rounded = try VisualCheck.decode(
      JSONValue.parse(JSONValue.object(jsonWithoutDigest).canonicalCompact()), digest: "")
    return VisualCheck(
      profileID: rounded.profileID, profileDigest: rounded.profileDigest, display: rounded.display,
      mode: rounded.mode, osBuild: rounded.osBuild, handle: rounded.handle, date: rounded.date, style: rounded.style,
      segments: rounded.segments, digest: try rounded.computedDigest())
  }

  /// The file form: pretty canonical JSON, ending in a newline.
  public func fileBytes() throws -> [UInt8] { try json.canonicalPretty() }

  /// Decodes a document that conforms to the schema. Does not check the digest or the other rules; see
  /// `validateVisualCheck`. Throws `file`.
  public static func decode(_ v: JSONValue) throws -> VisualCheck {
    guard let digest = v["digest"]?.stringValue else { throw NotchedError(.file, "visual check: no digest") }
    return try decode(v, digest: digest)
  }

  private static func decode(_ v: JSONValue, digest: String) throws -> VisualCheck {
    func fail(_ what: String) -> NotchedError { NotchedError(.file, "visual check: \(what)") }
    func int(_ x: JSONValue?, _ what: String) throws -> Int {
      guard let i = x?.intValue else { throw fail("\(what) is not an integer") }
      return i
    }
    func str(_ x: JSONValue?, _ what: String) throws -> String {
      guard let s = x?.stringValue else { throw fail("\(what) is not a string") }
      return s
    }
    guard v["schema"]?.stringValue == schemaName else { throw fail("schema is not \(schemaName)") }
    let k = v["display"]
    let display = ProfileKey(
      modelIdentifier: try str(k?["modelIdentifier"], "display.modelIdentifier"),
      panelWidth: try int(k?["panelWidth"], "display.panelWidth"),
      panelHeight: try int(k?["panelHeight"], "display.panelHeight"),
      displayVendor: try int(k?["displayVendor"], "display.displayVendor"),
      displayProduct: try int(k?["displayProduct"], "display.displayProduct"))
    let m = v["mode"]
    guard let native = m?["native"]?.boolValue else { throw fail("mode.native is not a boolean") }
    guard let scale = m?["scale"]?.doubleValue else { throw fail("mode.scale is not a number") }
    guard let style = VisualCheckStyle(rawValue: try str(v["style"], "style")) else { throw fail("unknown style") }
    guard let items = v["segments"]?.arrayValue else { throw fail("segments is not a list") }
    let segments = try items.map { item -> VisualCheckEntry in
      guard let segment = VisualCheckSegment(rawValue: try str(item["segment"], "segment")) else {
        throw fail("unknown segment")
      }
      guard let result = VisualCheckResult(rawValue: try str(item["result"], "result")) else {
        throw fail("unknown result")
      }
      var misfit: VisualCheckMisfit?
      if let text = item["misfit"] {
        guard let parsed = text.stringValue.flatMap(VisualCheckMisfit.init(rawValue:)) else {
          throw fail("unknown misfit")
        }
        misfit = parsed
      }
      return VisualCheckEntry(segment: segment, result: result, misfit: misfit)
    }
    return VisualCheck(
      profileID: try str(v["profileId"], "profileId"), profileDigest: try str(v["profileDigest"], "profileDigest"),
      display: display,
      mode: Mode(
        framebufferWidth: try int(m?["framebufferWidth"], "mode.framebufferWidth"),
        framebufferHeight: try int(m?["framebufferHeight"], "mode.framebufferHeight"), native: native, scale: scale),
      osBuild: try str(v["osBuild"], "osBuild"), handle: try str(v["handle"], "handle"),
      date: try str(v["date"], "date"), style: style, segments: segments, digest: digest)
  }
}
