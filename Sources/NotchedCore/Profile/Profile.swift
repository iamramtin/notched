// Profile: one display cut-out, schema 0.3 by default, 0.4 when it states a cut-out kind or panel construction, and 0.5
// when it states panel corners (0.2 profiles still decode). See schema/profile.schema.json and docs/definition.md.

/// How far a profile's geometry can be trusted. Ordered: each level implies the ones before it.
public enum ProfileStatus: String, Sendable, CaseIterable, Comparable {
  /// Only what macOS reports: a rectangle, never the real outline.
  case reported
  /// A starting point: a probe on the panel, an imported mask, or any shape not measured by a validated method.
  case seed
  /// One session of a measurement method, with its error.
  case measured
  /// Two independent sessions or methods that agree within their errors. By camera methods: sessions on two or more
  /// dates, or both camera methods; `validate` checks the dates and methods, not the agreement.
  case corroborated
  /// Corroborated, and the method's error confirmed against an artefact of known shape: `instrumentVerification` is
  /// `artefact`.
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

/// What kind of cut-out a profile outlines. Physical geometry only: never the reported geometry of a display.
public enum CutoutKind: String, Sendable, CaseIterable {
  /// An opening with a flat lower edge and shoulders where it meets the panel. Its attachment says where it lies.
  case notch
  /// A closed rounded opening, such as a circle or a stadium. Its attachment says where it lies.
  case hole
  /// No opening: the profile states that the display has none, and has no contour. Written `none`; the Swift name
  /// avoids `none`, which on an optional `Cutout` or `CutoutKind` would read as nil.
  case noCutout = "none"
}

/// How a cut-out meets the panel.
public enum CutoutAttachment: String, Sendable, CaseIterable {
  /// The cut-out opens onto the panel's top edge.
  case topEdge = "top-edge"
  /// The cut-out lies inside the panel, clear of every edge.
  case interior
}

/// The cut-out a profile outlines. `attachment` is nil exactly when `kind` is `noCutout`. Schema 0.4.
public struct Cutout: Equatable, Sendable {
  public let kind: CutoutKind
  public let attachment: CutoutAttachment?

  private init(kind: CutoutKind, attachment: CutoutAttachment?) {
    self.kind = kind
    self.attachment = attachment
  }

  public static func notch(_ attachment: CutoutAttachment = .topEdge) -> Cutout {
    Cutout(kind: .notch, attachment: attachment)
  }

  public static func hole(_ attachment: CutoutAttachment = .interior) -> Cutout {
    Cutout(kind: .hole, attachment: attachment)
  }

  /// A display with no cut-out. Not named `none`: `profile.cutout == .none` would compile as a nil check.
  public static let noOpening = Cutout(kind: .noCutout, attachment: nil)
}

public enum PanelTechnology: String, Sendable, CaseIterable {
  case lcd
  case miniLEDLCD = "mini-led-lcd"
  case oled
}

/// How a stated subpixel layout was checked.
public enum SubpixelVerification: Equatable, Sendable {
  /// Not checked.
  case none
  /// Checked against a photo of the panel; only the photo's digest is kept, never the photo.
  case photo(digest: String)
}

/// The subpixel layout a profile states, by name, and how it was checked. Not the observer's stripe model
/// (`SubpixelLayout`), which is a measurement aid.
public struct PanelSubpixelLayout: Equatable, Sendable {
  /// A lowercase name such as `rgb-stripe`.
  public var name: String
  public var verification: SubpixelVerification

  public init(name: String, verification: SubpixelVerification) {
    self.name = name
    self.verification = verification
  }

  /// The names of the two stripe layouts the reduction models.
  static let rgbStripe = "rgb-stripe"
  static let bgrStripe = "bgr-stripe"

  /// Whether this layout can lift the cap on an observer profile's status: one of the two stripe layouts the
  /// reduction models, verified by a photo. The status caps and the `observer-layout-unverified` rule both read it.
  var liftsObserverCap: Bool {
    guard case .photo = verification else { return false }
    return name == Self.rgbStripe || name == Self.bgrStripe
  }
}

/// How the panel is built. Schema 0.4.
public struct PanelConstruction: Equatable, Sendable {
  public var technology: PanelTechnology
  public var subpixelLayout: PanelSubpixelLayout?

  public init(technology: PanelTechnology, subpixelLayout: PanelSubpixelLayout? = nil) {
    self.technology = technology
    self.subpixelLayout = subpixelLayout
  }
}

/// One measured outer corner of the panel. Schema 0.5.
public struct MeasuredCorner: Equatable, Sendable {
  /// An open polyline in panel pixels along the corner arc, from the panel's one edge to the other; spacing at most
  /// `maximumContourSpacing`.
  public var outline: [ContourVertex]
  /// How the outline was made; nil only in a document that omits it, which `semanticProblems` refuses as
  /// `corner-method-missing`.
  public var method: MeasurementMethod?
  public var status: ProfileStatus
  /// The 95th-percentile outline error along the normal, px; nil when not measured.
  public var max95: Double?

  public init(outline: [ContourVertex], method: MeasurementMethod?, status: ProfileStatus, max95: Double? = nil) {
    self.outline = outline
    self.method = method
    self.status = status
    self.max95 = max95
  }
}

/// One outer corner of the panel: measured, or not measured with nothing guessed. Schema 0.5.
public enum PanelCorner: Equatable, Sendable {
  case notMeasured
  case measured(MeasuredCorner)

  /// The measured corner, or nil when the corner is not measured.
  public var measuredCorner: MeasuredCorner? {
    if case .measured(let corner) = self { return corner }
    return nil
  }
}

/// The names of the four panel corners, in the order the schema lists them.
public enum PanelCornerName: String, Sendable, CaseIterable {
  case topLeft
  case topRight
  case bottomRight
  case bottomLeft
}

/// The panel's four outer corners, each measured or not. Schema 0.5.
public struct PanelCorners: Equatable, Sendable {
  public var topLeft: PanelCorner
  public var topRight: PanelCorner
  public var bottomRight: PanelCorner
  public var bottomLeft: PanelCorner

  public init(
    topLeft: PanelCorner = .notMeasured, topRight: PanelCorner = .notMeasured,
    bottomRight: PanelCorner = .notMeasured, bottomLeft: PanelCorner = .notMeasured
  ) {
    self.topLeft = topLeft
    self.topRight = topRight
    self.bottomRight = bottomRight
    self.bottomLeft = bottomLeft
  }

  public subscript(name: PanelCornerName) -> PanelCorner {
    switch name {
    case .topLeft: return topLeft
    case .topRight: return topRight
    case .bottomRight: return bottomRight
    case .bottomLeft: return bottomLeft
    }
  }
}

/// A display cut-out profile. Immutable once published: derived geometry never changes it. `digest` covers every
/// other field; `Profile.sealed` computes it.
public struct Profile: Equatable, Sendable {
  /// The schema version new profiles are written in.
  public static let schemaVersion = "0.3"
  /// The first schema version that allows `cutout` and `panel`. A profile that uses either is written in it; one that
  /// uses neither stays in `schemaVersion`.
  public static let cutoutSchemaVersion = "0.4"
  /// The first schema version that allows `corners`. A profile that uses it is written in it.
  public static let cornersSchemaVersion = "0.5"
  /// The schema versions `decode` accepts, oldest first.
  public static let supportedSchemaVersions = ["0.2", "0.3", "0.4", "0.5"]
  /// The first schema version that allows a hand-fit measurement and a vertex without a sigma.
  public static let handFitSchemaVersion = "0.3"
  public static let definition = "orthographic-occlusion/1"

  /// The schema version the profile is written in; part of the digest.
  public var schema: String
  public var id: String
  public var key: ProfileKey
  public var fingerprint: Fingerprint
  /// What `contour` outlines; nil in a profile that does not state it, which `resolvedCutout` reads as a notch on the
  /// top edge. Schema 0.4.
  public var cutout: Cutout?
  /// How the panel is built; nil when the profile does not state it. Schema 0.4.
  public var panel: PanelConstruction?
  /// The panel's four outer corners; nil when the profile does not state them. Schema 0.5.
  public var corners: PanelCorners?
  /// Empty only when `cutout` is `none`; `semanticProblems` reports it otherwise.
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
    schema: String? = nil, id: String, key: ProfileKey, fingerprint: Fingerprint,
    contour: [ContourVertex], coverage: [CoveragePixel]? = nil, status: ProfileStatus, scope: ProfileScope,
    error: ProfileError = ProfileError(), parallax: Parallax? = nil, measurements: [Measurement] = [],
    evidenceDigest: String? = nil, observer: ObserverSummary? = nil, alignment: Alignment = .none,
    instrumentVerification: InstrumentVerification = .none, cutout: Cutout? = nil, panel: PanelConstruction? = nil,
    corners: PanelCorners? = nil, digest: String = ""
  ) {
    self.schema =
      schema
      ?? (corners != nil
        ? Profile.cornersSchemaVersion
        : cutout != nil || panel != nil ? Profile.cutoutSchemaVersion : Profile.schemaVersion)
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
    self.cutout = cutout
    self.panel = panel
    self.corners = corners
    self.digest = digest
  }

  /// The cut-out the profile describes: `cutout`, or a notch on the top edge when it is absent.
  public var resolvedCutout: Cutout { cutout ?? .notch(.topEdge) }

  /// The contour as panel points.
  public var polygon: [Point<PanelPixels>] { contour.map(\.point) }
}
