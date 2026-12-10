// `notched doctor`: this Mac, the profile that applies to it, and what to do next, in plain words. One report type
// serves the text and the JSON, and it is built from a reported-geometry record, so it also runs on a record file
// anywhere. Matching a profile to a display is `Operations.matchingProfiles`, the code `identify` uses too.
import Foundation
import NotchedCore
import NotchedProfiles

/// What a display's cut-out is and how far to trust the answer, from the profile that applies and the model catalogue.
/// One rule for `doctor` and `identify`, so the command line and the MCP server say the same.
public struct CutoutAnswer: Equatable, Sendable {
  public let kind: CutoutKind
  /// A profile's status, `measured` for a model stated to have no cut-out, else `systemReported`.
  public let trust: String
  /// The catalogue's sources for a no-cut-out answer; empty otherwise.
  public let sources: [String]

  /// The answer for `key`. A display that reports a cut-out has the kind of its most trusted `profile`, or a
  /// `systemReported` notch. One that reports none has no cut-out: `measured` when a profile states none or the
  /// catalogue does for the model, `systemReported` otherwise.
  public init(key: ProfileKey, reportsCutout: Bool, profile: Profile?, catalogue: ModelCatalogue?) {
    if let profile, reportsCutout || profile.resolvedCutout.kind == .noCutout {
      kind = profile.resolvedCutout.kind
      trust = profile.resolvedCutout.kind == .noCutout ? "measured" : profile.status.rawValue
      sources = []
    } else if reportsCutout {
      kind = .notch
      trust = "systemReported"
      sources = []
    } else if let sources = catalogue?.noCutoutSources(for: key.modelIdentifier) {
      kind = .noCutout
      trust = "measured"
      self.sources = sources
    } else {
      kind = .noCutout
      trust = "systemReported"
      sources = []
    }
  }

  /// A model stated to have no cut-out: nothing to profile, so no profile is missing.
  public var isKnownNone: Bool { kind == .noCutout && trust == "measured" }

  public var json: JSONValue {
    .object([
      "kind": .string(kind.rawValue), "trust": .string(trust), "sources": .array(sources.map(JSONValue.string)),
    ])
  }
}

/// What `notched doctor` says about one display: where it is, which profile applies, and the one next step.
public struct DoctorReport: Equatable, Sendable {
  public let key: ProfileKey
  public let osVersion: String
  public let osBuild: String
  /// The rectangle macOS reports for the cut-out, in panel pixels; nil when it reports none.
  public let reportedRectangle: Rect<PanelPixels>?
  /// The most trusted profile for the display; nil when none matches.
  public let profile: Profile?
  /// The display's cut-out and how far to trust it.
  public let cutout: CutoutAnswer
  /// The top inset macOS reports, in points: the safe area under the top edge, 0 with no cut-out.
  public let safeAreaTop: Double

  /// The exit status of a command line that reports a Mac with no matching profile; 0 when one matches, and for a
  /// model stated to have no cut-out, which has no profile to find.
  public static let noProfileExitStatus: Int32 = 4

  public init(record: ReportedGeometry, profiles: [Profile], catalogue: ModelCatalogue? = BundledCatalogue.catalogue) {
    key = record.key
    osVersion = record.os.version
    osBuild = record.os.build
    reportedRectangle = record.cutoutRectangle
    profile = mostTrusted(profiles, for: record.key)
    cutout = CutoutAnswer(
      key: record.key, reportsCutout: record.cutoutRectangle != nil, profile: profile, catalogue: catalogue)
    safeAreaTop = record.safeAreaInsets.top
  }

  public var exitStatus: Int32 { profile == nil && !cutout.isKnownNone ? Self.noProfileExitStatus : 0 }

  /// What the profile's status is good for, in plain words.
  public var goodFor: String {
    if cutout.isKnownNone {
      return "No cut-out: the top edge is plain, the safe area under it is 0, and nothing needs measuring."
    }
    guard let profile else {
      return
        "The outline falls back to the rectangle macOS reports, which has square corners and is not the real shape; nothing here is measured."
    }
    switch profile.status {
    case .reported:
      return "Only what macOS reports: a rectangle, never the real outline."
    case .seed:
      return
        "A hand fit or other starting point: good for drawing near the notch by eye, not for an exact outline, a mask, or a screenshot copy."
    case .measured:
      return "One measured session: good for outlines and masks within its stated error."
    case .corroborated:
      return "Two sessions or methods agree: good for outlines and masks within the stated error."
    case .validated:
      return "Corroborated, with the method's error confirmed against a known shape: the strongest status."
    }
  }

  /// The one next step.
  public var next: String {
    if cutout.isKnownNone { return "Nothing: place content from the top edge, with no special case." }
    guard let profile else { return "Make a profile: docs/check-a-mac.md" }
    switch profile.status {
    case .reported, .seed: return "Measure it properly: docs/measuring.md"
    case .measured, .corroborated, .validated:
      return "Use it: notched export \(profile.id) --format svg-path"
    }
  }

  /// The plain-words report, four lines.
  public var text: String {
    let panel = "\(key.modelIdentifier), panel \(key.panelWidth)×\(key.panelHeight), macOS \(osVersion) (\(osBuild))"
    let profileLine =
      profile.map(Operations.profileLine)
      ?? (cutout.isKnownNone ? "none needed: no cut-out" : "none published for \(key.modelIdentifier)")
    return [
      "This Mac: \(panel)",
      "Profile: \(profileLine)",
      "Good for: \(goodFor)",
      "Next: \(next)",
    ].joined(separator: "\n")
  }

  /// `{"ok": true, "model", "panel", "os", "reportedRectangle", "cutout", "safeAreaTop", "profile", "goodFor", "next"}`.
  public var json: JSONValue {
    func rect(_ r: Rect<PanelPixels>) -> JSONValue {
      .object(["x": .number(r.x), "y": .number(r.y), "width": .number(r.width), "height": .number(r.height)])
    }
    let profileJSON: JSONValue =
      profile.map {
        .object(["id": .string($0.id), "digest": .string($0.digest)].merging(Operations.status($0)) { a, _ in a })
      } ?? .null
    return .object([
      "ok": .bool(true),
      "model": .string(key.modelIdentifier),
      "panel": .object(["width": .integer(key.panelWidth), "height": .integer(key.panelHeight)]),
      "os": .object(["version": .string(osVersion), "build": .string(osBuild)]),
      "reportedRectangle": reportedRectangle.map(rect) ?? .null,
      "cutout": cutout.json,
      "safeAreaTop": .number(safeAreaTop),
      "profile": profileJSON,
      "goodFor": .string(goodFor),
      "next": .string(next),
    ])
  }
}

extension Operations {
  /// The profiles of `profiles` for `key`, most trusted first: what `identify` lists under a display and `doctor`
  /// picks from.
  public static func matchingProfiles(for key: ProfileKey, in profiles: [Profile]) -> [Profile] {
    byTrust(profiles.filter { $0.key == key })
  }

  /// `profile ID: STATUS`, with `(not authoritative)` below `measured`: one profile on a line of `identify` and of
  /// `doctor`.
  public static func profileLine(_ p: Profile) -> String {
    "\(p.id): \(p.status.rawValue)\(p.status.isAuthoritative ? "" : " (not authoritative)")"
  }

  /// The catalogue in the file at `path`, else the published one; nil when the published copy is not valid.
  public static func catalogue(atPath path: String?) throws -> ModelCatalogue? {
    try path.map(loadModelCatalogue(atPath:)) ?? BundledCatalogue.catalogue
  }

  /// The report for `record` against `profiles` (published ones and the folders').
  public static func doctor(
    record: ReportedGeometry, profiles: [Profile], catalogue: ModelCatalogue? = BundledCatalogue.catalogue
  ) -> DoctorReport {
    DoctorReport(record: record, profiles: profiles, catalogue: catalogue)
  }
}
