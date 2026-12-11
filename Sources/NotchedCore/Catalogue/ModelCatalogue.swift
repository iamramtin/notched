// ModelCatalogue: a list of Mac models with what cited sources say about each (`model-catalogue/1`). Documentary,
// never geometry: it shares no Swift type with `Profile` or `ReportedGeometry`, and nothing that presents an outline
// reads it. A value without a cited source is absent.

/// A list of Mac models with what cited sources say about each: documentary, never geometry.
public struct ModelCatalogue: Equatable, Sendable {
  public static let schemaName = "model-catalogue/1"

  /// A published page, article, or document the models cite.
  public struct Source: Equatable, Sendable {
    public let id: String
    public let publisher: String
    public let title: String
    /// When the source was published, as the source gives it: free text. Absent when the source prints no date.
    public let dated: String?
    /// The day the source was read, `YYYY-MM-DD`.
    public let read: String
    /// What the source is cited for.
    public let supports: String
    /// Where in the source: a section or page.
    public let reference: String?
    /// Where the source was read: an `https://` address.
    public let url: String
    /// The words of the source that carry the cited value, verbatim.
    public let quote: String?

    public init(
      id: String, publisher: String, title: String, dated: String?, read: String, supports: String,
      reference: String? = nil, url: String, quote: String? = nil
    ) {
      self.id = id
      self.publisher = publisher
      self.title = title
      self.dated = dated
      self.read = read
      self.supports = supports
      self.reference = reference
      self.url = url
      self.quote = quote
    }
  }

  /// The native resolution a source gives for a model's panel, pixels.
  public struct Panel: Equatable, Sendable {
    public let width: Int
    public let height: Int
    /// Ids of `sources`, sorted.
    public let sources: [String]

    public init(width: Int, height: Int, sources: [String]) {
      self.width = width
      self.height = height
      self.sources = sources
    }
  }

  /// The kind of cut-out the cited sources describe. Documentary: never an input to geometry.
  public struct ExpectedCutout: Equatable, Sendable {
    public let kind: CutoutKind
    /// Ids of `sources`, sorted.
    public let sources: [String]

    public init(kind: CutoutKind, sources: [String]) {
      self.kind = kind
      self.sources = sources
    }
  }

  public struct Model: Equatable, Sendable {
    public let modelIdentifier: String
    public let name: String
    /// Ids of `sources` that give the identifier, sorted.
    public let identifierSources: [String]
    /// Nil when no cited source gives the panel.
    public let panel: Panel?
    /// Nil when no cited source states the kind.
    public let expectedCutout: ExpectedCutout?

    public init(
      modelIdentifier: String, name: String, identifierSources: [String], panel: Panel? = nil,
      expectedCutout: ExpectedCutout? = nil
    ) {
      self.modelIdentifier = modelIdentifier
      self.name = name
      self.identifierSources = identifierSources
      self.panel = panel
      self.expectedCutout = expectedCutout
    }
  }

  public let sources: [Source]
  public let models: [Model]

  public init(sources: [Source], models: [Model]) {
    self.sources = sources
    self.models = models
  }

  /// The source with `id`; nil when none is defined.
  public func source(_ id: String) -> Source? { sources.first { $0.id == id } }

  /// The model for `identifier`; nil when it is not catalogued.
  public func model(_ identifier: String) -> Model? { models.first { $0.modelIdentifier == identifier } }

  /// The ids of the sources that state `identifier` has no cut-out; nil unless the model is catalogued with an
  /// expected cut-out of kind `none`. Documentary: a display that reports a cut-out is never overruled by it.
  public func noCutoutSources(for identifier: String) -> [String]? {
    guard let expected = model(identifier)?.expectedCutout, expected.kind == .noCutout else { return nil }
    return expected.sources
  }
}

// MARK: JSON

extension ModelCatalogue {
  /// The catalogue as JSON. A value that is absent has no key.
  public var json: JSONValue {
    func ids(_ x: [String]) -> JSONValue { .array(x.map(JSONValue.string)) }
    func model(_ m: Model) -> JSONValue {
      var o: [String: JSONValue] = [
        "modelIdentifier": .string(m.modelIdentifier), "name": .string(m.name),
        "identifierSources": ids(m.identifierSources),
      ]
      if let p = m.panel {
        o["panel"] = .object(["width": .integer(p.width), "height": .integer(p.height), "sources": ids(p.sources)])
      }
      if let e = m.expectedCutout {
        o["expectedCutout"] = .object(["kind": .string(e.kind.rawValue), "sources": ids(e.sources)])
      }
      return .object(o)
    }
    return .object([
      "schema": .string(Self.schemaName), "sources": .array(sources.map(\.json)), "models": .array(models.map(model)),
    ])
  }

  /// The file form: pretty canonical JSON, ending in a newline.
  public func fileBytes() throws -> [UInt8] { try json.canonicalPretty() }

  /// `sha256:` and the hex SHA-256 of the file form: what a valid catalogue's file bytes hash to, since a valid file is
  /// in canonical form.
  public func digest() throws -> String { SHA256.hash(try fileBytes()).prefixed }

  /// Decodes a document that conforms to the schema. Does not check the named rules; see `validateModelCatalogue`.
  /// Throws `file`.
  public static func decode(_ v: JSONValue) throws -> ModelCatalogue {
    func fail(_ what: String) -> NotchedError { NotchedError(.file, "catalogue: \(what)") }
    func str(_ x: JSONValue?, _ what: String) throws -> String {
      guard let s = x?.stringValue else { throw fail("\(what) is not a string") }
      return s
    }
    func optStr(_ x: JSONValue?, _ what: String) throws -> String? {
      guard let x else { return nil }
      return try str(x, what)
    }
    func int(_ x: JSONValue?, _ what: String) throws -> Int {
      guard let i = x?.intValue else { throw fail("\(what) is not an integer") }
      return i
    }
    func ids(_ x: JSONValue?, _ what: String) throws -> [String] {
      guard let a = x?.arrayValue else { throw fail("\(what) is not an array") }
      return try a.enumerated().map { try str($1, "\(what)[\($0)]") }
    }
    guard v["schema"]?.stringValue == schemaName else { throw fail("schema is not \(schemaName)") }
    guard let rawSources = v["sources"]?.arrayValue else { throw fail("sources is not an array") }
    guard let rawModels = v["models"]?.arrayValue else { throw fail("models is not an array") }
    let sources = try rawSources.enumerated().map { i, s in
      Source(
        id: try str(s["id"], "sources[\(i)].id"), publisher: try str(s["publisher"], "sources[\(i)].publisher"),
        title: try str(s["title"], "sources[\(i)].title"), dated: try optStr(s["dated"], "sources[\(i)].dated"),
        read: try str(s["read"], "sources[\(i)].read"), supports: try str(s["supports"], "sources[\(i)].supports"),
        reference: try optStr(s["reference"], "sources[\(i)].reference"),
        url: try str(s["url"], "sources[\(i)].url"),
        quote: try optStr(s["quote"], "sources[\(i)].quote"))
    }
    let models = try rawModels.enumerated().map { i, m -> Model in
      var panel: Panel?
      if let p = m["panel"] {
        panel = Panel(
          width: try int(p["width"], "models[\(i)].panel.width"),
          height: try int(p["height"], "models[\(i)].panel.height"),
          sources: try ids(p["sources"], "models[\(i)].panel.sources"))
      }
      var expected: ExpectedCutout?
      if let e = m["expectedCutout"] {
        let text = try str(e["kind"], "models[\(i)].expectedCutout.kind")
        guard let kind = CutoutKind(rawValue: text) else { throw fail("models[\(i)].expectedCutout.kind is \(text)") }
        expected = ExpectedCutout(kind: kind, sources: try ids(e["sources"], "models[\(i)].expectedCutout.sources"))
      }
      return Model(
        modelIdentifier: try str(m["modelIdentifier"], "models[\(i)].modelIdentifier"),
        name: try str(m["name"], "models[\(i)].name"),
        identifierSources: try ids(m["identifierSources"], "models[\(i)].identifierSources"), panel: panel,
        expectedCutout: expected)
    }
    return ModelCatalogue(sources: sources, models: models)
  }
}

extension ModelCatalogue.Source {
  /// The source as JSON. A value that is absent has no key.
  public var json: JSONValue {
    var o: [String: JSONValue] = [
      "id": .string(id), "publisher": .string(publisher), "title": .string(title), "read": .string(read),
      "supports": .string(supports), "url": .string(url),
    ]
    if let dated { o["dated"] = .string(dated) }
    if let reference { o["reference"] = .string(reference) }
    if let quote { o["quote"] = .string(quote) }
    return .object(o)
  }
}
