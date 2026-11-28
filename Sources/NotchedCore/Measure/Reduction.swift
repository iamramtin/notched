// Reduction: evidence to a profile. Measured stations become the contour, their spreads its sigmas, and the error
// figures are computed per segment (straight, or curved: corners and shoulders, by ContourCurvature) from those
// sigmas. Deterministic: the same
// evidence and tool version give byte-identical output.
import Foundation

/// The 95th percentile of `v`, by nearest rank; nil for an empty list.
public func percentile95(_ v: [Double]) -> Double? {
  guard !v.isEmpty else { return nil }
  let s = v.sorted()
  return s[min(s.count - 1, Int((0.95 * Double(s.count)).rounded(.up)) - 1)]
}

/// What a reduction made and how well.
public struct Reduction: Sendable {
  public let profile: Profile
  /// Per vertex: whether it lies on a corner.
  public let corners: [Bool]
  /// Fixed (border) stations, not measured.
  public let fixedStations: Int
}

/// Combines stations measured in one or more photos of the same session (same start, same stations) into a
/// profile. Each vertex is the median of the photos' points. Its 95% half-width is Student's t for the degrees of
/// freedom times the combined uncertainty: the larger of the photos' spread (standard deviation across photos over √n,
/// widened by √(π/2) for the median of three or more) and the parallel lines' spread, combined with the homography
/// RMS. Its sigma is that half-width over 1.96, so 1.96 sigma is always the 95% bound. The error figures are 1.96
/// sigma at the 95th percentile on straight and corner vertices. `cutout` and `panel` are
/// carried into the profile, which is written in schema 0.4 when either is set.
public func reduceStations(
  _ perPhoto: [[EdgeStation]], homographyRMS: [Double], method: MeasurementMethod, key: ProfileKey,
  fingerprint: Fingerprint, id: String?, scope: ProfileScope, contributor: String, date: String,
  evidenceDigest: String, coverage: [CoveragePixel]? = nil, coverageRMS: Double? = nil, parallax: Parallax? = nil,
  cutout: Cutout? = nil, panel: PanelConstruction? = nil
) throws -> Reduction {
  guard let first = perPhoto.first, perPhoto.allSatisfy({ $0.count == first.count }) else {
    throw MeasureError.input("every photo must have the same stations")
  }
  let hRMS = homographyRMS.max() ?? 0
  var vertices: [ContourVertex] = []
  vertices.reserveCapacity(first.count)
  for s in first.indices {
    let pts = perPhoto.map { $0[s].point }
    let mx = median(pts.map(\.x))
    let my = median(pts.map(\.y))
    if first[s].fixed {
      vertices.append(ContourVertex(x: mx, y: my, sigma: 0))
      continue
    }
    let n = first[s].normal
    let along = pts.map { ($0 - Point(x: mx, y: my)).dot(n) }
    let mean = along.reduce(0, +) / Double(along.count)
    let sd =
      along.count > 1 ? (along.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(along.count - 1)).squareRoot() : 0
    let photos = along.count
    let photoSpread = (photos > 2 ? medianSpreadFactor : 1) * sd / Double(photos).squareRoot()
    let lineSpread = median(perPhoto.map { $0[s].spread })
    // the photos' spread has n - 1 degrees of freedom, the lines' spread and the homography's are taken as exact
    let photosLead = photos > 1 && photoSpread > lineSpread
    let leading = photosLead ? photoSpread : lineSpread
    let combined = (leading * leading + hRMS * hRMS).squareRoot()
    let dof = photosLead ? welchSatterthwaite(spread: leading, combined: combined, dof: photos - 1) : nil
    vertices.append(ContourVertex(x: mx, y: my, sigma: studentT975(dof: dof) * combined / 1.96))
  }
  var corners = curvedVertices(vertices.map(\.point))
  var measuredFlags = first.map { !$0.fixed }
  (vertices, corners, measuredFlags) = subdivide(vertices, corners: corners, measured: measuredFlags)
  let measured = vertices.indices.filter { measuredFlags[$0] }
  let straight = measured.filter { !corners[$0] }.map { 1.96 * (vertices[$0].sigma ?? 0) }
  let corner = measured.filter { corners[$0] }.map { 1.96 * (vertices[$0].sigma ?? 0) }
  let error = ProfileError(
    contourMax95Straight: percentile95(straight) ?? 0, contourMax95Corner: percentile95(corner) ?? 0,
    coverageRMS: coverageRMS)
  let resolvedID =
    id ?? "\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight)-\(evidenceDigest.dropFirst(7).prefix(12))"
  let profile = try Profile(
    id: resolvedID, key: key, fingerprint: fingerprint, contour: vertices, coverage: coverage, status: .measured,
    scope: scope, error: error, parallax: parallax,
    measurements: [Measurement(method: method, version: Notched.version, date: date, contributor: contributor)],
    evidenceDigest: evidenceDigest, cutout: cutout, panel: panel
  ).sealed()
  return Reduction(profile: profile, corners: corners, fixedStations: first.filter(\.fixed).count)
}

/// The standard deviation of a median of three or more normal samples over that of their mean, in the limit (π/2)^½;
/// finite sample sizes lie below it for odd counts. For even counts the reduction's median is the upper middle value,
/// which is biased, so the factor is not conservative there (four photos: an RMS ratio near 1.34 against 1.25).
let medianSpreadFactor = (Double.pi / 2).squareRoot()

/// The effective degrees of freedom of a combined uncertainty whose one part, `spread`, has `dof` degrees of freedom
/// and whose others are exact (Welch-Satterthwaite, JCGM 100:2008 G.4.1), rounded down; nil is infinite.
func welchSatterthwaite(spread: Double, combined: Double, dof: Int) -> Int? {
  guard spread > 0 else { return nil }
  let ratio = combined / spread
  let effective = Double(dof) * ratio * ratio * ratio * ratio
  return effective >= 1e6 ? nil : max(1, Int(effective.rounded(.down)))
}

/// The two-sided 95% point of Student's t for `dof` degrees of freedom: tabulated to 30 (NIST/SEMATECH e-Handbook
/// 1.3.6.7.2), a Cornish-Fisher expansion above it, 1.96 for nil (infinite).
func studentT975(dof: Int?) -> Double {
  let table: [Double] = [
    12.706, 4.303, 3.182, 2.776, 2.571, 2.447, 2.365, 2.306, 2.262, 2.228, 2.201, 2.179, 2.160, 2.145, 2.131, 2.120,
    2.110, 2.101, 2.093, 2.086, 2.080, 2.074, 2.069, 2.064, 2.060, 2.056, 2.052, 2.048, 2.045, 2.042,
  ]
  guard let dof else { return 1.96 }
  if dof <= table.count { return table[max(1, dof) - 1] }
  let z = 1.959964
  let v = Double(dof)
  return z + (pow(z, 3) + z) / (4 * v) + (5 * pow(z, 5) + 16 * pow(z, 3) + 3 * z) / (96 * v * v)
}

/// `vertices` with a point inserted at equal steps wherever consecutive vertices are more than the contour spacing
/// apart; inserted points take the larger sigma of their neighbours. Measured vertices are kept as they are.
@_spi(Testing) public func subdivide(_ v: [ContourVertex], corners: [Bool], measured: [Bool]) -> (
  [ContourVertex], [Bool], [Bool]
) {
  var out: [ContourVertex] = []
  var c: [Bool] = []
  var m: [Bool] = []
  for i in v.indices {
    let a = v[i]
    let b = v[(i + 1) % v.count]
    out.append(a)
    c.append(corners[i])
    m.append(measured[i])
    let gap = a.point.distance(to: b.point)
    // a margin below the limit, so rounding to 0.001 px on serialisation cannot push a gap over it
    let parts = Int((gap / (maximumContourSpacing - 0.01)).rounded(.up))
    if parts > 1 {
      for k in 1..<parts {
        let t = Double(k) / Double(parts)
        out.append(
          ContourVertex(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, sigma: max(a.sigma ?? 0, b.sigma ?? 0)))
        c.append(corners[i] || corners[(i + 1) % v.count])
        m.append(measured[i] && measured[(i + 1) % v.count])
      }
    }
  }
  return (out, c, m)
}

/// A digest over evidence: each item's own SHA-256, sorted, then the reduction's parameters, hashed together. The
/// order photos are given in does not change it.
public func evidenceDigest(items: [[UInt8]], parameters: JSONValue) throws -> String {
  var h = SHA256()
  for d in items.map({ SHA256.hash($0).hex }).sorted() { h.update(Array(d.utf8)) }
  h.update(try parameters.canonicalCompact())
  return h.finalize().prefixed
}

extension Luma {
  /// The pixel values as little-endian bytes, for digests of in-memory evidence.
  public var bytes: [UInt8] {
    var out: [UInt8] = []
    out.reserveCapacity(pixels.count * 4 + 8)
    for v in [UInt32(width), UInt32(height)] { withUnsafeBytes(of: v.littleEndian) { out += $0 } }
    for p in pixels { withUnsafeBytes(of: p.bitPattern.littleEndian) { out += $0 } }
    return out
  }
}
