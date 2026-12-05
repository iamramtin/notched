// The Markdown form of a `ModelCoverage`: the text `docs/coverage.md` holds. LF line ends, one final newline, no date of
// run, no path, no host data: the same inputs always give the same bytes.

extension ModelCoverage {
  /// The publisher whose pages count as first-hand: a value cited only to another single source is marked unverified.
  public static let firstPartyPublisher = "Apple Support"

  /// The coverage as a Markdown document.
  public var markdown: String {
    // The schema refuses line breaks in text fields; a catalogue built in code is held to the same line here.
    func oneLine(_ text: String) -> String {
      text.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "\r", with: " ")
    }
    func cell(_ text: String) -> String { oneLine(text).replacingOccurrences(of: "|", with: "\\|") }
    func table(_ header: [String], _ body: [[String]]) -> [String] {
      func line(_ cells: [String]) -> String { "| " + cells.map(cell).joined(separator: " | ") + " |" }
      return [line(header), line(header.map { _ in "---" })] + body.map(line)
    }
    func number(_ id: String) -> String {
      "[\((catalogue.sources.firstIndex { $0.id == id } ?? -1) + 1)]"
    }
    // A value that rests on one source other than Apple's own pages is marked: one review is not a verification.
    func refs(_ label: String, _ ids: [String]) -> String {
      let text = "\(label) " + ids.map(number).joined(separator: ", ")
      let publisher = ids.count == 1 ? catalogue.source(ids[0])?.publisher : nil
      guard let publisher, publisher != ModelCoverage.firstPartyPublisher else { return text }
      return text + " (unverified)"
    }
    func profileCells(_ p: ProfileSummary?) -> [String] {
      guard let p else { return ["none", "-", "-"] }
      return ["`\(p.id)` (\(p.status.rawValue))", p.scope.rawValue, p.kind.rawValue]
    }
    func recordCells(_ r: RecordCounts) -> [String] { [String(r.records), String(r.osBuilds), String(r.modes)] }

    var out: [String] = [
      "# Model coverage", "",
      "Which catalogued Mac models have profiles and records. The committed copy of this file is the output of "
        + "`notched coverage --markdown --records records`, run at the repository root for the published catalogue and "
        + "profiles; regenerate it instead of editing it.",
      "",
      "Catalogue digest: `\(catalogueDigest)`. Profiles read: \(profileCount). Records read: \(recordCount).", "",
    ]
    let header: [String] = [
      "Model", "Identifier", "Panel (catalogue)", "Expected kind", "Records", "OS builds", "Modes", "Best profile",
      "Scope", "Profile kind", "Sources",
    ]
    func row(_ r: ModelCoverage.Row) -> [String] {
      let m = r.model
      var sources: [String] = [refs("identifier", m.identifierSources)]
      if let p = m.panel { sources.append(refs("panel", p.sources)) }
      if let e = m.expectedCutout { sources.append(refs("kind", e.sources)) }
      let panel: String = m.panel.map { "\($0.width) × \($0.height)" } ?? "not sourced"
      let kind: String = m.expectedCutout?.kind.rawValue ?? "not sourced"
      var cells: [String] = [m.name, "`\(m.modelIdentifier)`", panel, kind]
      cells += recordCells(r.records)
      cells += profileCells(r.profile)
      cells.append(sources.joined(separator: "; "))
      return cells
    }
    out += table(header, rows.map(row))
    out += [
      "",
      "Panel (catalogue) and Expected kind are documentary: they come from the cited sources, are absent where no "
        + "source gives them (`not sourced`), and decide nothing about geometry. Expected kind `none` is a source "
        + "stating that the display has no cut-out. In Sources, `(unverified)` marks a value that rests on one source "
        + "other than Apple Support.",
      "",
      "Records, OS builds, and Modes count distinct record ids, distinct OS builds, and distinct modes among the records "
        + "read for the model. A record holds no device identity, so devices are never counted. Best profile is the most "
        + "trusted profile for the model with its status; Scope and Profile kind are that profile's own, and `-` means "
        + "no profile. Profile kind is read from the profile, never from Expected kind.",
      "", "## Not matching the catalogue", "",
    ]
    if uncatalogued.isEmpty {
      out.append("None.")
    } else {
      out += table(
        [
          "Identifier", "Panel (profiles and records)", "Reason", "Records", "OS builds", "Modes", "Best profile",
          "Scope", "Profile kind",
        ],
        uncatalogued.map { u in
          ["`\(u.modelIdentifier)`", "\(u.panelWidth) × \(u.panelHeight)", u.reason.rawValue] + recordCells(u.records)
            + profileCells(u.profile)
        })
    }
    out += ["", "## Sources", ""]
    for (i, s) in catalogue.sources.enumerated() {
      var parts = ["\(s.publisher), \(s.title)", "Cited for: \(s.supports)"]
      if let reference = s.reference { parts.append("Where: \(reference)") }
      if let dated = s.dated { parts.append("Dated \(dated)") }
      parts.append("Read \(s.read)")
      parts.append("<\(s.url)>")
      if let quote = s.quote { parts.append("Quote: \u{201C}\(quote)\u{201D}") }
      out.append("\(i + 1). " + oneLine(parts.joined(separator: ". ")) + ".")
    }
    return out.joined(separator: "\n") + "\n"
  }
}
