// A reduction session: what was photographed and how, as a JSON file beside the evidence. Reduction reads images
// through a loader the caller supplies, so this file stays Foundation only; paths are relative to the session file
// and never reach the profile, which records only digests.
import Foundation

/// The session file. Example, edge integration:
///
///     {"method": "edge-integration", "id": null, "scope": "device", "contributor": "handle", "date": "2026-11-03",
///      "key": {...}, "fingerprint": {...}, "start": "start.profile.json",
///      "target": {"margin": 24, "gap": 24, "perSide": 4, "fiducialSide": 8},
///      "photos": ["edge-1.tiff", "edge-2.tiff"]}
///
/// Photometry adds `phases` (one entry of {"dx", "dy", "photo"} per grid phase), `dark`, and `photometry`
/// {"pitch": 4, "margin": 12, "referenceClearance": 3}; its `photos` holds one photo of the edge target from the same
/// camera position, for the homography. `lens` {"k1", "k2", "cx", "cy", "scale"} is
/// optional for both.
public struct Session: Sendable {
  public var method: MeasurementMethod
  public var id: String?
  public var scope: ProfileScope
  public var contributor: String
  public var date: String
  public var key: ProfileKey
  public var fingerprint: Fingerprint
  /// Relative path of the start profile.
  public var start: String
  public var margin: Int
  public var gap: Int
  public var perSide: Int
  public var fiducialSide: Int
  public var photos: [String]
  public var phases: [(phase: GridPhase, photo: String)]
  public var dark: String?
  public var photometryMargin: Int
  public var referenceClearance: Double
  public var lens: RadialDistortion?
  /// Everything that affects the result except file paths, for the evidence digest.
  public var parameters: JSONValue

  public static func decode(_ v: JSONValue) throws -> Session {
    func fail(_ what: String) -> NotchedError { NotchedError(.usage, "session: \(what)") }
    guard let o = v.objectValue else { throw fail("not an object") }
    guard let m = o["method"]?.stringValue, let method = MeasurementMethod(rawValue: m),
      method == .edgeIntegration || method == .photometry
    else { throw fail("method must be edge-integration or photometry") }
    guard let scopeText = o["scope"]?.stringValue, let scope = ProfileScope(rawValue: scopeText) else {
      throw fail("scope must be model or device")
    }
    guard let contributor = o["contributor"]?.stringValue, !contributor.isEmpty else { throw fail("contributor") }
    guard let date = o["date"]?.stringValue, date.count == 10 else { throw fail("date must be YYYY-MM-DD") }
    // key and fingerprint in the profile's own JSON form, checked through a throwaway profile
    guard let key = o["key"], let fp = o["fingerprint"], let start = o["start"]?.stringValue else {
      throw fail("key, fingerprint, and start are required")
    }
    let probe = try Profile.decode(
      .object([
        "schema": .string(Profile.schemaVersion), "definition": .string(Profile.definition), "id": .string("x"),
        "key": key, "fingerprint": fp, "contour": .array([]), "status": .string("seed"), "scope": .string("model"),
        "error": .object([:]), "parallax": .null, "measurements": .array([]), "evidenceDigest": .null,
        "observer": .null, "alignment": .string("none"), "instrumentVerification": .string("none"),
        "digest": .string(""),
      ]))
    let t = o["target"]?.objectValue ?? [:]
    let p = o["photometry"]?.objectValue ?? [:]
    var lens: RadialDistortion?
    if let l = o["lens"]?.objectValue {
      guard let k1 = l["k1"]?.doubleValue, let k2 = l["k2"]?.doubleValue, let cx = l["cx"]?.doubleValue,
        let cy = l["cy"]?.doubleValue, let scale = l["scale"]?.doubleValue, scale > 0
      else { throw fail("lens needs k1, k2, cx, cy, and scale") }
      lens = RadialDistortion(k1: k1, k2: k2, centre: Point(x: cx, y: cy), scale: scale)
    }
    var phases: [(GridPhase, String)] = []
    let pitch = p["pitch"]?.intValue ?? 4
    guard pitch >= 1 else { throw fail("photometry pitch must be at least 1") }
    for item in o["phases"]?.arrayValue ?? [] {
      guard let dx = item["dx"]?.intValue, let dy = item["dy"]?.intValue, let photo = item["photo"]?.stringValue,
        (0..<pitch).contains(dx), (0..<pitch).contains(dy)
      else { throw fail("each phase needs dx, dy (0 to pitch - 1), and photo") }
      phases.append((GridPhase(dx: dx, dy: dy, pitch: pitch), photo))
    }
    let photos = o["photos"]?.arrayValue?.compactMap(\.stringValue) ?? []
    if method == .edgeIntegration && photos.isEmpty { throw fail("edge-integration needs photos") }
    if method == .photometry && Set(phases.map { $0.0 }).count != pitch * pitch {
      throw fail("photometry needs one photo for each of the \(pitch * pitch) phases")
    }
    var parameters = o
    for k in ["photos", "phases", "dark", "start"] { parameters.removeValue(forKey: k) }
    return Session(
      method: method, id: o["id"]?.stringValue, scope: scope, contributor: contributor, date: date, key: probe.key,
      fingerprint: probe.fingerprint, start: start, margin: t["margin"]?.intValue ?? 24, gap: t["gap"]?.intValue ?? 24,
      perSide: t["perSide"]?.intValue ?? 4, fiducialSide: t["fiducialSide"]?.intValue ?? 8, photos: photos,
      phases: phases, dark: o["dark"]?.stringValue, photometryMargin: p["margin"]?.intValue ?? 12,
      referenceClearance: p["referenceClearance"]?.doubleValue ?? 3, lens: lens, parameters: .object(parameters))
  }
}

/// Reads an evidence file: its bytes (for the digest) and its linear image.
public typealias EvidenceLoader = (String) throws -> (bytes: [UInt8], image: LinearImage)

/// Reduces a session to a profile. `startProfile` gives the start contour (any status). Edge integration measures
/// every photo and takes the median per station; photometry measures each phase per colour channel, averages the
/// channels, and integrates the coverage map along the contour normal.
public func reduceSession(_ s: Session, startProfile: Profile, load: EvidenceLoader) throws -> Reduction {
  try requireContour(startProfile)
  let start = startProfile.polygon
  let xs = start.map(\.x)
  let ys = start.map(\.y)
  let region = PixelRect.enclosing(
    Rect<PanelPixels>(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!))
  let layout = try targetLayout(
    region: region, panelWidth: s.key.panelWidth, panelHeight: s.key.panelHeight, margin: s.margin, gap: s.gap,
    perSide: s.perSide, fiducialSide: s.fiducialSide)
  var evidence: [[UInt8]] = [try startProfile.fileBytes()]
  func homography(_ image: LinearImage) throws -> (Homography<PanelPixels, PhotoPixels>, Double) {
    let found = try findFiducials(image.luminance, layout: layout, lens: s.lens)
    guard let h = Homography<PanelPixels, PhotoPixels>.fit(from: layout.fiducials, to: found) else {
      throw MeasureError.singular
    }
    return (h, h.reprojectionRMS(from: layout.fiducials, to: found))
  }
  switch s.method {
  case .photometry:
    // the grid shows no fiducials: the homography comes from a photo of the edge target from the same position
    guard let targetPhoto = s.photos.first else {
      throw MeasureError.input("photometry needs one photo of the edge target in `photos`, for the homography")
    }
    let t = try load(targetPhoto)
    evidence.append(t.bytes)
    let (h, hRMS) = try homography(t.image)
    let dark = try s.dark.map { try load($0) }
    if let dark { evidence.append(dark.bytes) }
    let area = PixelRect(
      x: region.x - s.photometryMargin, y: region.y - s.photometryMargin, width: region.width + 2 * s.photometryMargin,
      height: region.height + 2 * s.photometryMargin
    ).intersection(PixelRect(x: 0, y: 0, width: s.key.panelWidth, height: s.key.panelHeight))
    let pl = PhotometryLayout(area: area, referenceClearance: s.referenceClearance)
    let distance = signedDistanceField(start, area: area)
    var measured: [MeasuredCoverage] = []
    for (phase, path) in s.phases.sorted(by: { ($0.phase.dy, $0.phase.dx) < ($1.phase.dy, $1.phase.dx) }) {
      let e = try load(path)
      evidence.append(e.bytes)
      let channels = try e.image.channels.indices.map { c in
        try phaseCoverage(
          photo: e.image.channels[c], dark: dark?.image.channels[min(c, dark!.image.channels.count - 1)], phase: phase,
          layout: pl, homography: h, lens: s.lens, distance: distance)
      }
      measured += try combineChannels(channels)
    }
    let map = CoverageMap(area: area, measured: measured) { x, y in distance(x, y) < 0 ? 1 : 0 }
    var o = EdgeOptions()
    o.reach = 4
    let stations = try measureEdges(
      map.field, start: start, panelWidth: s.key.panelWidth, panelHeight: s.key.panelHeight, options: o)
    let coverage = measured.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.map {
      CoveragePixel(x: $0.x, y: $0.y, value: $0.value, sigma: $0.sigma)
    }
    let sigma = (measured.reduce(0) { $0 + $1.sigma * $1.sigma } / Double(max(1, measured.count))).squareRoot()
    return try reduceStations(
      [stations], homographyRMS: [hRMS], method: .photometry, key: s.key, fingerprint: s.fingerprint, id: s.id,
      scope: s.scope, contributor: s.contributor, date: s.date,
      evidenceDigest: try evidenceDigest(items: evidence, parameters: s.parameters), coverage: coverage,
      coverageRMS: sigma, cutout: startProfile.cutout, panel: startProfile.panel)
  default:
    var perPhoto: [[EdgeStation]] = []
    var rms: [Double] = []
    for path in s.photos {
      let e = try load(path)
      evidence.append(e.bytes)
      let luma = e.image.luminance
      let (h, hRMS) = try homography(e.image)
      perPhoto.append(
        try measureEdges(
          photoField(luma, homography: h, lens: s.lens), start: start, panelWidth: s.key.panelWidth,
          panelHeight: s.key.panelHeight))
      rms.append(hRMS)
    }
    return try reduceStations(
      perPhoto, homographyRMS: rms, method: .edgeIntegration, key: s.key, fingerprint: s.fingerprint, id: s.id,
      scope: s.scope, contributor: s.contributor, date: s.date,
      evidenceDigest: try evidenceDigest(items: evidence, parameters: s.parameters), cutout: startProfile.cutout,
      panel: startProfile.panel)
  }
}

/// Signed distance from each pixel centre in `area` to the closed polygon, positive outside, precomputed.
public func signedDistanceField(_ polygon: [Point<PanelPixels>], area: PixelRect) -> (Int, Int) -> Double {
  let cov = rasterize(polygon, bounds: area)
  var d = [Double](repeating: .infinity, count: area.width * area.height)
  for y in 0..<area.height {
    for x in 0..<area.width {
      let p = Point<PanelPixels>(x: Double(area.x + x) + 0.5, y: Double(area.y + y) + 0.5)
      var best = Double.infinity
      for i in polygon.indices {
        let a = polygon[i]
        let b = polygon[(i + 1) % polygon.count]
        // both ends farther than the best so far on the same side, in x or in y: the segment cannot be nearer
        if (a.x - p.x) * (b.x - p.x) > 0 && min(abs(a.x - p.x), abs(b.x - p.x)) > best { continue }
        if (a.y - p.y) * (b.y - p.y) > 0 && min(abs(a.y - p.y), abs(b.y - p.y)) > best { continue }
        let ab = b - a
        let ap = p - a
        let t = max(0, min(1, ap.dot(ab) / max(1e-12, ab.dot(ab))))
        best = min(best, p.distance(to: a + ab * t))
      }
      d[y * area.width + x] = cov[y * area.width + x] > 0.5 ? -best : best
    }
  }
  return { x, y in
    guard x >= area.x, y >= area.y, x < area.maxX, y < area.maxY else { return .infinity }
    return d[(y - area.y) * area.width + (x - area.x)]
  }
}
