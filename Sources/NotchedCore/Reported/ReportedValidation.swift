// Reported geometry validation: the schema, then the rules a schema cannot express.

/// The result of validating one record document.
public struct ReportedValidation: Equatable, Sendable {
  /// Schema violations, or the named semantic problems; empty when the record is valid.
  public let problems: [String]
  /// The decoded record when the document matched the schema.
  public let record: ReportedGeometry?
  public var ok: Bool { problems.isEmpty }
}

/// How far a stored cut-out rectangle may lie from the one its other fields give, px: the record's own resolution.
private let rectangleTolerance = 0.0011

/// Validates a record document against `schema/reported-geometry.schema.json`, then the named rules:
/// - `areas-unpaired`: the two auxiliary areas are both present or both null;
/// - `native-mismatch`: `mode.native` is whether the framebuffer is the key's panel size;
/// - `id-mismatch`: `id` is the id the fields give;
/// - `rectangle-mismatch`: `cutoutRectangle` is the rectangle the frame, insets, and areas give (null when they give
///   none), to 0.001 px;
/// - `digest-mismatch`: the digest matches the canonical serialisation.
public func validateReportedGeometry(_ document: JSONValue) -> ReportedValidation {
  let violations: [SchemaViolation]
  do {
    violations = try JSONSchema(try JSONValue.parse(reportedGeometrySchemaText)).validate(document)
  } catch {
    return ReportedValidation(problems: ["the reported-geometry schema cannot be read: \(error)"], record: nil)
  }
  guard violations.isEmpty else {
    return ReportedValidation(problems: violations.map(\.description), record: nil)
  }
  let record: ReportedGeometry
  do {
    record = try ReportedGeometry.decode(document)
  } catch {
    return ReportedValidation(problems: ["\(error)"], record: nil)
  }
  return ReportedValidation(problems: semanticProblems(record), record: record)
}

/// `validateReportedGeometry` for the bytes of a file; a parse failure is a problem.
public func validateReportedGeometry(bytes: [UInt8]) -> ReportedValidation {
  do {
    return validateReportedGeometry(try JSONValue.parse(bytes))
  } catch let e as JSONParseError {
    return ReportedValidation(problems: [e.description], record: nil)
  } catch {
    return ReportedValidation(problems: ["\(error)"], record: nil)
  }
}

/// The named rules alone, for a decoded record.
func semanticProblems(_ r: ReportedGeometry) -> [String] {
  var out: [String] = []
  if (r.auxiliaryTopLeftArea == nil) != (r.auxiliaryTopRightArea == nil) {
    out.append("areas-unpaired: auxiliaryTopLeftArea and auxiliaryTopRightArea are both present or both null")
  }
  if r.mode.native != (r.mode.framebufferWidth == r.key.panelWidth && r.mode.framebufferHeight == r.key.panelHeight) {
    out.append(
      "native-mismatch: mode.native is \(r.mode.native), but the \(r.mode.framebufferWidth)×\(r.mode.framebufferHeight) framebuffer "
        + "and the \(r.key.panelWidth)×\(r.key.panelHeight) panel \(r.mode.framebufferWidth == r.key.panelWidth && r.mode.framebufferHeight == r.key.panelHeight ? "are" : "are not") the same size"
    )
  }
  let id = ReportedGeometry.derivedID(key: r.key, os: r.os, mode: r.mode)
  if r.id != id { out.append("id-mismatch: id is \(r.id), the fields give \(id)") }
  let derived = r.derivedCutoutRectangle
  if !sameRectangle(r.cutoutRectangle, derived) {
    func text(_ x: Rect<PanelPixels>?) -> String {
      x.map { "\($0.width)×\($0.height) px at (\($0.x), \($0.y))" } ?? "none"
    }
    out.append(
      "rectangle-mismatch: cutoutRectangle is \(text(r.cutoutRectangle)), the frame, insets, and areas give \(text(derived))"
    )
  }
  do {
    let computed = try r.computedDigest()
    if computed != r.digest { out.append("digest-mismatch: digest is \(r.digest), the content hashes to \(computed)") }
  } catch {
    out.append("digest-mismatch: the record cannot be written in canonical form: \(error)")
  }
  return out
}

private func sameRectangle(_ a: Rect<PanelPixels>?, _ b: Rect<PanelPixels>?) -> Bool {
  switch (a, b) {
  case (nil, nil): return true
  case (let a?, let b?):
    return abs(a.x - b.x) <= rectangleTolerance && abs(a.y - b.y) <= rectangleTolerance
      && abs(a.width - b.width) <= rectangleTolerance && abs(a.height - b.height) <= rectangleTolerance
  default: return false
  }
}
