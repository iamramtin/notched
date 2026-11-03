// Profile: one display cut-out, schema 0.1. See schema/profile.schema.json and docs/definition.md.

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
  /// One standard deviation of the vertex's position along the contour normal, in panel pixels.
  public var sigma: Double

  public init(x: Double, y: Double, sigma: Double) {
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
  public static let schemaVersion = "0.1"
  public static let definition = "orthographic-occlusion/1"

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
  public var digest: String

  public init(
    id: String, key: ProfileKey, fingerprint: Fingerprint, contour: [ContourVertex], coverage: [CoveragePixel]? = nil,
    status: ProfileStatus, scope: ProfileScope, error: ProfileError = ProfileError(), parallax: Parallax? = nil,
    measurements: [Measurement] = [], evidenceDigest: String? = nil, digest: String = ""
  ) {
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
    self.digest = digest
  }

  /// The contour as panel points.
  public var polygon: [Point<PanelPixels>] { contour.map(\.point) }
}
