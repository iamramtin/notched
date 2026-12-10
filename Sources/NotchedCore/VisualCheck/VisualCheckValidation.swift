// Visual-check validation: the schema, then the rules a schema cannot express.

/// The result of validating one visual-check document.
public struct VisualCheckValidation: Equatable, Sendable {
  /// Schema violations, or the named semantic problems; empty when the record is valid.
  public let problems: [String]
  /// The decoded record when the document matched the schema.
  public let record: VisualCheck?
  public var ok: Bool { problems.isEmpty }
}

/// Validates a document against `schema/visual-check.schema.json`, then the named rules:
/// - `glow-not-for-judging`: a record of style `glow` marks no segment: every segment is `not-checked`;
/// - `segment-duplicate`: no segment is listed twice;
/// - `digest-mismatch`: the digest matches the canonical serialisation.
///
/// The schema also keeps `misfit` to a segment that does not fit.
public func validateVisualCheck(_ document: JSONValue) -> VisualCheckValidation {
  let violations: [SchemaViolation]
  do {
    violations = try JSONSchema(try JSONValue.parse(visualCheckSchemaText)).validate(document)
  } catch {
    return VisualCheckValidation(problems: ["the visual-check schema cannot be read: \(error)"], record: nil)
  }
  guard violations.isEmpty else {
    return VisualCheckValidation(problems: violations.map(\.description), record: nil)
  }
  let record: VisualCheck
  do {
    record = try VisualCheck.decode(document)
  } catch {
    return VisualCheckValidation(problems: ["\(error)"], record: nil)
  }
  return VisualCheckValidation(problems: semanticProblems(record), record: record)
}

/// `validateVisualCheck` for the bytes of a file; a parse failure is a problem.
public func validateVisualCheck(bytes: [UInt8]) -> VisualCheckValidation {
  do {
    return validateVisualCheck(try JSONValue.parse(bytes))
  } catch let e as JSONParseError {
    return VisualCheckValidation(problems: [e.description], record: nil)
  } catch {
    return VisualCheckValidation(problems: ["\(error)"], record: nil)
  }
}

/// The named rules alone, for a decoded record.
func semanticProblems(_ r: VisualCheck) -> [String] {
  var out: [String] = []
  if r.style == .glow, let marked = r.segments.first(where: { $0.result != .notChecked }) {
    out.append(
      "glow-not-for-judging: a glow record is not for judging, yet it marks \(marked.segment.rawValue) \(marked.result.rawValue)"
    )
  }
  var seen = Set<VisualCheckSegment>()
  for entry in r.segments where !seen.insert(entry.segment).inserted {
    out.append("segment-duplicate: the segment \(entry.segment.rawValue) is listed more than once")
  }
  do {
    let computed = try r.computedDigest()
    if computed != r.digest { out.append("digest-mismatch: digest is \(r.digest), the content hashes to \(computed)") }
  } catch {
    out.append("digest-mismatch: the record cannot be written in canonical form: \(error)")
  }
  return out
}
