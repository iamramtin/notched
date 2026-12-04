// Model catalogue validation: the schema, then the rules a schema cannot express.
import Foundation

/// The result of validating one catalogue document.
public struct CatalogueValidation: Equatable, Sendable {
  /// Schema violations, or the named semantic problems; empty when the catalogue is valid.
  public let problems: [String]
  /// The decoded catalogue when the document matched the schema.
  public let catalogue: ModelCatalogue?
  public var ok: Bool { problems.isEmpty }
}

/// Validates a catalogue document against `schema/model-catalogue.schema.json`, then the named rules:
/// - `duplicate-source`: a source id is defined twice;
/// - `duplicate-identifier`: a model identifier is listed twice;
/// - `unknown-source`: a model cites a source id that `sources` does not define;
/// - `unused-source`: a source is cited by no model;
/// - `sources-unsorted`: `sources` or a list of source ids is not in byte order with each id once.
///
/// `not-canonical` (the bytes differ from the canonical pretty form) needs the bytes: see
/// `validateModelCatalogue(bytes:)`.
public func validateModelCatalogue(_ document: JSONValue) -> CatalogueValidation {
  let violations: [SchemaViolation]
  do {
    violations = try JSONSchema(try JSONValue.parse(modelCatalogueSchemaText)).validate(document)
  } catch {
    return CatalogueValidation(problems: ["the model-catalogue schema cannot be read: \(error)"], catalogue: nil)
  }
  guard violations.isEmpty else {
    return CatalogueValidation(problems: violations.map(\.description), catalogue: nil)
  }
  let catalogue: ModelCatalogue
  do {
    catalogue = try ModelCatalogue.decode(document)
  } catch {
    return CatalogueValidation(problems: ["\(error)"], catalogue: nil)
  }
  return CatalogueValidation(problems: catalogueProblems(catalogue), catalogue: catalogue)
}

/// `validateModelCatalogue` for the bytes of a file; a parse failure is a problem, and bytes that are not the
/// catalogue's canonical pretty form are `not-canonical`.
public func validateModelCatalogue(bytes: [UInt8]) -> CatalogueValidation {
  let document: JSONValue
  do {
    document = try JSONValue.parse(bytes)
  } catch let e as JSONParseError {
    return CatalogueValidation(problems: [e.description], catalogue: nil)
  } catch {
    return CatalogueValidation(problems: ["\(error)"], catalogue: nil)
  }
  var report = validateModelCatalogue(document)
  if let catalogue = report.catalogue, (try? catalogue.fileBytes()) != bytes {
    report = CatalogueValidation(
      problems: report.problems + [
        "not-canonical: the bytes differ from the canonical pretty form (sorted keys, two-space indent, one final newline)"
      ], catalogue: catalogue)
  }
  return report
}

/// The catalogue in the file at `path`, validated; a `file` error when it cannot be read or is not valid.
public func loadModelCatalogue(atPath path: String) throws -> ModelCatalogue {
  guard let data = FileManager.default.contents(atPath: path) else {
    throw NotchedError(.file, "cannot read \(path)")
  }
  return try modelCatalogue(bytes: [UInt8](data), named: path)
}

/// The catalogue in `bytes`, validated; a `file` error naming `name` and listing the first problems when it is not
/// valid.
public func modelCatalogue(bytes: [UInt8], named name: String) throws -> ModelCatalogue {
  let report = validateModelCatalogue(bytes: bytes)
  guard report.ok, let catalogue = report.catalogue else {
    throw NotchedError(
      .file,
      "\(name) is not a valid \(ModelCatalogue.schemaName) catalogue:\n"
        + report.problems.prefix(5).map { "  \($0)" }.joined(separator: "\n"))
  }
  return catalogue
}

private func catalogueProblems(_ c: ModelCatalogue) -> [String] {
  var out: [String] = []
  var defined = Set<String>()
  for s in c.sources where !defined.insert(s.id).inserted {
    out.append("duplicate-source: source \(s.id) is defined more than once")
  }
  if !isStrictlyAscending(c.sources.map(\.id)) {
    out.append("sources-unsorted: sources is not in byte order of id with each id once")
  }
  var listed = Set<String>()
  for m in c.models where !listed.insert(m.modelIdentifier).inserted {
    out.append("duplicate-identifier: model \(m.modelIdentifier) is listed more than once")
  }
  var cited = Set<String>()
  for m in c.models {
    let lists: [(String, [String])] =
      [("identifierSources", m.identifierSources)]
      + (m.panel.map { [("panel.sources", $0.sources)] } ?? [])
      + (m.expectedCutout.map { [("expectedCutout.sources", $0.sources)] } ?? [])
    for (field, ids) in lists {
      for id in ids {
        cited.insert(id)
        if !defined.contains(id) {
          out.append("unknown-source: \(m.modelIdentifier) \(field) cites \(id), which sources does not define")
        }
      }
      if !isStrictlyAscending(ids) {
        out.append("sources-unsorted: \(m.modelIdentifier) \(field) is not in byte order with each id once")
      }
    }
  }
  for s in c.sources where !cited.contains(s.id) {
    out.append("unused-source: source \(s.id) is cited by no model")
  }
  return out
}

private func isStrictlyAscending(_ ids: [String]) -> Bool {
  zip(ids, ids.dropFirst()).allSatisfy { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
}
