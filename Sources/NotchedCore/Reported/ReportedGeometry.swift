// ReportedGeometry: what macOS reported about one display, in one mode, on one OS build, as a sealed record
// (`reported-geometry/1`). It is reported geometry, never the real outline: it shares no Swift type with `Profile`, and
// a record never raises a profile's status. A record holds no capture date and no device identity: no serial number,
// host name, user name, or path.

/// What macOS reported about one display in one mode on one OS build. Geometry in display points has its origin at the
/// display's top-left, y down; panel pixels have their origin at the panel's top-left, y down.
public struct ReportedGeometry: Equatable, Sendable {
  public static let schemaName = "reported-geometry/1"

  /// `reported-<model>-<panel>-<build>-<pixels>-<points>[-<hz>hz]`: names the display, OS build, and mode.
  public let id: String
  /// The panel the record is for: the link to the profiles of that panel.
  public let key: ProfileKey
  public let os: OperatingSystem
  public let mode: Mode
  /// `NSScreen.frame`'s size, points.
  public let frame: Size
  /// `NSScreen.visibleFrame`. It follows the Dock and menu bar settings, so it is reported as it was.
  public let visibleFrame: Rect<DisplayPoints>
  /// `NSScreen.safeAreaInsets`, points.
  public let safeAreaInsets: Insets
  public let auxiliaryTopLeftArea: Rect<DisplayPoints>?
  public let auxiliaryTopRightArea: Rect<DisplayPoints>?
  /// The notch rectangle the areas and the top inset imply, in panel pixels, cut to the panel; nil when macOS reports no
  /// notch.
  public let cutoutRectangle: Rect<PanelPixels>?
  /// `Notched.version` when the record was made.
  public let libraryVersion: String
  /// `sha256:` and the hex SHA-256 of the compact canonical JSON without this field.
  public let digest: String

  public struct OperatingSystem: Equatable, Sendable {
    /// `26.1`: the patch is left out when it is 0.
    public let version: String
    /// `25B78`: `kern.osversion`.
    public let build: String
    public init(version: String, build: String) {
      self.version = version
      self.build = build
    }
  }

  public struct Mode: Equatable, Sendable {
    /// The framebuffer, pixels.
    public let framebufferWidth: Int
    public let framebufferHeight: Int
    /// The mode's size, points.
    public let pointWidth: Double
    public let pointHeight: Double
    /// `NSScreen.backingScaleFactor`.
    public let backingScale: Double
    /// Whether the framebuffer is the panel's own size.
    public let native: Bool
    /// Hz; nil when macOS reports 0.
    public let refreshRate: Double?
  }

  public struct Size: Equatable, Sendable {
    public let width: Double
    public let height: Double
    public init(width: Double, height: Double) {
      self.width = width
      self.height = height
    }
  }

  public struct Insets: Equatable, Sendable {
    public let top: Double
    public let left: Double
    public let bottom: Double
    public let right: Double
    public init(top: Double, left: Double, bottom: Double, right: Double) {
      self.top = top
      self.left = left
      self.bottom = bottom
      self.right = right
    }
  }

  /// The record of `inputs`: every length at 0.001, the cut-out rectangle derived, the id made, the digest sealed.
  /// - Throws: `display` when the values make no valid record, such as an external display's, whose model identifier
  ///   is not a Mac's.
  public init(_ inputs: ReportedInputs, libraryVersion: String = Notched.version) throws {
    let i = inputs.rounded
    let origin = i.screenFrame
    func local(_ r: Rect<GlobalPoints>) -> Rect<DisplayPoints> {
      Rect(x: r.minX - origin.minX, y: origin.maxY - r.maxY, width: r.width, height: r.height)
    }
    let mode = Mode(
      framebufferWidth: i.framebufferWidth, framebufferHeight: i.framebufferHeight, pointWidth: i.pointWidth,
      pointHeight: i.pointHeight,
      backingScale: i.backingScale,
      native: i.framebufferWidth == i.key.panelWidth && i.framebufferHeight == i.key.panelHeight,
      refreshRate: i.refreshRate > 0 ? i.refreshRate : nil)
    let os = OperatingSystem(version: i.osVersion, build: i.osBuild)
    let draft = ReportedGeometry(
      id: Self.derivedID(key: i.key, os: os, mode: mode), key: i.key, os: os, mode: mode,
      frame: Size(width: origin.width, height: origin.height), visibleFrame: local(i.visibleFrame),
      safeAreaInsets: i.safeAreaInsets, auxiliaryTopLeftArea: i.auxiliaryTopLeftArea.map(local),
      auxiliaryTopRightArea: i.auxiliaryTopRightArea.map(local),
      cutoutRectangle: reportedCutoutRectangle(notch: i.reportedNotch, geometry: i.geometry),
      libraryVersion: libraryVersion, digest: "")
    do {
      self = try draft.sealed()
    } catch let e as NotchedError {
      throw e
    } catch {
      throw NotchedError(.display, "the reported values cannot be written as a record: \(error)")
    }
    let report = validateReportedGeometry(json)
    guard report.ok else {
      throw NotchedError(
        .display, "the reported values make no valid record: " + report.problems.joined(separator: "; "))
    }
  }

  init(
    id: String, key: ProfileKey, os: OperatingSystem, mode: Mode, frame: Size, visibleFrame: Rect<DisplayPoints>,
    safeAreaInsets: Insets, auxiliaryTopLeftArea: Rect<DisplayPoints>?, auxiliaryTopRightArea: Rect<DisplayPoints>?,
    cutoutRectangle: Rect<PanelPixels>?, libraryVersion: String, digest: String
  ) {
    self.id = id
    self.key = key
    self.os = os
    self.mode = mode
    self.frame = frame
    self.visibleFrame = visibleFrame
    self.safeAreaInsets = safeAreaInsets
    self.auxiliaryTopLeftArea = auxiliaryTopLeftArea
    self.auxiliaryTopRightArea = auxiliaryTopRightArea
    self.cutoutRectangle = cutoutRectangle
    self.libraryVersion = libraryVersion
    self.digest = digest
  }

  /// The id the fields give: what a valid record's `id` equals.
  static func derivedID(key: ProfileKey, os: OperatingSystem, mode: Mode) -> String {
    var id =
      "reported-\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight)-\(os.build)-\(mode.framebufferWidth)x\(mode.framebufferHeight)-\(reportedNumber(mode.pointWidth))x\(reportedNumber(mode.pointHeight))"
    if let hz = mode.refreshRate { id += "-\(Int(hz.rounded()))hz" }
    return id
  }

  /// The inputs this record's fields give back, in a frame with its origin at 0: what the cut-out rectangle derives from.
  public var inputs: ReportedInputs {
    func global(_ r: Rect<DisplayPoints>) -> Rect<GlobalPoints> {
      Rect(x: r.minX, y: frame.height - r.maxY, width: r.width, height: r.height)
    }
    return ReportedInputs(
      key: key, osVersion: os.version, osBuild: os.build, framebufferWidth: mode.framebufferWidth,
      framebufferHeight: mode.framebufferHeight,
      pointWidth: mode.pointWidth, pointHeight: mode.pointHeight, backingScale: mode.backingScale,
      refreshRate: mode.refreshRate ?? 0, screenFrame: Rect(x: 0, y: 0, width: frame.width, height: frame.height),
      visibleFrame: global(visibleFrame), safeAreaInsets: safeAreaInsets,
      auxiliaryTopLeftArea: auxiliaryTopLeftArea.map(global), auxiliaryTopRightArea: auxiliaryTopRightArea.map(global))
  }

  /// The cut-out rectangle the other fields imply.
  var derivedCutoutRectangle: Rect<PanelPixels>? {
    let i = inputs
    return reportedCutoutRectangle(notch: i.reportedNotch, geometry: i.geometry)
  }
}

extension ReportedInputs {
  /// These inputs with every length at 0.001, as a record holds them.
  public var rounded: ReportedInputs {
    func r(_ v: Double) -> Double { JSONValue.fixed(v) }
    func rect(_ x: Rect<GlobalPoints>) -> Rect<GlobalPoints> {
      Rect(x: r(x.x), y: r(x.y), width: r(x.width), height: r(x.height))
    }
    var o = self
    o.pointWidth = r(pointWidth)
    o.pointHeight = r(pointHeight)
    o.backingScale = r(backingScale)
    o.refreshRate = r(refreshRate)
    o.screenFrame = rect(screenFrame)
    o.visibleFrame = rect(visibleFrame)
    o.safeAreaInsets = ReportedGeometry.Insets(
      top: r(safeAreaInsets.top), left: r(safeAreaInsets.left), bottom: r(safeAreaInsets.bottom),
      right: r(safeAreaInsets.right))
    o.auxiliaryTopLeftArea = auxiliaryTopLeftArea.map(rect)
    o.auxiliaryTopRightArea = auxiliaryTopRightArea.map(rect)
    return o
  }
}

/// `v` at 0.001 in its shortest form: `1512` for 1512.0, `736.5` for 736.5.
public func reportedNumber(_ v: Double) -> String {
  let f = JSONValue.fixed(v)
  return f == f.rounded() && abs(f) < 1e15 ? String(Int(f)) : "\(f)"
}

// MARK: JSON

extension ReportedGeometry {
  /// The record as JSON, `digest` included.
  public var json: JSONValue {
    var o = jsonWithoutDigest
    o["digest"] = .string(digest)
    return .object(o)
  }

  private var jsonWithoutDigest: [String: JSONValue] {
    func n(_ d: Double) -> JSONValue { .number(d) }
    func rect<S>(_ r: Rect<S>) -> JSONValue {
      .object(["x": n(r.x), "y": n(r.y), "width": n(r.width), "height": n(r.height)])
    }
    return [
      "schema": .string(Self.schemaName),
      "id": .string(id),
      "key": .object([
        "modelIdentifier": .string(key.modelIdentifier), "panelWidth": .integer(key.panelWidth),
        "panelHeight": .integer(key.panelHeight), "displayVendor": .integer(key.displayVendor),
        "displayProduct": .integer(key.displayProduct),
      ]),
      "os": .object(["version": .string(os.version), "build": .string(os.build)]),
      "mode": .object([
        "framebufferWidth": .integer(mode.framebufferWidth), "framebufferHeight": .integer(mode.framebufferHeight),
        "pointWidth": n(mode.pointWidth), "pointHeight": n(mode.pointHeight), "backingScale": n(mode.backingScale),
        "native": .bool(mode.native), "refreshRate": mode.refreshRate.map(n) ?? .null,
      ]),
      "frame": .object(["width": n(frame.width), "height": n(frame.height)]),
      "visibleFrame": rect(visibleFrame),
      "safeAreaInsets": .object([
        "top": n(safeAreaInsets.top), "left": n(safeAreaInsets.left), "bottom": n(safeAreaInsets.bottom),
        "right": n(safeAreaInsets.right),
      ]),
      "auxiliaryTopLeftArea": auxiliaryTopLeftArea.map { rect($0) } ?? .null,
      "auxiliaryTopRightArea": auxiliaryTopRightArea.map { rect($0) } ?? .null,
      "cutoutRectangle": cutoutRectangle.map { rect($0) } ?? .null,
      "libraryVersion": .string(libraryVersion),
    ]
  }

  /// SHA-256 of the compact canonical serialisation without the `digest` field.
  public func computedDigest() throws -> String {
    SHA256.hash(try JSONValue.object(jsonWithoutDigest).canonicalCompact()).prefixed
  }

  /// The record as it serialises: every number at 0.001 resolution, and `digest` computed. What a file holds.
  func sealed() throws -> ReportedGeometry {
    let rounded = try ReportedGeometry.decode(
      JSONValue.parse(JSONValue.object(jsonWithoutDigest).canonicalCompact()), digest: "")
    return try rounded.withDigest(rounded.computedDigest())
  }

  private func withDigest(_ digest: String) -> ReportedGeometry {
    ReportedGeometry(
      id: id, key: key, os: os, mode: mode, frame: frame, visibleFrame: visibleFrame, safeAreaInsets: safeAreaInsets,
      auxiliaryTopLeftArea: auxiliaryTopLeftArea, auxiliaryTopRightArea: auxiliaryTopRightArea,
      cutoutRectangle: cutoutRectangle, libraryVersion: libraryVersion, digest: digest)
  }

  /// The file form: pretty canonical JSON, ending in a newline.
  public func fileBytes() throws -> [UInt8] { try json.canonicalPretty() }

  /// Decodes a document that conforms to the schema. Does not check the digest or the other rules; see
  /// `validateReportedGeometry`. Throws `file`.
  public static func decode(_ v: JSONValue) throws -> ReportedGeometry {
    guard let digest = v["digest"]?.stringValue else { throw NotchedError(.file, "record: no digest") }
    return try decode(v, digest: digest)
  }

  private static func decode(_ v: JSONValue, digest: String) throws -> ReportedGeometry {
    func fail(_ what: String) -> NotchedError { NotchedError(.file, "record: \(what)") }
    func num(_ x: JSONValue?, _ what: String) throws -> Double {
      guard let d = x?.doubleValue else { throw fail("\(what) is not a number") }
      return d
    }
    func int(_ x: JSONValue?, _ what: String) throws -> Int {
      guard let i = x?.intValue else { throw fail("\(what) is not an integer") }
      return i
    }
    func str(_ x: JSONValue?, _ what: String) throws -> String {
      guard let s = x?.stringValue else { throw fail("\(what) is not a string") }
      return s
    }
    func rect<S>(_ x: JSONValue?, _ what: String, as: S.Type) throws -> Rect<S> {
      Rect(
        x: try num(x?["x"], "\(what).x"), y: try num(x?["y"], "\(what).y"),
        width: try num(x?["width"], "\(what).width"), height: try num(x?["height"], "\(what).height"))
    }
    func optRect<S>(_ x: JSONValue?, _ what: String, as: S.Type) throws -> Rect<S>? {
      guard let x, !x.isNull else { return nil }
      return try rect(x, what, as: S.self)
    }
    guard v["schema"]?.stringValue == schemaName else { throw fail("schema is not \(schemaName)") }
    let k = v["key"]
    let key = ProfileKey(
      modelIdentifier: try str(k?["modelIdentifier"], "key.modelIdentifier"),
      panelWidth: try int(k?["panelWidth"], "key.panelWidth"),
      panelHeight: try int(k?["panelHeight"], "key.panelHeight"),
      displayVendor: try int(k?["displayVendor"], "key.displayVendor"),
      displayProduct: try int(k?["displayProduct"], "key.displayProduct"))
    let o = v["os"]
    let m = v["mode"]
    guard let native = m?["native"]?.boolValue else { throw fail("mode.native is not a boolean") }
    var refresh: Double?
    if let r = m?["refreshRate"], !r.isNull { refresh = try num(r, "mode.refreshRate") }
    let i = v["safeAreaInsets"]
    return ReportedGeometry(
      id: try str(v["id"], "id"), key: key,
      os: OperatingSystem(version: try str(o?["version"], "os.version"), build: try str(o?["build"], "os.build")),
      mode: Mode(
        framebufferWidth: try int(m?["framebufferWidth"], "mode.framebufferWidth"),
        framebufferHeight: try int(m?["framebufferHeight"], "mode.framebufferHeight"),
        pointWidth: try num(m?["pointWidth"], "mode.pointWidth"),
        pointHeight: try num(m?["pointHeight"], "mode.pointHeight"),
        backingScale: try num(m?["backingScale"], "mode.backingScale"), native: native, refreshRate: refresh),
      frame: Size(
        width: try num(v["frame"]?["width"], "frame.width"), height: try num(v["frame"]?["height"], "frame.height")),
      visibleFrame: try rect(v["visibleFrame"], "visibleFrame", as: DisplayPoints.self),
      safeAreaInsets: Insets(
        top: try num(i?["top"], "safeAreaInsets.top"), left: try num(i?["left"], "safeAreaInsets.left"),
        bottom: try num(i?["bottom"], "safeAreaInsets.bottom"), right: try num(i?["right"], "safeAreaInsets.right")),
      auxiliaryTopLeftArea: try optRect(v["auxiliaryTopLeftArea"], "auxiliaryTopLeftArea", as: DisplayPoints.self),
      auxiliaryTopRightArea: try optRect(v["auxiliaryTopRightArea"], "auxiliaryTopRightArea", as: DisplayPoints.self),
      cutoutRectangle: try optRect(v["cutoutRectangle"], "cutoutRectangle", as: PanelPixels.self),
      libraryVersion: try str(v["libraryVersion"], "libraryVersion"), digest: digest)
  }
}
