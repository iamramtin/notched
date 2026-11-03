// Reduction: evidence to a profile. Measured stations become the contour, their spreads its sigmas, and the error
// figures are computed per segment (straight or corner, by curvature) from those sigmas. Deterministic: the same
// evidence and tool version give byte-identical output.
import Foundation

/// Whether each contour vertex is on a corner: the turning over ±`window` px of arc exceeds what a radius of
/// `straightRadius` px would turn. Found from the shape, not assumed.
public func cornerMask(_ pts: [Point<PanelPixels>], spacing: Double, window: Double = 2, straightRadius: Double = 200)
  -> [Bool]
{
  let n = pts.count
  let k = max(1, Int((window / spacing).rounded()))
  return pts.indices.map { i in
    let a = pts[(i - k + n * k) % n]
    let b = pts[i]
    let c = pts[(i + k) % n]
    let t1 = (b - a).unit
    let t2 = (c - b).unit
    let turn = abs(atan2(t1.dx * t2.dy - t1.dy * t2.dx, t1.dot(t2)))
    let arc = a.distance(to: b) + b.distance(to: c)
    return arc > 0 && turn / arc > 1 / straightRadius
  }
}

/// Whether each station is on a corner, from the start contour's normals: the turning over ±`window` px of arc
/// exceeds what a radius of `straightRadius` px would turn.
public func cornerMask(
  normals: [Vector<PanelPixels>], spacing: Double, window: Double = 2, straightRadius: Double = 200
)
  -> [Bool]
{
  let n = normals.count
  let k = max(1, Int((window / spacing).rounded()))
  return normals.indices.map { i in
    let a = normals[(i - k + n * k) % n]
    let b = normals[(i + k) % n]
    let turn = abs(atan2(a.dx * b.dy - a.dy * b.dx, a.dot(b)))
    return turn / (2 * Double(k) * spacing) > 1 / straightRadius
  }
}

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
/// profile. Each vertex is the median of the photos' points; its sigma is the larger of the photos' spread
/// (standard deviation across photos, over √n) and the parallel lines' spread, combined with the homography RMS.
/// The error figures are 1.96 sigma at the 95th percentile on straight and corner vertices.
public func reduceStations(
  _ perPhoto: [[EdgeStation]], homographyRMS: [Double], method: MeasurementMethod, key: ProfileKey,
  fingerprint: Fingerprint, id: String?, scope: ProfileScope, contributor: String, date: String,
  evidenceDigest: String, coverage: [CoveragePixel]? = nil, coverageRMS: Double? = nil, parallax: Parallax? = nil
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
    let photoSpread = sd / Double(along.count).squareRoot()
    let lineSpread = median(perPhoto.map { $0[s].spread })
    vertices.append(
      ContourVertex(x: mx, y: my, sigma: (pow(max(photoSpread, lineSpread), 2) + hRMS * hRMS).squareRoot()))
  }
  var corners = cornerMask(normals: first.map(\.normal), spacing: maximumContourSpacing)
  var measuredFlags = first.map { !$0.fixed }
  (vertices, corners, measuredFlags) = subdivide(vertices, corners: corners, measured: measuredFlags)
  let measured = vertices.indices.filter { measuredFlags[$0] }
  let straight = measured.filter { !corners[$0] }.map { 1.96 * vertices[$0].sigma }
  let corner = measured.filter { corners[$0] }.map { 1.96 * vertices[$0].sigma }
  let error = ProfileError(
    contourMax95Straight: percentile95(straight) ?? 0, contourMax95Corner: percentile95(corner) ?? 0,
    coverageRMS: coverageRMS)
  let resolvedID =
    id ?? "\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight)-\(evidenceDigest.dropFirst(7).prefix(12))"
  let profile = try Profile(
    id: resolvedID, key: key, fingerprint: fingerprint, contour: vertices, coverage: coverage, status: .measured,
    scope: scope, error: error, parallax: parallax,
    measurements: [Measurement(method: method, version: NotchAtlas.version, date: date, contributor: contributor)],
    evidenceDigest: evidenceDigest
  ).sealed()
  return Reduction(profile: profile, corners: corners, fixedStations: first.filter(\.fixed).count)
}

/// `vertices` with a point inserted at equal steps wherever consecutive vertices are more than the contour spacing
/// apart; inserted points take the larger sigma of their neighbours. Measured vertices are kept as they are.
func subdivide(_ v: [ContourVertex], corners: [Bool], measured: [Bool]) -> ([ContourVertex], [Bool], [Bool]) {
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
        out.append(ContourVertex(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, sigma: max(a.sigma, b.sigma)))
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
