// The edge check, as values: the options NotchFit's check mode reads, the choice of the profile to draw, the segments a
// person judges and the keys that mark them, the record that results, and the picture of the line. Nothing here
// touches AppKit, a display, or a profile file other than by the path it is given; the check never changes a profile.
import Foundation
import NotchedCore

// MARK: options

/// What `NotchFit.app --check` reads from its arguments.
///
///     --check [--profile ID|FILE] [--profiles DIR] [--checks DIR] [--style crisp|glow] [--seeds DIR] [--handle NAME]
public struct CheckOptions: Equatable, Sendable {
  /// Whether `--check` is among the arguments: the app runs the edge check instead of the fit.
  public var isCheck: Bool
  /// A profile file, or the id of a profile among the published ones and those in the folders.
  public var profile: String?
  /// A folder of profiles to choose from, besides the seeds folder and the published profiles.
  public var profiles: String?
  /// The folder a record is saved in, instead of `Application Support/Notched/checks`.
  public var checks: String?
  public var style: EdgeLineStyle
  /// The seeds folder to read, instead of the default.
  public var seeds: String?
  public var handle: String?

  /// - Throws: a `usage` error naming a `--style` that is neither `crisp` nor `glow`, or an option with no value.
  public init(arguments: [String]) throws {
    isCheck = arguments.contains("--check")
    func value(_ flag: String) throws -> String? {
      guard let i = arguments.firstIndex(of: flag) else { return nil }
      guard i + 1 < arguments.count, !arguments[i + 1].hasPrefix("--") else {
        throw NotchedError(.usage, "\(flag) needs a value")
      }
      return arguments[i + 1]
    }
    profile = try value("--profile")
    profiles = try value("--profiles")
    checks = try value("--checks")
    seeds = try value("--seeds")
    handle = try value("--handle")
    if let text = try value("--style") {
      guard let parsed = EdgeLineStyle(rawValue: text) else {
        throw NotchedError(.usage, "--style is \(text); use crisp or glow")
      }
      style = parsed
    } else {
      style = .crisp
    }
  }
}

// MARK: the profile

/// The profile the edge check draws for the display with `key`.
///
/// With `reference`, a file that exists is read and validated, and anything else is an id looked up among the profiles of
/// `folders` and the `published` ones; the profile must be for `key`. Without it, the most trusted profile for `key`
/// among the same, the folders first, and among equally trusted ones the newest. Nil when none matches: the check draws
/// nothing as a profile.
///
/// A `.previous.json` file in a folder is a copy of what a file replaced and is never chosen. Without `reference`, only a
/// profile whose cut-out matches the display is chosen: a notch when the display reports one (`displayHasNotch`), and
/// otherwise a hole or none, so the hole file beside a notch seed is not drawn on a notch display.
/// - Throws: a `profile` error when `reference` names no profile, an invalid one, or one for another display.
public func chooseCheckProfile(
  for key: ProfileKey, displayHasNotch: Bool, reference: String?, folders: [String], published: [Profile]
) throws -> Profile? {
  let found = folders.flatMap(currentProfiles(in:))
  let digests = Set(found.map(\.digest))
  let candidates = found + published.filter { !digests.contains($0.digest) }
  guard let reference else {
    return mostTrusted(candidates.filter { ($0.resolvedCutout.kind == .notch) == displayHasNotch }, for: key)
  }
  let chosen: Profile
  if FileManager.default.fileExists(atPath: reference) {
    chosen = try loadProfile(atPath: reference)
  } else if let byID = mostTrusted(candidates.filter { $0.id == reference }) {
    chosen = byID
  } else {
    throw NotchedError(.profile, "no profile file or id \(reference) among the published profiles or the folders")
  }
  guard chosen.key == key else {
    let k = chosen.key
    throw NotchedError(
      .profile,
      "profile \(chosen.id) is for \(k.modelIdentifier), panel \(k.panelWidth)×\(k.panelHeight); this display is \(key.modelIdentifier), panel \(key.panelWidth)×\(key.panelHeight)"
    )
  }
  return chosen
}

/// The valid profiles among the `.json` files of `folder` except the `.previous.json` copies, in file name order.
private func currentProfiles(in folder: String) -> [Profile] {
  let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
  return names.sorted().filter { $0.hasSuffix(".json") && !$0.hasSuffix(".previous.json") }.compactMap {
    try? loadProfile(atPath: (folder as NSString).appendingPathComponent($0))
  }
}

// MARK: segments

/// The segments of `image` a person judges, in the record's order: the top edge, the shoulders, the cut-out's sides and
/// bottom, and the corners the profile measures. A corner it does not measure is left out, because a verdict on it
/// says nothing about the profile; a hole's ring is `cutout-ring`, and the panel's own left, right, and bottom edges
/// have no name in a record.
public func checkSegments(of image: EdgeLineImage) -> [VisualCheckSegment] {
  let present = Set(image.segments.filter { !$0.unmeasured }.compactMap(\.name))
  return VisualCheckSegment.allCases.filter(present.contains)
}

// MARK: marking

/// A key the check reacts to.
public enum CheckKey: Equatable, Sendable {
  /// F: the segment fits.
  case fits
  /// N: the segment does not fit.
  case doesNotFit
  /// G, H, D, S: how a segment that does not fit misses.
  case gap, hidden, doubled, step
  /// Space: leave the segment not checked.
  case skip
  /// Backspace: one step back.
  case back
  /// Return: go on, and in the summary save.
  case confirm
  case escape
  case other

  var misfit: VisualCheckMisfit? {
    switch self {
    case .gap: .gap
    case .hidden: .hidden
    case .doubled: .doubled
    case .step: .step
    default: nil
    }
  }
}

/// What a key asks the window to do beyond redrawing.
public enum CheckEvent: Equatable, Sendable {
  case none
  /// Save the record.
  case save
  /// Close without saving.
  case close
}

/// Where a person is in the check, and what each segment has been marked.
public struct CheckMarking: Equatable, Sendable {
  public enum Phase: Equatable, Sendable {
    /// Looking at the line before marking.
    case looking
    /// Marking the segment at `index`: fits, does not fit, or skip.
    case marking
    /// The segment at `index` does not fit; a misfit key, or Return for none.
    case misfit
    /// Every segment is marked or skipped.
    case summary
  }

  /// The segments to judge, in order.
  public let segments: [VisualCheckSegment]
  /// Whether a person may judge by this line: false for glow, which marks nothing.
  public let judgeable: Bool
  public private(set) var phase = Phase.looking
  /// The segment being marked; meaningful in `marking` and `misfit`.
  public private(set) var index = 0
  private var results: [VisualCheckSegment: VisualCheckEntry] = [:]
  /// Esc was pressed once: the next Esc closes, any other key resumes.
  public private(set) var confirmingCancel = false

  public init(segments: [VisualCheckSegment], judgeable: Bool) {
    self.segments = segments
    self.judgeable = judgeable
  }

  /// The segment being marked, or nil outside `marking` and `misfit`.
  public var current: VisualCheckSegment? {
    (phase == .marking || phase == .misfit) && segments.indices.contains(index) ? segments[index] : nil
  }

  /// One entry per segment, in order: the mark given, or not checked.
  public var entries: [VisualCheckEntry] {
    segments.map { results[$0] ?? VisualCheckEntry(segment: $0, result: .notChecked) }
  }

  /// How many segments have a verdict, fits or does not fit.
  public var markedCount: Int { entries.filter { $0.result != .notChecked }.count }

  /// Applies a key.
  public mutating func press(_ key: CheckKey) -> CheckEvent {
    if confirmingCancel {
      if key == .escape { return .close }
      confirmingCancel = false
      return .none
    }
    if key == .escape {
      confirmingCancel = true
      return .none
    }
    switch phase {
    case .looking:
      guard key == .confirm else { break }
      // nothing is marked on a line that is not for judging, or when no segment applies
      if judgeable && !segments.isEmpty { phase = .marking } else { return .close }
    case .marking:
      switch key {
      case .fits:
        results[segments[index]] = VisualCheckEntry(segment: segments[index], result: .fits)
        advance()
      case .doesNotFit:
        results[segments[index]] = VisualCheckEntry(segment: segments[index], result: .doesNotFit)
        phase = .misfit
      case .skip:
        results[segments[index]] = nil
        advance()
      case .back:
        if index == 0 { phase = .looking } else { index -= 1 }
      default:
        break
      }
    case .misfit:
      if let misfit = key.misfit {
        results[segments[index]] = VisualCheckEntry(segment: segments[index], result: .doesNotFit, misfit: misfit)
        advance()
      } else if key == .confirm {
        advance()
      } else if key == .back {
        results[segments[index]] = nil
        phase = .marking
      }
    case .summary:
      if key == .confirm { return .save }
      if key == .back {
        index = max(0, segments.count - 1)
        phase = .marking
      }
    }
    return .none
  }

  private mutating func advance() {
    if index + 1 < segments.count {
      index += 1
      phase = .marking
    } else {
      phase = .summary
    }
  }

  /// The record of the check: `profile`'s id and digest, the display, the mode, the OS build, the handle, the date, the
  /// style, and every segment's mark. A line that is not for judging marks nothing, whatever was pressed. The profile is
  /// read and never changed.
  public func record(
    of profile: Profile, mode: VisualCheck.Mode, osBuild: String, handle: String, date: String, style: EdgeLineStyle
  ) throws -> VisualCheck {
    let marked = judgeable && style.forJudging
    return try VisualCheck(
      of: profile, mode: mode, osBuild: osBuild, handle: handle, date: date, style: style.visualCheckStyle,
      segments: marked ? entries : segments.map { VisualCheckEntry(segment: $0, result: .notChecked) })
  }
}

// MARK: words

extension VisualCheckSegment {
  /// A plain name for the screen: `top edge`, `cut-out, left side`, `bottom right corner`.
  public var spoken: String {
    switch self {
    case .topEdge: "top edge"
    case .shoulderLeft: "left shoulder"
    case .shoulderRight: "right shoulder"
    case .cutoutSideLeft: "cut-out, left side"
    case .cutoutSideRight: "cut-out, right side"
    case .cutoutBottom: "cut-out, bottom"
    case .cutoutRing: "ring round the hole"
    case .cornerTopLeft: "top left corner"
    case .cornerTopRight: "top right corner"
    case .cornerBottomRight: "bottom right corner"
    case .cornerBottomLeft: "bottom left corner"
    }
  }
}

extension VisualCheckMisfit {
  /// What the misfit looks like, for the key hints.
  public var seen: String {
    switch self {
    case .gap: "unlit pixels between the line and the housing"
    case .hidden: "the line is missing or under the housing"
    case .doubled: "two separate lines with a dark row between them"
    case .step: "the line jumps sideways"
    }
  }
}

/// What the check says about the style: crisp is judged, glow is not.
public func edgeCheckStyleLabel(_ style: EdgeLineStyle) -> String {
  style.forJudging
    ? "crisp line: one pixel, judge by this"
    : "glow: not for judging. A soft edge cannot be read to the pixel; nothing can be marked. Use crisp."
}

/// A named label for a corner the profile does not measure, to draw near it.
public struct UnmeasuredCornerLabel: Equatable, Sendable {
  public let corner: PanelCornerName
  public let text: String
  /// The panel's square corner the label belongs to, panel px.
  public let anchor: Point<PanelPixels>
}

/// The labels of the corners `image`'s profile does not measure, one each.
public func unmeasuredCornerLabels(of image: EdgeLineImage) -> [UnmeasuredCornerLabel] {
  PanelCornerName.allCases.filter { image.unmeasuredCorners.contains($0) }.map { name in
    let w = Double(image.width)
    let h = Double(image.height)
    let anchor: Point<PanelPixels>
    switch name {
    case .topLeft: anchor = Point(x: 0, y: 0)
    case .topRight: anchor = Point(x: w, y: 0)
    case .bottomRight: anchor = Point(x: w, y: h)
    case .bottomLeft: anchor = Point(x: 0, y: h)
    }
    return UnmeasuredCornerLabel(
      corner: name, text: "\(name.spoken) corner: not measured, drawn square and dashed; no verdict", anchor: anchor)
  }
}

// MARK: the picture

/// The colours of the check's picture, as sRGB bytes.
public enum EdgeCheckColour {
  /// The line.
  public static let line: [UInt8] = [255, 255, 255]
  /// The segment being marked: the fit's gold.
  public static let marked: [UInt8] = [0xe8, 0x96, 0x2e]
  /// A corner the profile does not measure, dashed.
  public static let unmeasured: [UInt8] = [0x9a, 0x9a, 0xa0]
}

/// How far an unmeasured corner's dashes reach along each panel edge, px, and the length of one dash and one gap.
public let edgeCheckDashReach = 64
public let edgeCheckDashLength = 4

/// RGBA bytes, row-major, one byte-pixel per panel pixel, opaque: the line on black. Partly covered pixels are the
/// line's colour scaled by its alpha, so a pixel half covered is half bright. The segment `highlight` names is drawn in
/// gold, and an unmeasured corner is drawn dashed in grey, within `edgeCheckDashReach` of the square corner.
public func edgeCheckPicture(_ image: EdgeLineImage, highlight: VisualCheckSegment? = nil) -> [UInt8] {
  let w = image.width
  let h = image.height
  var out = [UInt8](repeating: 0, count: w * h * 4)
  for i in 0..<w * h { out[i * 4 + 3] = 255 }
  let owners = highlight == nil ? [:] : segmentOwners(of: image)
  let dashed = image.unmeasuredCorners
  let reach = edgeCheckDashReach
  func dashedZone(_ x: Int, _ y: Int) -> Bool {
    for corner in dashed {
      let nearX = corner == .topLeft || corner == .bottomLeft ? x < reach : x >= w - reach
      let nearY = corner == .topLeft || corner == .topRight ? y < reach : y >= h - reach
      if nearX && nearY { return true }
    }
    return false
  }
  for y in 0..<h {
    for x in 0..<w {
      let a = Int(image.alpha[y * w + x])
      guard a > 0 else { continue }
      var colour = EdgeCheckColour.line
      var scale = a
      if dashedZone(x, y) {
        // dashes are cut along the line, so the pattern follows the pixel's position along it
        guard ((x + y) / edgeCheckDashLength) % 2 == 0 else { continue }
        colour = EdgeCheckColour.unmeasured
      } else if let highlight, let owner = owners[y * w + x], image.segments[owner].name == highlight {
        colour = EdgeCheckColour.marked
      }
      scale = min(255, scale)
      let i = (y * w + x) * 4
      for c in 0..<3 { out[i + c] = UInt8((Int(colour[c]) * scale + 127) / 255) }
    }
  }
  return out
}

/// The segment (an index into `image.segments`) each lit pixel belongs to: the only segment whose bounds hold it, or of
/// those that do, the one with the vertex nearest its centre.
func segmentOwners(of image: EdgeLineImage) -> [Int: Int] {
  var owners: [Int: Int] = [:]
  for y in 0..<image.height {
    for x in 0..<image.width where image.alpha[y * image.width + x] > 0 {
      var candidates: [Int] = []
      for (i, s) in image.segments.enumerated()
      where x >= s.bounds.x && x < s.bounds.maxX && y >= s.bounds.y && y < s.bounds.maxY {
        candidates.append(i)
      }
      guard !candidates.isEmpty else { continue }
      if candidates.count == 1 {
        owners[y * image.width + x] = candidates[0]
        continue
      }
      let cx = Double(x) + 0.5
      let cy = Double(y) + 0.5
      var best = candidates[0]
      var bestDistance = Double.infinity
      for i in candidates {
        for p in image.outline[image.segments[i].range] {
          let d = (p.x - cx) * (p.x - cx) + (p.y - cy) * (p.y - cy)
          if d < bestDistance {
            bestDistance = d
            best = i
          }
        }
      }
      owners[y * image.width + x] = best
    }
  }
  return owners
}

// MARK: saving

/// Writes `record` into `folder` as `<profile-id>.<date>.<handle>.check.json`, creating the folder, and returns the
/// file. The record is validated first. An earlier record is never replaced or removed: when the name is in use, the
/// file is `<profile-id>.<date>.<handle>.2.check.json`, then `.3`, and so on. Nothing else is written, and no profile is
/// touched.
/// - Throws: a `file` error naming the problem when the record does not validate or the file cannot be written.
public func saveCheckRecord(_ record: VisualCheck, in folder: URL) throws -> URL {
  let bytes = try record.fileBytes()
  let report = validateVisualCheck(bytes: bytes)
  guard report.ok else {
    throw NotchedError(.file, "the check record is not valid: " + report.problems.prefix(3).joined(separator: "; "))
  }
  do {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  } catch {
    throw NotchedError(.file, "cannot write in \(folder.path)")
  }
  // an earlier record is never replaced: a name in use takes the next free number
  let url = VisualCheckFolder.freeURL(for: record, in: folder)
  do {
    try Data(bytes).write(to: url, options: .withoutOverwriting)
  } catch {
    throw NotchedError(.file, "cannot write \(url.path)")
  }
  return url
}
