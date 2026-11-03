// notchatlas: reads, validates, reduces, and exports display cut-out profiles. Needs no Screen Recording permission.
//
// Exit status: 0 ok, 1 failed, 2 usage. With --json, every command prints one JSON object, and failures print
// {"ok": false, "error": CODE, "message": TEXT} with CODE one of permission, display, profile, capture, encoder, file,
// timeout, or usage.
import ArgumentParser
import Foundation
import NotchAtlasCore

#if canImport(NotchAtlasMac)
  import NotchAtlasMac
#endif

@main
struct NotchAtlasCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "notchatlas",
    abstract: "Measured display cut-out geometry: profiles, validation, reduction, and export.",
    version: NotchAtlas.version,
    subcommands: [Identify.self, Show.self, Validate.self, Reduce.self, Export.self])

  /// Runs the command; parse errors exit 2, failures 1.
  static func main() {
    let json = CommandLine.arguments.contains("--json")
    let command: ParsableCommand
    do {
      command = try parseAsRoot()
    } catch {
      let code = exitCode(for: error)
      if code == .success {
        print(fullMessage(for: error))
        terminate(0)
      }
      fail(AtlasError(.usage, fullMessage(for: error)), json: json, status: 2)
    }
    do {
      var c = command
      try c.run()
    } catch let e as AtlasError {
      fail(e, json: json, status: e.code == .usage ? 2 : 1)
    } catch let e as MeasureError {
      fail(e.atlasError, json: json, status: e.atlasError.code == .usage ? 2 : 1)
    } catch let e as JSONParseError {
      fail(AtlasError(.file, e.description), json: json, status: 1)
    } catch let e as ExitCode {
      terminate(e.rawValue)
    } catch {
      // help, version, and parse errors, raised while running
      let code = exitCode(for: error)
      if code == .success {
        print(fullMessage(for: error))
        terminate(0)
      }
      fail(AtlasError(.usage, fullMessage(for: error)), json: json, status: 2)
    }
  }
}

/// The process's exit, outside any type, where `exit` would name ParsableCommand's own method.
func terminate(_ status: Int32) -> Never { exit(status) }

func fail(_ e: AtlasError, json: Bool, status: Int32) -> Never {
  if json {
    printJSON(e.json)
  } else {
    FileHandle.standardError.write(Data("notchatlas: \(e.message)\n".utf8))
  }
  exit(status)
}

func printJSON(_ v: JSONValue) {
  let bytes =
    (try? v.canonicalCompact()) ?? Array(#"{"ok":false,"error":"file","message":"unserialisable output"}"#.utf8)
  FileHandle.standardOutput.write(Data(bytes + [0x0a]))
}

func readFile(_ path: String) throws -> [UInt8] {
  guard let data = FileManager.default.contents(atPath: path) else { throw AtlasError(.file, "cannot read \(path)") }
  return [UInt8](data)
}

func writeOutput(_ bytes: [UInt8], to path: String?) throws {
  guard let path else {
    FileHandle.standardOutput.write(Data(bytes))
    return
  }
  do {
    try Data(bytes).write(to: URL(fileURLWithPath: path), options: .atomic)
  } catch {
    throw AtlasError(.file, "cannot write \(path): \(error.localizedDescription)")
  }
}

/// A profile file, validated; throws a profile error listing its problems when it is not valid.
func loadValidProfile(_ path: String) throws -> Profile {
  let report = try validateProfile(bytes: try readFile(path))
  guard report.ok, let p = report.profile else {
    throw AtlasError(.profile, "\(path) is not a valid profile: " + report.problems.prefix(5).joined(separator: "; "))
  }
  return p
}

func statusJSON(_ p: Profile) -> [String: JSONValue] {
  ["status": .string(p.status.rawValue), "authoritative": .bool(p.status.isAuthoritative)]
}

struct Identify: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "List the displays: model, panel, vendor, product, the notch macOS reports, and any matching profile.")

  @Option(help: "A directory of profiles to match against the displays.") var profiles: String?
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    #if canImport(NotchAtlasMac)
      let displays = MainActor.assumeIsolated { activeDisplayFacts() }
      guard !displays.isEmpty else { throw AtlasError(.display, "no active displays") }
      var known: [Profile] = []
      if let dir = profiles {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        for name in names.sorted() where name.hasSuffix(".json") {
          if let p = try? loadValidProfile((dir as NSString).appendingPathComponent(name)) { known.append(p) }
        }
      }
      var items: [JSONValue] = []
      var lines: [String] = []
      for d in displays {
        let matches = known.filter { $0.key == d.key }
        var o = d.json.objectValue!
        o["profiles"] = .array(
          matches.map {
            .object(["id": .string($0.id), "digest": .string($0.digest)].merging(statusJSON($0)) { a, _ in a })
          })
        items.append(.object(o))
        let k = d.key
        var line =
          "\(d.name) (\(d.displayID)\(d.isMain ? ", main" : "")): \(k.modelIdentifier), panel \(k.panelWidth)×\(k.panelHeight), "
          + "vendor \(k.displayVendor), product \(k.displayProduct), mode \(d.geometry.framebufferWidth)×\(d.geometry.framebufferHeight)"
        if let n = d.fingerprint.reportedNotch {
          line += ", reported notch \(n.width)×\(n.height) pt at (\(n.x), \(n.y))"
        }
        for m in matches {
          line += "\n  profile \(m.id): \(m.status.rawValue)\(m.status.isAuthoritative ? "" : " (not authoritative)")"
        }
        lines.append(line)
      }
      if json {
        printJSON(.object(["ok": .bool(true), "displays": .array(items)]))
      } else {
        print(lines.joined(separator: "\n"))
      }
    #else
      throw AtlasError(.display, "identify reads displays through macOS; it is not available on this platform")
    #endif
  }
}

struct Show: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Summarise a profile: key, status, errors, and shape.")

  @Argument(help: "A profile file.") var profile: String
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    let p = try loadValidProfile(profile)
    let xs = p.contour.map(\.x)
    let ys = p.contour.map(\.y)
    let bounds: JSONValue = .object([
      "x": .number(xs.min()!), "y": .number(ys.min()!), "width": .number(xs.max()! - xs.min()!),
      "height": .number(ys.max()! - ys.min()!),
    ])
    func opt(_ d: Double?) -> JSONValue { d.map(JSONValue.number) ?? .null }
    var o: [String: JSONValue] = [
      "ok": .bool(true), "id": .string(p.id), "digest": .string(p.digest), "scope": .string(p.scope.rawValue),
      "key": p.json["key"]!, "vertices": .integer(p.contour.count), "area": .number(signedArea(p.polygon)),
      "bounds": bounds, "coveragePixels": .integer(p.coverage?.count ?? 0),
      "error": p.json["error"]!, "parallax": p.json["parallax"]!, "observer": p.json["observer"]!,
      "alignment": .string(p.alignment.rawValue), "instrumentVerification": .string(p.instrumentVerification.rawValue),
      "methods": .array(p.measurements.map { .string($0.method.rawValue) }),
    ]
    o.merge(statusJSON(p)) { a, _ in a }
    if json {
      printJSON(.object(o))
      return
    }
    let e = p.error
    func f(_ d: Double?) -> String { d.map { String(format: "%.3f px", $0) } ?? "not measured" }
    print(
      """
      \(p.id)  \(p.digest)
      status: \(p.status.rawValue)\(p.status.isAuthoritative ? "" : " (not authoritative: never presented as the real outline)")
      key: \(p.key.modelIdentifier), panel \(p.key.panelWidth)×\(p.key.panelHeight), vendor \(p.key.displayVendor), product \(p.key.displayProduct)
      contour: \(p.contour.count) vertices, area \(String(format: "%.3f", signedArea(p.polygon))) px²
      error (95th percentile): straight \(f(e.contourMax95Straight)), corner \(f(e.contourMax95Corner)), coverage RMS \(e.coverageRMS.map { String(format: "%.3f", $0) } ?? "not measured")
      parallax: \(p.parallax.map { String(format: "d %.3f ± %.3f mm", $0.d, $0.sigma) } ?? "not measured")
      alignment: \(p.alignment.rawValue)
      Instrument verification: \(p.instrumentVerification.rawValue)\(p.measurements.contains { $0.method.isObserver } ? " (observer method)" : "")
      measurements: \(p.measurements.map { "\($0.method.rawValue) \($0.version) \($0.date) by \($0.contributor)" }.joined(separator: "; "))
      """)
    if let o = p.observer {
      let v = o.vernier.map { String(format: "%@ %+.3f px (spread %.3f)", $0.configuration, $0.bias.value, $0.sigma) }
      print("observer: \(o.handle); V0 bias \(v.joined(separator: ", "))")
      print(
        String(
          format: "M0: known = %.3f + %.3f × matched, largest bias %.3f", o.matching.offset, o.matching.gain,
          o.matching.maxBias))
      if let w = o.width { print(String(format: "width %.3f px (95%%: %.3f to %.3f)", w.value, w.lower, w.upper)) }
      if let c = o.centre { print(String(format: "centre %.3f px (95%%: %.3f to %.3f)", c.value, c.lower, c.upper)) }
      print("may corroborate: \(o.canCorroborate ? "yes" : "no")")
    }
  }
}

struct Validate: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Check profiles against the schema and the semantic rules, the digest included.")

  @Argument(help: "Profile files.") var profiles: [String]
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    var items: [JSONValue] = []
    var allOK = true
    for path in profiles {
      let report = try validateProfile(bytes: try readFile(path))
      allOK = allOK && report.ok
      var o: [String: JSONValue] = [
        "file": .string(path), "ok": .bool(report.ok), "problems": .array(report.problems.map(JSONValue.string)),
      ]
      if let p = report.profile { o.merge(statusJSON(p)) { a, _ in a } }
      items.append(.object(o))
      if !json {
        print("\(path): " + (report.ok ? "valid, status \(report.profile!.status.rawValue)" : "invalid"))
        for problem in report.problems { print("  \(problem)") }
      }
    }
    if json { printJSON(.object(["ok": .bool(allOK), "files": .array(items)])) }
    if !allOK { throw ExitCode(1) }
  }
}

struct Reduce: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Reduce evidence to a profile: observer trial logs (.jsonl), or a camera session file.",
    discussion: """
      Observer trial logs of one display reduce together: one log gives status measured, logs from two or more days
      may give corroborated. A camera session file names its photos relative to itself.
      """)

  @Argument(help: "Trial logs (.jsonl), or one camera session file.") var evidence: [String]
  @Option(name: .shortAndLong, help: "Where to write the profile; standard output when omitted.") var out: String?
  @Flag(help: "Print a JSON summary (the profile goes to --out).") var json = false

  func run() throws {
    guard let session = evidence.first else { throw AtlasError(.usage, "give trial logs or a session file") }
    if session.hasSuffix(".jsonl") { return try reduceLogs() }
    guard evidence.count == 1 else { throw AtlasError(.usage, "a camera session reduces one session file at a time") }
    let base = URL(fileURLWithPath: session).deletingLastPathComponent()
    let s = try Session.decode(try JSONValue.parse(try readFile(session)))
    let start = try loadValidProfile(base.appendingPathComponent(s.start).path)
    let load: EvidenceLoader = { name in
      let url = base.appendingPathComponent(name)
      #if canImport(NotchAtlasMac)
        return try loadEvidenceImage(url)
      #else
        let bytes = try readFile(url.path)
        return (bytes, try readPFM(bytes))
      #endif
    }
    let r = try reduceSession(s, startProfile: start, load: load)
    let bytes = try r.profile.fileBytes()
    if json {
      guard out != nil else { throw AtlasError(.usage, "--json needs --out for the profile") }
      try writeOutput(bytes, to: out)
      var o: [String: JSONValue] = [
        "ok": .bool(true), "id": .string(r.profile.id), "digest": .string(r.profile.digest),
        "evidenceDigest": .string(r.profile.evidenceDigest ?? ""), "error": r.profile.json["error"]!,
        "vertices": .integer(r.profile.contour.count), "fixedStations": .integer(r.fixedStations),
      ]
      o.merge(statusJSON(r.profile)) { a, _ in a }
      printJSON(.object(o))
    } else {
      try writeOutput(bytes, to: out)
    }
  }
}

extension Reduce {
  func reduceLogs() throws {
    let logs = try evidence.map { try TrialLog.parse(try readFile($0)) }
    let r = try reduceObserverLogs(logs)
    func interval(_ i: Interval?) -> JSONValue {
      i.map { .object(["value": .number($0.value), "lower": .number($0.lower), "upper": .number($0.upper)]) } ?? .null
    }
    var o: [String: JSONValue] = [
      "ok": .bool(r.profile != nil), "eligibleStatus": .string(r.eligibleStatus.rawValue), "trials": .integer(r.trials),
      "checks": .array(
        r.checks.map {
          .object([
            "name": .string($0.name), "passed": .bool($0.passed), "blocking": .bool($0.blocking),
            "detail": .string($0.detail),
          ])
        }),
      "width": interval(r.summary.width), "centre": interval(r.summary.centre),
      "lapseByBlock": .array(r.lapseByBlock.map(JSONValue.number)),
      "symmetry": .object([
        "chi2": .number(r.symmetry.chi2), "dof": .integer(r.symmetry.dof), "p": .number(r.symmetry.p),
      ]),
      "centred": .object(["z": .number(r.centred.z), "p": .number(r.centred.p)]),
    ]
    if let p = r.profile {
      o["id"] = .string(p.id)
      o["digest"] = .string(p.digest)
      o.merge(statusJSON(p)) { a, _ in a }
      if json {
        guard out != nil else { throw AtlasError(.usage, "--json needs --out for the profile") }
        try writeOutput(try p.fileBytes(), to: out)
        printJSON(.object(o))
        return
      }
      try writeOutput(try p.fileBytes(), to: out)
      if out != nil { printReport(r) }
      return
    }
    if json {
      printJSON(.object(o))
    } else {
      printReport(r)
    }
    let failed = r.checks.filter { $0.blocking && !$0.passed }.map(\.name).joined(separator: ", ")
    throw AtlasError(.profile, "no profile: blocking check failed: \(failed)")
  }

  func printReport(_ r: ObserverReport) {
    var lines = ["trials: \(r.trials); status the evidence supports: \(r.eligibleStatus.rawValue)"]
    if let w = r.summary.width {
      lines.append(String(format: "width %.3f px (95%%: %.3f to %.3f)", w.value, w.lower, w.upper))
    }
    if let c = r.summary.centre {
      lines.append(
        String(
          format: "centre %.3f px (95%%: %.3f to %.3f); centred on the panel: p %.3f", c.value, c.lower, c.upper,
          r.centred.p))
    }
    lines.append(String(format: "symmetry: χ² %.2f on %d, p %.3f", r.symmetry.chi2, r.symmetry.dof, r.symmetry.p))
    for c in r.checks { lines.append("\(c.passed ? "pass" : "FAIL") \(c.name): \(c.detail)") }
    FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
  }
}

struct Export: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Derive geometry from a profile: a coverage raster for a display mode, row spans, or an SVG path.")

  enum Format: String, ExpressibleByArgument, CaseIterable { case coverage, rows, svg }

  @Argument(help: "A profile file.") var profile: String
  @Option(help: "coverage, rows, or svg.") var format: Format
  @Option(help: "The framebuffer size for coverage, such as 3024x1964; the panel's own size when omitted.") var mode:
    String?
  @Option(name: .shortAndLong, help: "Where to write; standard output when omitted.") var out: String?

  func run() throws {
    let p = try loadValidProfile(profile)
    switch format {
    case .coverage:
      let m: DisplayMode
      if let mode {
        guard let parsed = DisplayMode(mode) else { throw AtlasError(.usage, "--mode \(mode): use WIDTHxHEIGHT") }
        m = parsed
      } else {
        m = DisplayMode(width: p.key.panelWidth, height: p.key.panelHeight)
      }
      let r = try coverageRaster(p, mode: m)
      let doc: JSONValue = .object([
        "derivation": r.derivation.json, "native": .bool(r.native),
        "bounds": .object([
          "x": .integer(r.bounds.x), "y": .integer(r.bounds.y), "width": .integer(r.bounds.width),
          "height": .integer(r.bounds.height),
        ]),
        "values": .array(r.values.map(JSONValue.number)), "resolution": .number(0.001),
        "status": .string(p.status.rawValue), "authoritative": .bool(p.status.isAuthoritative),
      ])
      try writeOutput(try doc.canonicalPretty(), to: out)
    case .rows:
      let r = try rowSpans(p)
      let doc: JSONValue = .object([
        "derivation": r.derivation.json, "status": .string(p.status.rawValue),
        "authoritative": .bool(p.status.isAuthoritative),
        "rows": .array(
          r.rows.map {
            .object([
              "row": .integer($0.row), "left": .number($0.left), "right": .number($0.right),
              "rowCoverage": .number($0.rowCoverage),
            ])
          }),
      ])
      try writeOutput(try doc.canonicalPretty(), to: out)
    case .svg:
      let svg = try svgPath(p)
      let meta = String(
        decoding: try JSONValue.object(["derivation": svg.derivation.json, "status": .string(p.status.rawValue)])
          .canonicalCompact(), as: UTF8.self
      )
      .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      let doc = svg.document.replacingOccurrences(of: "<path ", with: "<metadata>\(meta)</metadata>\n<path ")
      try writeOutput(Array(doc.utf8), to: out)
    }
  }
}
