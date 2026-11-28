// Synthetic measurement: the forward model renders photos of a known outline; reduction must recover it.
import Foundation
import NotchedCore
import Testing

/// Distance from `p` to the closed polygon, positive outside it.
func signedDistance(_ p: Point<PanelPixels>, _ poly: [Point<PanelPixels>]) -> Double {
  var best = Double.infinity
  var inside = false
  for i in poly.indices {
    let a = poly[i]
    let b = poly[(i + 1) % poly.count]
    let ab = b - a
    let ap = p - a
    let t = max(0, min(1, ap.dot(ab) / max(1e-12, ab.dot(ab))))
    best = min(best, p.distance(to: a + ab * t))
    if (a.y > p.y) != (b.y > p.y), p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) { inside.toggle() }
  }
  return inside ? -best : best
}

/// Errors of measured stations against the truth: straight and curved segments by the shared segmentation of the
/// stations, and the band within 1.5 px of the panel's border separately.
func stationErrors(_ stations: [EdgeStation], truth: [Point<PanelPixels>]) -> (
  straight: [Double], corner: [Double], border: [Double]
) {
  let corners = curvedVertices(stations.map(\.point))
  var s: [Double] = []
  var c: [Double] = []
  var b: [Double] = []
  for (i, st) in stations.enumerated() where !st.fixed {
    let e = signedDistance(st.point, truth)
    if st.point.y < 1.5 { b.append(e) } else if corners[i] { c.append(e) } else { s.append(e) }
  }
  return (s, c, b)
}

func rms(_ v: [Double]) -> Double { (v.reduce(0) { $0 + $1 * $1 } / Double(max(1, v.count))).squareRoot() }
func meanOf(_ v: [Double]) -> Double { v.reduce(0, +) / Double(max(1, v.count)) }
func maxAbs(_ v: [Double]) -> Double { v.map(abs).max() ?? 0 }

/// The scene: a 200×40 px notch at x 200 on a 600×300 panel, a circular left corner (r 12) and a superellipse right
/// corner (n 4, r 14), photographed at 4 photo px per panel px from 400 mm (4000 px at a 0.1 mm pitch).
struct Rig {
  static let panelWidth = 600, panelHeight = 300
  static let truth = notchOutline(
    x: 200, width: 200, height: 40, radius: 12, exponent: 2, rightRadius: 14, rightExponent: 4)
  static let region = PixelRect(x: 200, y: 0, width: 200, height: 40)
  static let layout = try! targetLayout(region: region, panelWidth: panelWidth, panelHeight: panelHeight)
  /// A start contour 1.5 px inside the truth on each side and 1 px short at the bottom.
  static let start = notchOutline(
    x: 201.5, width: 197, height: 39, radius: 11, exponent: 2, rightRadius: 13, rightExponent: 4)

  static func camera(dx: Double = 0, roll: Double = 0, scale: Double = 4) -> SyntheticCamera {
    let z = 4000.0
    return SyntheticCamera(
      centre: CameraCentre(x: 300 + dx, y: 40, z: z), target: Point(x: 300, y: 40), focal: scale * z, roll: roll,
      width: Int(330 * scale), height: Int(130 * scale))
  }

  static func targetScene(depth: Double = 0) -> SyntheticScene {
    let l = layout
    // white below clipping, as the procedure requires of real exposures
    var s = SyntheticScene(emission: { x, y in l.lit(x: x, y: y) ? 0.8 : 0 }, occluder: truth)
    s.depth = depth
    return s
  }
}

@Suite struct ForwardModelTests {
  @Test func cameraPoseRoundTrips() throws {
    let cam = Rig.camera(dx: 600, roll: 0.03)
    let c = try #require(cameraCentre(cam.homography, intrinsics: cam.intrinsics))
    #expect(abs(c.x - cam.centre.x) < 1e-3 && abs(c.y - cam.centre.y) < 1e-3 && abs(c.z - cam.centre.z) < 1e-3, "\(c)")
    let aim = cam.homography.apply(Point(x: 300, y: 40))
    #expect(abs(aim.x - Double(cam.width) / 2) < 1e-6 && abs(aim.y - Double(cam.height) / 2) < 1e-6)
  }

  @Test func lensRoundTrips() {
    let lens = RadialDistortion(k1: -0.08, k2: 0.01, centre: Point(x: 600, y: 250), scale: 700)
    var rng = SplitMix64(seed: 3)
    for _ in 0..<200 {
      let p = Point<PhotoPixels>(x: rng.unit() * 1200, y: rng.unit() * 500)
      let back = lens.undistort(lens.distort(p))
      #expect(back.point.distance(to: p) < 1e-6 && back.residual < 1e-6)
    }
  }

  @Test func layoutHasThreeSidesForATopNotch() {
    #expect(Rig.layout.sides == ["left", "right", "bottom"])
    #expect(Rig.layout.fiducials.count == 12)
  }

  @Test func tooLittleRoomIsRefused() {
    #expect(throws: NotchedError.self) {
      try targetLayout(region: PixelRect(x: 0, y: 0, width: 600, height: 40), panelWidth: 600, panelHeight: 300)
    }
  }
}

/// The reduction's median: the upper middle value of an even count.
func medianOf(_ v: [Double]) -> Double {
  let s = v.sorted()
  return s[s.count / 2]
}

/// The limit of a median's standard deviation over its mean's for normal samples.
let medianSpreadFactorForTests = (Double.pi / 2).squareRoot()

@Suite(.serialized) struct EdgeMeasurementTests {
  func measure(_ photo: Luma, camera: SyntheticCamera, lens: RadialDistortion? = nil) throws -> (
    stations: [EdgeStation], rms: Double
  ) {
    let found = try findFiducials(photo, layout: Rig.layout, lens: lens)
    let h = try #require(Homography<PanelPixels, PhotoPixels>.fit(from: Rig.layout.fiducials, to: found))
    let stations = try measureEdges(
      photoField(photo, homography: h, lens: lens), start: Rig.start, panelWidth: Rig.panelWidth,
      panelHeight: Rig.panelHeight)
    return (stations, h.reprojectionRMS(from: Rig.layout.fiducials, to: found))
  }

  @Test func fiducialsOnThreeSidesAreFoundInOrder() throws {
    let cam = Rig.camera(dx: 300, roll: 0.035)
    let photo = renderPhoto(Rig.targetScene(), camera: cam, seed: 1)
    let found = try findFiducials(photo, layout: Rig.layout)
    for (f, p) in zip(found, Rig.layout.fiducials) {
      #expect(f.distance(to: cam.homography.apply(p)) < 0.5, "\(p)")
    }
  }

  /// Sampling along the normal, one photo: unbiased on straight edges and corners, noise-limited spread, and the
  /// bottom corners within 0.3 px where per-row sampling allowed 0.75 px.
  @Test func normalSamplingRecoversStraightEdgesAndCorners() throws {
    let cam = Rig.camera(roll: 0.02)
    let photo = renderPhoto(Rig.targetScene(), camera: cam, seed: 2)
    let (stations, hRMS) = try measure(photo, camera: cam)
    #expect(hRMS < 0.05, "homography RMS \(hRMS)")
    let e = stationErrors(stations, truth: Rig.truth)
    #expect(!e.straight.isEmpty && !e.corner.isEmpty && !e.border.isEmpty)
    #expect(abs(meanOf(e.straight)) <= 0.03, "straight bias \(meanOf(e.straight))")
    #expect(
      rms(e.straight) <= 0.06 && maxAbs(e.straight) <= 0.25,
      "straight RMS \(rms(e.straight)), max \(maxAbs(e.straight))")
    #expect(abs(meanOf(e.corner)) <= 0.03, "corner bias \(meanOf(e.corner))")
    #expect(rms(e.corner) <= 0.08 && maxAbs(e.corner) <= 0.3, "corner RMS \(rms(e.corner)), max \(maxAbs(e.corner))")
    #expect(maxAbs(e.border) <= 0.35, "border band max \(maxAbs(e.border))")
  }

  /// Three photos' median: the noise falls.
  @Test func threePhotosReduceNoise() throws {
    let cam = Rig.camera(roll: 0.02)
    var per: [[EdgeStation]] = []
    var rmsH: [Double] = []
    for seed in [21, 22, 23] as [UInt64] {
      let m = try measure(renderPhoto(Rig.targetScene(), camera: cam, seed: seed), camera: cam)
      per.append(m.stations)
      rmsH.append(m.rms)
    }
    let r = try reduceStations(
      per, homographyRMS: rmsH, method: .edgeIntegration,
      key: ProfileKey(
        modelIdentifier: "Test1,1", panelWidth: 600, panelHeight: 300, displayVendor: 0, displayProduct: 0),
      fingerprint: Fingerprint(reportedNotch: nil, scale: 2), id: "three", scope: .device, contributor: "test",
      date: "2026-11-03", evidenceDigest: SHA256.hash([1]).prefixed)
    let report = try validateProfile(bytes: try r.profile.fileBytes())
    #expect(report.problems == [])
    let measured = r.profile.contour.indices.filter {
      (r.profile.contour[$0].sigma ?? 0) > 0 && r.profile.contour[$0].y >= 1.5
    }
    let err = measured.map { signedDistance(r.profile.contour[$0].point, Rig.truth) }
    let corners = curvedVertices(r.profile.polygon)
    let straightErr = measured.filter { !corners[$0] }.map { signedDistance(r.profile.contour[$0].point, Rig.truth) }
    let single = stationErrors(per[0], truth: Rig.truth)
    let singleRMS = rms(single.straight + single.corner)
    #expect(rms(err) < 0.85 * singleRMS, "three photos RMS \(rms(err)) against one photo \(singleRMS)")
    #expect(rms(straightErr) <= 0.05, "straight RMS \(rms(straightErr))")
    #expect(maxAbs(err) <= 0.2, "max \(maxAbs(err))")
    let straight = try #require(r.profile.error.contourMax95Straight)
    let corner = try #require(r.profile.error.contourMax95Corner)
    #expect(straight > 0 && corner > 0, "error figures \(straight), \(corner)")
  }

  /// The start's cut-out and panel construction reach the reduced profile, which is then written in schema 0.4; a start
  /// with neither stays in 0.3.
  @Test func reductionCarriesCutoutAndPanel() throws {
    let cam = Rig.camera(roll: 0.02)
    let m = try measure(renderPhoto(Rig.targetScene(), camera: cam, seed: 21), camera: cam)
    let hole = try syntheticHoleProfile()
    func reduce(cutout: Cutout?, panel: PanelConstruction?) throws -> Profile {
      try reduceStations(
        [m.stations], homographyRMS: [m.rms], method: .edgeIntegration,
        key: ProfileKey(
          modelIdentifier: "Test1,1", panelWidth: 600, panelHeight: 300, displayVendor: 0, displayProduct: 0),
        fingerprint: Fingerprint(reportedNotch: nil, scale: 2), id: "carry", scope: .device, contributor: "test",
        date: "2026-11-03", evidenceDigest: SHA256.hash([1]).prefixed, cutout: cutout, panel: panel
      ).profile
    }
    let carried = try reduce(cutout: hole.cutout, panel: hole.panel)
    #expect(carried.cutout == .hole(.interior) && carried.panel == hole.panel)
    #expect(carried.schema == Profile.cutoutSchemaVersion && carried.resolvedCutout.kind == .hole)
    let plain = try reduce(cutout: nil, panel: nil)
    #expect(plain.cutout == nil && plain.panel == nil && plain.schema == Profile.schemaVersion)
  }

  @Test func knownLensDistortionIsCorrected() throws {
    let cam = Rig.camera()
    let lens = RadialDistortion(
      k1: -0.05, k2: 0, centre: Point(x: Double(cam.width) / 2, y: Double(cam.height) / 2), scale: Double(cam.width) / 2
    )
    var options = PhotoOptions()
    options.distortion = lens
    let photo = renderPhoto(Rig.targetScene(), camera: cam, options: options, seed: 4)
    let corrected = stationErrors(try measure(photo, camera: cam, lens: lens).stations, truth: Rig.truth)
    #expect(rms(corrected.straight) <= 0.06, "corrected straight RMS \(rms(corrected.straight))")
    #expect(rms(corrected.corner) <= 0.08, "corrected corner RMS \(rms(corrected.corner))")
    // ignoring the lens, the fiducials no longer fit one homography, and the photo is refused
    #expect(throws: MeasureError.self) { try measure(photo, camera: cam) }
  }

  /// The occluder 5 px (0.5 mm) above the pixels, seen from three positions about ±11° apart: the depth is recovered
  /// within 15%, and the corrected contour matches the orthographic truth.
  @Test func depthFromThreeViewingAngles() throws {
    let depth = 5.0
    let cams = [-800.0, 0, 800].map { Rig.camera(dx: $0) }
    var perCamera: [[EdgeStation]] = []
    for (i, cam) in cams.enumerated() {
      let photo = renderPhoto(Rig.targetScene(depth: depth), camera: cam, seed: 10 + UInt64(i))
      perCamera.append(try measure(photo, camera: cam).stations)
    }
    let base = perCamera[1]
    let measured = base.indices.filter { !base[$0].fixed }
    let offsets = measured.map { s in perCamera.map { ($0[s].point - base[s].point).dot(base[s].normal) } }
    let fit = try fitDepth(
      points: measured.map { base[$0].point }, normals: measured.map { base[$0].normal }, offsets: offsets,
      cameras: cams.map(\.centre))
    #expect(abs(fit.d - depth) / depth < 0.15, "d \(fit.d) ± \(fit.sigma)")
    let inner = measured.filter { base[$0].point.y >= 1.5 }
    let corrected = inner.map { correctParallax(base[$0].point, camera: cams[1].centre, depth: fit.d) }
    let err = corrected.map { signedDistance($0, Rig.truth) }
    #expect(abs(meanOf(err)) <= 0.03 && rms(err) <= 0.08, "corrected mean \(meanOf(err)), RMS \(rms(err))")
    // uncorrected, even straight on, each edge is pushed away from the camera by d·tanθ: about 0.13 px at the sides
    let raw = inner.map { signedDistance(base[$0].point, Rig.truth) }
    #expect(meanOf(raw) > meanOf(err) + 0.02, "raw mean \(meanOf(raw)) against corrected \(meanOf(err))")
  }

  @Test func reductionIsDeterministic() throws {
    let cam = Rig.camera()
    let photo = renderPhoto(Rig.targetScene(), camera: cam, seed: 5)
    func once() throws -> [UInt8] {
      let (stations, hRMS) = try measure(photo, camera: cam)
      let digest = try evidenceDigest(items: [photo.bytes], parameters: .object(["method": .string("edge")]))
      let r = try reduceStations(
        [stations], homographyRMS: [hRMS], method: .edgeIntegration,
        key: ProfileKey(
          modelIdentifier: "Test1,1", panelWidth: 600, panelHeight: 300, displayVendor: 0, displayProduct: 0),
        fingerprint: Fingerprint(reportedNotch: nil, scale: 2), id: nil, scope: .device, contributor: "test",
        date: "2026-11-03", evidenceDigest: digest)
      #expect(try validateProfile(bytes: try r.profile.fileBytes()).problems == [])
      return try r.profile.fileBytes()
    }
    #expect(try once() == once())
  }

  // MARK: vertex bounds

  static let boundKey = ProfileKey(
    modelIdentifier: "Test1,1", panelWidth: 600, panelHeight: 300, displayVendor: 0, displayProduct: 0)

  func reduced(_ per: [[EdgeStation]], hRMS: Double = 0) throws -> Profile {
    try reduceStations(
      per, homographyRMS: per.map { _ in hRMS }, method: .edgeIntegration, key: Self.boundKey,
      fingerprint: Fingerprint(reportedNotch: nil, scale: 2), id: "bound", scope: .device, contributor: "test",
      date: "2026-11-03", evidenceDigest: SHA256.hash([1]).prefixed
    ).profile
  }

  /// `base` stations seen in `offsets.count` photos, each photo's point moved along the normal by its offset at the
  /// station `index`, every station carrying line spread `spread`.
  func photos(_ base: [EdgeStation], offsets: (Int, Int) -> Double, count: Int, spread: Double) -> [[EdgeStation]] {
    (0..<count).map { j in
      base.indices.map { i in
        let s = base[i]
        let o = s.fixed ? 0 : offsets(i, j)
        return EdgeStation(point: s.point + s.normal * o, normal: s.normal, spread: spread, fixed: s.fixed)
      }
    }
  }

  /// The contour's vertex of each station: the vertex at the median of the station's photos (the reduction keeps its
  /// measured vertices where they are and writes others between them).
  func vertexIndices(_ p: Profile, _ per: [[EdgeStation]]) throws -> [Int] {
    func cell(_ x: Double, _ y: Double) -> [Int] { [Int((x * 100).rounded(.down)), Int((y * 100).rounded(.down))] }
    var grid: [[Int]: [Int]] = [:]
    for (k, v) in p.contour.enumerated() { grid[cell(v.x, v.y), default: []].append(k) }
    return try per[0].indices.map { i in
      let mx = medianOf(per.map { $0[i].point.x })
      let my = medianOf(per.map { $0[i].point.y })
      let c = cell(mx, my)
      var found: Int?
      for dx in -1...1 {
        for dy in -1...1 {
          for k in grid[[c[0] + dx, c[1] + dy]] ?? [] where hypot(p.contour[k].x - mx, p.contour[k].y - my) < 0.002 {
            found = k
          }
        }
      }
      return try #require(found, "station \(i) at \(mx), \(my) has no vertex")
    }
  }

  func axisAligned(_ s: EdgeStation) -> Bool { !s.fixed && max(abs(s.normal.dx), abs(s.normal.dy)) > 1 - 1e-9 }

  func baseStations() throws -> [EdgeStation] {
    let cam = Rig.camera(roll: 0.02)
    return try measure(renderPhoto(Rig.targetScene(), camera: cam, seed: 31), camera: cam).stations
  }

  /// One station's sigma, from `count` photos whose offsets there are `offsets`, as the reduction states it.
  func sigma(_ base: [EdgeStation], at index: Int, offsets: [Double], spread: Double = 0.01, hRMS: Double = 0) throws
    -> Double
  {
    let per = photos(base, offsets: { i, j in i == index ? offsets[j] : 0 }, count: offsets.count, spread: spread)
    let p = try reduced(per, hRMS: hRMS)
    return try #require(p.contour[try vertexIndices(p, per)[index]].sigma)
  }

  func sampleSD(_ v: [Double]) -> Double {
    let m = meanOf(v)
    return (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count - 1)).squareRoot()
  }

  /// The half-width is Student's t for the photos' n - 1 degrees of freedom times the photos' spread over the square
  /// root of n, widened for a median of three or more: sigma is that over 1.96. Table values from the NIST/SEMATECH
  /// e-Handbook; above 30 degrees of freedom the expansion agrees with it to 0.002.
  @Test func halfWidthIsStudentsTForTheDegreesOfFreedom() throws {
    let base = try baseStations()
    let index = try #require(base.indices.first { axisAligned(base[$0]) })
    let published: [Int: Double] = [
      2: 12.706, 3: 4.303, 6: 2.571, 11: 2.228, 31: 2.042, 41: 2.021, 61: 2.000, 121: 1.980,
    ]
    for (n, t) in published.sorted(by: { $0.key < $1.key }) {
      let offsets = (0..<n).map { Double($0 % 5) - 2 + 0.1 * Double($0) }
      let spread = (n > 2 ? medianSpreadFactorForTests : 1) * sampleSD(offsets) / Double(n).squareRoot()
      let s = try sigma(base, at: index, offsets: offsets)
      #expect(abs(s * 1.96 / spread - t) < 0.003 * t, "\(n) photos: k \(s * 1.96 / spread), t \(t)")
    }
  }

  /// A photo-led uncertainty combined with the homography's: the degrees of freedom shrink by the Welch-Satterthwaite
  /// ratio. A lone photo, and a line spread above the photos', keep 1.96 since the lines' spread is exact.
  @Test func combinedUncertaintyUsesEffectiveDegreesOfFreedom() throws {
    let base = try baseStations()
    let index = try #require(base.indices.first { axisAligned(base[$0]) })
    let offsets = [-1.0, 0.2, 0.9]
    let u = medianSpreadFactorForTests * sampleSD(offsets) / 3.0.squareRoot()
    // homography RMS equal to the photos' spread: combined √2 u with floor(2 x 4) = 8 degrees of freedom
    let withH = try sigma(base, at: index, offsets: offsets, hRMS: u)
    #expect(abs(withH - 2.306 * 2.0.squareRoot() * u / 1.96) < 0.002, "\(withH)")
    // one photo: the lines and the homography alone
    let one = try sigma(base, at: index, offsets: [0.5], spread: 0.3, hRMS: 0.4)
    #expect(abs(one - 0.5) < 0.001, "\(one)")
    // lines wider than the photos
    let lines = try sigma(base, at: index, offsets: offsets, spread: 2 * u, hRMS: 0)
    #expect(abs(lines - 2 * u) < 0.001, "\(lines)")
  }

  /// A station's 95% half-width, 1.96 sigma, holds the truth 95% of the time for three photos whose offsets dominate
  /// the line spread: 20 000 seeded stations, none of them a corner (whose median is not along the normal).
  @Test func boundCoversWithThreePhotos() throws {
    let base = try baseStations()
    let aligned = base.indices.filter { axisAligned(base[$0]) }
    #expect(aligned.count > 200, "\(aligned.count)")
    var rng = SplitMix64(seed: 2026)
    var inside = 0
    var total = 0
    while total < 20_000 {
      let draws: [[Double]] = (0..<3).map { _ in base.indices.map { _ in 0.1 * rng.gaussian() } }
      let per = photos(base, offsets: { i, j in draws[j][i] }, count: 3, spread: 0.01)
      let p = try reduced(per)
      let at = try vertexIndices(p, per)
      for i in aligned {
        let v = p.contour[at[i]]
        let error = (v.point - base[i].point).dot(base[i].normal)
        total += 1
        if abs(error) <= 1.96 * (v.sigma ?? 0) { inside += 1 }
      }
    }
    let share = Double(inside) / Double(total)
    print("camera bound coverage, three photos: \(share) of \(total)")
    #expect(share >= 0.945 && share <= 0.975, "\(share)")
  }

  /// Rendered sessions of three photos, each from another pose: the contour's vertices lie within 1.96 sigma of the
  /// truth at least 94% of the time, straight and corner vertices separately.
  @Test func renderedSessionsKeepTheirVerticesWithinTheirBounds() throws {
    var inside = [false: 0, true: 0]
    var total = [false: 0, true: 0]
    for session in 0..<4 {
      var per: [[EdgeStation]] = []
      var rmsH: [Double] = []
      for photo in 0..<3 {
        let cam = Rig.camera(dx: Double(100 * photo), roll: 0.01 * Double(1 + photo))
        let seed = UInt64(100 + 10 * session + photo)
        let m = try measure(renderPhoto(Rig.targetScene(), camera: cam, seed: seed), camera: cam)
        per.append(m.stations)
        rmsH.append(m.rms)
      }
      let p = try reduceStations(
        per, homographyRMS: rmsH, method: .edgeIntegration, key: Self.boundKey,
        fingerprint: Fingerprint(reportedNotch: nil, scale: 2), id: "session\(session)", scope: .device,
        contributor: "test", date: "2026-11-03", evidenceDigest: SHA256.hash([UInt8(session)]).prefixed
      ).profile
      let corners = curvedVertices(p.polygon)
      for (i, v) in p.contour.enumerated() where (v.sigma ?? 0) > 0 && v.y >= 1.5 {
        total[corners[i], default: 0] += 1
        if abs(signedDistance(v.point, Rig.truth)) <= 1.96 * (v.sigma ?? 0) { inside[corners[i], default: 0] += 1 }
      }
    }
    for corner in [false, true] {
      let share = Double(inside[corner] ?? 0) / Double(max(1, total[corner] ?? 0))
      print("camera vertex coverage, \(corner ? "corner" : "straight"): \(share) of \(total[corner] ?? 0)")
      #expect((total[corner] ?? 0) > 100, "\(total)")
      #expect(share >= 0.94, "\(corner ? "corner" : "straight") vertices: \(share)")
    }
  }
}

@Suite(.serialized) struct PhotometryTests {
  /// Renders the 16 grid phases and a dark frame, reduces each, and returns the measured coverage.
  func measure(gain: (@Sendable (Point<PanelPixels>) -> Double)? = nil, stripes: [(Double, Double)]? = nil) throws
    -> [MeasuredCoverage]
  {
    let cam = Rig.camera(scale: 4)
    let area = PixelRect(x: 188, y: 0, width: 224, height: 52)
    let layout = PhotometryLayout(area: area, referenceClearance: 3)
    var options = PhotoOptions()
    options.blur = 1.2
    let h = cam.homography
    func scene(_ phase: GridPhase?) -> SyntheticScene {
      var s = SyntheticScene(
        emission: { x, y in
          guard let phase, x >= area.x, x < area.maxX, y >= area.y, y < area.maxY else { return 0 }
          return phase.lit(x: x, y: y) ? 0.8 : 0
        }, occluder: Rig.truth)
      if let gain { s.gain = gain }
      if let stripes { s.stripes = stripes }
      return s
    }
    let dark = renderPhoto(scene(nil), camera: cam, options: options, seed: 99)
    var out: [MeasuredCoverage] = []
    for (i, phase) in GridPhase.all().enumerated() {
      let photo = renderPhoto(scene(phase), camera: cam, options: options, seed: 100 + UInt64(i))
      out += try phaseCoverage(
        photo: photo, dark: dark, phase: phase, layout: layout, homography: h,
        distance: { x, y in signedDistance(Point(x: Double(x) + 0.5, y: Double(y) + 0.5), Rig.start) })
    }
    return out
  }

  func truthCoverage(_ m: [MeasuredCoverage]) -> [Double] {
    let box = PixelRect(x: 188, y: 0, width: 224, height: 52)
    let t = rasterize(Rig.truth, bounds: box)
    return m.map { t[($0.y - box.y) * box.width + ($0.x - box.x)] }
  }

  @Test func coverageAndContourFromSingleSubpixelGrids() throws {
    let measured = try measure()
    let truth = truthCoverage(measured)
    let err = zip(measured, truth).map { $0.value - $1 }
    // edge pixels only: those neither fully covered nor clear in the truth
    let edge = zip(err, truth).filter { $0.1 > 0.01 && $0.1 < 0.99 }.map(\.0)
    #expect(rms(err) <= 0.03, "coverage RMS \(rms(err))")
    #expect(rms(edge) <= 0.06, "edge-pixel coverage RMS \(rms(edge))")
    let map = CoverageMap(area: PixelRect(x: 188, y: 0, width: 224, height: 52), measured: measured) { x, y in
      signedDistance(Point(x: Double(x) + 0.5, y: Double(y) + 0.5), Rig.start) < 0 ? 1 : 0
    }
    var o = EdgeOptions()
    o.reach = 4
    let stations = try measureEdges(
      map.field, start: Rig.start, panelWidth: Rig.panelWidth, panelHeight: Rig.panelHeight, options: o)
    let e = stationErrors(stations, truth: Rig.truth)
    #expect(abs(meanOf(e.straight)) <= 0.05, "straight bias \(meanOf(e.straight))")
    #expect(maxAbs(e.straight) <= 0.15, "straight max \(maxAbs(e.straight))")
    #expect(maxAbs(e.corner) <= 0.25, "corner max \(maxAbs(e.corner))")
  }

  /// A smooth 10% brightness ramp across the area (local dimming, vignetting) is absorbed by the reference fit.
  @Test func smoothGainFieldDoesNotBiasCoverage() throws {
    let measured = try measure(gain: { p in 0.9 + 0.2 * (p.x - 188) / 224 })
    let err = zip(measured, truthCoverage(measured)).map { $0.value - $1 }
    #expect(rms(err) <= 0.03 && abs(meanOf(err)) <= 0.01, "RMS \(rms(err)), mean \(meanOf(err))")
  }

  @Test func channelsAverageEqually() throws {
    let a = [MeasuredCoverage(x: 1, y: 1, value: 0.2, sigma: 0.01)]
    let b = [MeasuredCoverage(x: 1, y: 1, value: 0.5, sigma: 0.01)]
    let c = [MeasuredCoverage(x: 1, y: 1, value: 0.8, sigma: 0.01)]
    let m = try combineChannels([a, b, c])
    #expect(abs(m[0].value - 0.5) < 1e-12)
    #expect(throws: MeasureError.self) { try combineChannels([a, [MeasuredCoverage(x: 2, y: 1, value: 0, sigma: 0)]]) }
  }
}

@Suite(.serialized) struct SessionTests {
  /// A whole photometry session through `reduceSession`: target photo, 16 phases, and a dark frame, read through the
  /// loader; the profile is measured, valid, carries coverage, and its contour matches the truth.
  @Test func photometrySessionReducesToAMeasuredProfile() throws {
    let cam = Rig.camera(scale: 4)
    var options = PhotoOptions()
    options.blur = 1.2
    let key = ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: Rig.panelWidth, panelHeight: Rig.panelHeight, displayVendor: 0,
      displayProduct: 0)
    let start = try Profile(
      id: "start", key: key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      contour: Rig.start.map { ContourVertex(x: $0.x, y: $0.y, sigma: 1) }, status: .seed, scope: .device
    ).sealed()
    let phases: [JSONValue] = GridPhase.all().enumerated().map { i, p in
      .object(["dx": .integer(p.dx), "dy": .integer(p.dy), "photo": .string("p\(i)")])
    }
    let session = try Session.decode(
      .object([
        "method": .string("photometry"), "scope": .string("device"), "contributor": .string("test"),
        "date": .string("2026-11-03"), "key": start.json["key"]!, "fingerprint": start.json["fingerprint"]!,
        "start": .string("start"), "photos": .array([.string("target")]), "phases": .array(phases),
        "dark": .string("dark"),
        "photometry": .object(["pitch": .integer(4), "margin": .integer(12), "referenceClearance": .integer(3)]),
      ]))
    // the frames the target tool draws for this session, photographed through the forward model
    let plan = try targetPlan(session.targetSpec, start: start)
    func photograph(_ frame: TargetFrame, seed: UInt64) -> LinearImage {
      let levels = targetLevels(frame, plan: plan, panelWidth: Rig.panelWidth, panelHeight: Rig.panelHeight)
      let scene = SyntheticScene(
        emission: { x, y in
          x >= 0 && x < Rig.panelWidth && y >= 0 && y < Rig.panelHeight && levels[y * Rig.panelWidth + x] == 255
            ? 0.8 : 0
        }, occluder: Rig.truth)
      return LinearImage(channels: [renderPhoto(scene, camera: cam, options: options, seed: seed)])
    }
    var files: [String: LinearImage] = [:]
    files["target"] = photograph(plan.frames[0], seed: 300)
    files["dark"] = photograph(plan.frames[1], seed: 301)
    for (i, frame) in plan.frames.dropFirst(2).enumerated() {
      files["p\(i)"] = photograph(frame, seed: 310 + UInt64(i))
    }
    let load: EvidenceLoader = { name in
      guard let image = files[name] else { throw NotchedError(.file, "no \(name)") }
      return (writePFM(image), image)
    }
    let r = try reduceSession(session, startProfile: start, load: load)
    #expect(r.profile.status == .measured && r.profile.measurements.first?.method == .photometry)
    #expect(try validateProfile(bytes: try r.profile.fileBytes()).problems == [])
    #expect((r.profile.coverage?.count ?? 0) > 1000 && r.profile.error.coverageRMS != nil)
    let err = r.profile.contour.filter { ($0.sigma ?? 0) > 0 && $0.y >= 1.5 }.map {
      signedDistance($0.point, Rig.truth)
    }
    #expect(abs(meanOf(err)) <= 0.05 && rms(err) <= 0.1, "mean \(meanOf(err)), RMS \(rms(err))")
    // the same evidence again: the same bytes
    #expect(try reduceSession(session, startProfile: start, load: load).profile.fileBytes() == r.profile.fileBytes())
  }

  /// A start profile of cut-out kind none has no contour: the session is refused with a `profile` error, not a trap.
  @Test func sessionRefusesANoneStart() throws {
    let none = try syntheticNoneProfile()
    let session = try Session.decode(
      .object([
        "method": .string("edge-integration"), "scope": .string("device"), "contributor": .string("test"),
        "date": .string("2026-11-03"), "key": none.json["key"]!, "fingerprint": none.json["fingerprint"]!,
        "start": .string("start"), "photos": .array([.string("target")]),
      ]))
    let load: EvidenceLoader = { _ in throw NotchedError(.file, "not reached") }
    do {
      _ = try reduceSession(session, startProfile: none, load: load)
      Issue.record("reduceSession did not throw")
    } catch let e as NotchedError {
      #expect(e.code == .profile && e.message.contains("cutout kind none"), "\(e)")
    }
  }

  @Test func sessionErrorsAreUsageErrors() {
    #expect(throws: NotchedError.self) { try Session.decode(.object(["method": .string("probe")])) }
  }

  /// A photometry pitch below 1 is refused before any phase range is built on it.
  @Test(arguments: [0, -1])
  func photometryPitchBelowOneIsRefused(_ pitch: Int) throws {
    let start = try syntheticProfile()
    let document: JSONValue = .object([
      "method": .string("photometry"), "scope": .string("device"), "contributor": .string("test"),
      "date": .string("2026-11-03"), "key": start.json["key"]!, "fingerprint": start.json["fingerprint"]!,
      "start": .string("start"), "photos": .array([.string("target")]),
      "phases": .array([.object(["dx": .integer(0), "dy": .integer(0), "photo": .string("p")])]),
      "photometry": .object(["pitch": .integer(pitch)]),
    ])
    #expect(throws: NotchedError.self) { try Session.decode(document) }
  }
}
