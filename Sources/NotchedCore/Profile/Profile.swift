// Profile: one display cut-out, schema 0.3 (0.2 profiles still decode). See schema/profile.schema.json and docs/definition.md.

/// How far a profile's geometry can be trusted. Ordered: each level implies the ones before it.
public enum ProfileStatus: String, Sendable, CaseIterable, Comparable {
  /// Only what macOS reports: a rectangle, never the real outline.
  case reported
  /// A starting point: a probe on the panel, an imported mask, or any shape not measured by a validated method.
  case seed
  /// One session of a measurement method, with its error.
  case measured
  /// Two independent sessions or methods that agree within their errors.
  case corroborated
  /// Corroborated, and the method's error confirmed against an artefact of known shape.
  case validated

  private var rank: Int { ProfileStatus.allCases.firstIndex(of: self)! }
  public static func < (a: ProfileStatus, b: ProfileStatus) -> Bool { a.rank < b.rank }

  /// Whether geometry at this status may be presented as the real outline: `measured` or better.
  public var isAuthoritative: Bool { self >= .measured }
}

public enum ProfileScope: String, Sendable, CaseIterable {
  /// Holds for every unit of the model and panel.
  case model
  /// Measured on one unit only.
  case device
}

/// Which display a profile describes.
public struct ProfileKey: Equatable, Hashable, Sendable {
  public var modelIdentifier: String
  public var panelWidth: Int
  public var panelHeight: Int
  public var displayVendor: Int
  public var displayProduct: Int

  public init(modelIdentifier: String, panelWidth: Int, panelHeight: Int, displayVendor: Int, displayProduct: Int) {
    self.modelIdentifier = modelIdentifier
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    self.displayVendor = displayVendor
    self.displayProduct = displayProduct
  }
}

/// What macOS reported when the profile was made, for matching it to a display.
public struct Fingerprint: Equatable, Sendable {
  /// The reported notch in points from the display's top-left, y down; nil when macOS reports none.
  public var reportedNotch: Rect<DisplayPoints>?
  /// Framebuffer pixels per point in the mode it was read in.
  public var scale: Double

  public init(reportedNotch: Rect<DisplayPoints>?, scale: Double) {
    self.reportedNotch = reportedNotch
    self.scale = scale
  }
}

public struct ContourVertex: Equatable, Sendable {
  public var x: Double
  public var y: Double
  /// One standard deviation of the vertex's position along the contour normal, in panel pixels; nil when not measured,
  /// as for a hand fit.
  public var sigma: Double?

  public init(x: Double, y: Double, sigma: Double?) {
    self.x = x
    self.y = y
    self.sigma = sigma
  }

  public var point: Point<PanelPixels> { Point(x: x, y: y) }
}

public struct CoveragePixel: Equatable, Sendable {
  public var x: Int
  public var y: Int
  /// The fraction of the pixel occluded, 0 to 1.
  public var value: Double
  public var sigma: Double

  public init(x: Int, y: Int, value: Double, sigma: Double) {
    self.x = x
    self.y = y
    self.value = value
    self.sigma = sigma
  }
}

public struct ProfileError: Equatable, Sendable {
  public var contourMax95Straight: Double?
  public var contourMax95Corner: Double?
  public var coverageRMS: Double?

  public init(contourMax95Straight: Double? = nil, contourMax95Corner: Double? = nil, coverageRMS: Double? = nil) {
    self.contourMax95Straight = contourMax95Straight
    self.contourMax95Corner = contourMax95Corner
    self.coverageRMS = coverageRMS
  }
}

public struct Parallax: Equatable, Sendable {
  /// Depth of the occluding edge above the pixel plane, in millimetres.
  public var d: Double
  public var sigma: Double

  public init(d: Double, sigma: Double) {
    self.d = d
    self.sigma = sigma
  }
}

public enum MeasurementMethod: String, Sendable, CaseIterable {
  case reported
  case rowMask = "row-mask"
  case probe
  case edgeIntegration = "edge-integration"
  case photometry
  case observerVernier = "observer-vernier"
  case observerMatching = "observer-matching"
  /// A shape set by eye against the housing, with no camera and no reduction. Schema 0.3.
  case handFit = "hand-fit"

  /// Methods that reduce evidence to a measured contour.
  public var isReduction: Bool { [.edgeIntegration, .photometry, .observerVernier, .observerMatching].contains(self) }
  public var isObserver: Bool { self == .observerVernier || self == .observerMatching }
}

/// How the observer's line of sight was held square to the glass.
public enum Alignment: String, Sendable, CaseIterable {
  /// The open eye's reflection centred in a ring at the region measured, before each block.
  case reflection
  /// The head at a fixed, measured position.
  case fixed
  case none
}

/// What checked the measuring instrument itself: `none` for the observer method, whose only check is the observer's
/// own calibration against on-screen shapes of known geometry.
public enum InstrumentVerification: String, Sendable, CaseIterable {
  case none
  /// The method's error confirmed against a physical artefact of known shape.
  case artefact
}

/// A value with its 95% interval.
public struct Interval: Equatable, Sendable {
  public var value: Double
  public var lower: Double
  public var upper: Double
  public init(value: Double, lower: Double, upper: Double) {
    self.value = value
    self.lower = lower
    self.upper = upper
  }
}

/// The observer's calibration against the virtual housing (V0), for one window geometry.
public struct VernierCalibration: Equatable, Sendable {
  /// The V0 sample point, such as `V0-side-left`.
  public var configuration: String
  /// Point of subjective alignment minus the known edge, outward positive, px.
  public var bias: Interval
  /// The fitted psychometric spread, px.
  public var sigma: Double
  public init(configuration: String, bias: Interval, sigma: Double) {
    self.configuration = configuration
    self.bias = bias
    self.sigma = sigma
  }
}

/// The observer's matching calibration (M0): `known = offset + gain × matched` over the visible fractions tested.
public struct MatchingCalibration: Equatable, Sendable {
  public var offset: Double
  public var gain: Double
  /// The largest |matched − known| visible fraction before correction.
  public var maxBias: Double
  public init(offset: Double, gain: Double, maxBias: Double) {
    self.offset = offset
    self.gain = gain
    self.maxBias = maxBias
  }
}

/// Who measured by the observer method and how well they did on known shapes.
public struct ObserverSummary: Equatable, Sendable {
  /// A pseudonymous handle.
  public var handle: String
  public var vernier: [VernierCalibration]
  public var matching: MatchingCalibration
  /// Notch width at the side sample points' mean height, px: free of lateral parallax to first order.
  public var width: Interval?
  /// Notch centre, px from the panel's left edge: affected by lateral head offset.
  public var centre: Interval?
  /// Whether this observer's calibration allows the profile to count towards `corroborated`.
  public var canCorroborate: Bool
  public init(
    handle: String, vernier: [VernierCalibration], matching: MatchingCalibration, width: Interval?, centre: Interval?,
    canCorroborate: Bool
  ) {
    self.handle = handle
    self.vernier = vernier
    self.matching = matching
    self.width = width
    self.centre = centre
    self.canCorroborate = canCorroborate
  }
}

public struct Measurement: Equatable, Sendable {
  public var method: MeasurementMethod
  /// The tool version that reduced it.
  public var version: String
  /// YYYY-MM-DD.
  public var date: String
  /// A handle; never a real name, email, or host.
  public var contributor: String

  public init(method: MeasurementMethod, version: String, date: String, contributor: String) {
    self.method = method
    self.version = version
    self.date = date
    self.contributor = contributor
  }
}

/// A display cut-out profile. Immutable once published: derived geometry never changes it. `digest` covers every
/// other field; `Profile.sealed` computes it.
public struct Profile: Equatable, Sendable {
  /// The schema version new profiles are written in.
  public static let schemaVersion = "0.3"
  /// The schema versions `decode` accepts.
  public static let supportedSchemaVersions = ["0.2", "0.3"]
  /// The first schema version that allows a hand-fit measurement and a vertex without a sigma.
  public static let handFitSchemaVersion = "0.3"
  public static let definition = "orthographic-occlusion/1"

  /// The schema version the profile is written in; part of the digest.
  public var schema: String
  public var id: String
  public var key: ProfileKey
  public var fingerprint: Fingerprint
  public var contour: [ContourVertex]
  public var coverage: [CoveragePixel]?
  public var status: ProfileStatus
  public var scope: ProfileScope
  public var error: ProfileError
  public var parallax: Parallax?
  public var measurements: [Measurement]
  public var evidenceDigest: String?
  /// For the observer method: the observer's handle and calibration; nil otherwise.
  public var observer: ObserverSummary?
  public var alignment: Alignment
  public var instrumentVerification: InstrumentVerification
  public var digest: String

  public init(
    schema: String = Profile.schemaVersion, id: String, key: ProfileKey, fingerprint: Fingerprint,
    contour: [ContourVertex], coverage: [CoveragePixel]? = nil, status: ProfileStatus, scope: ProfileScope,
    error: ProfileError = ProfileError(), parallax: Parallax? = nil, measurements: [Measurement] = [],
    evidenceDigest: String? = nil, observer: ObserverSummary? = nil, alignment: Alignment = .none,
    instrumentVerification: InstrumentVerification = .none, digest: String = ""
  ) {
    self.schema = schema
    self.id = id
    self.key = key
    self.fingerprint = fingerprint
    self.contour = contour
    self.coverage = coverage
    self.status = status
    self.scope = scope
    self.error = error
    self.parallax = parallax
    self.measurements = measurements
    self.evidenceDigest = evidenceDigest
    self.observer = observer
    self.alignment = alignment
    self.instrumentVerification = instrumentVerification
    self.digest = digest
  }

  /// The contour as panel points.
  public var polygon: [Point<PanelPixels>] { contour.map(\.point) }
}
