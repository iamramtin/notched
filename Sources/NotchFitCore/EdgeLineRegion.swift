// The outline of the visible region of a display, traced clockwise on the panel (y down): the panel's four corners,
// the cut-out spliced into the top edge or set apart as a hole, and the named stretches of it.
import Foundation
import NotchedCore

private typealias XY = Point<PanelPixels>

struct RegionSegment {
  var name: VisualCheckSegment?
  var label: String
  var loop: Int
  var range: ClosedRange<Int>
  var unmeasured: Bool
}

struct VisibleRegion {
  /// Every loop closed: the last point repeats the first.
  var points: [Point<PanelPixels>] = []
  var loops: [Range<Int>] = []
  var segments: [RegionSegment] = []
}

/// The visible region's boundary. The border loop runs clockwise from the start of the top-left corner; a hole loop
/// runs counter-clockwise, so the visible side is on the right of both.
func visibleRegion(_ profile: Profile) throws -> VisibleRegion {
  let w = Double(profile.key.panelWidth)
  let h = Double(profile.key.panelHeight)
  var region = VisibleRegion()

  let cutout = profile.resolvedCutout
  var notchPath: [(point: XY, name: VisualCheckSegment?)]?
  var holeLoop: [XY]?
  if cutout.kind != .noCutout, !profile.contour.isEmpty {
    if cutout.attachment == .topEdge {
      notchPath = try topEdgePath(profile, named: cutout.kind == .notch)
    } else {
      let pts = profile.polygon
      holeLoop = signedArea(pts) > 0 ? pts.reversed() : pts
    }
  }

  var pending: (name: VisualCheckSegment?, label: String, from: Int)?
  func finishEdge(at index: Int) {
    if let edge = pending {
      region.segments.append(
        RegionSegment(name: edge.name, label: edge.label, loop: 0, range: edge.from...index, unmeasured: false))
    }
    pending = nil
  }
  func addCorner(_ name: PanelCornerName) throws {
    let (path, unmeasured) = try cornerPath(profile.corners?[name] ?? .notMeasured, name, width: w, height: h)
    let start = region.points.count
    finishEdge(at: start)
    region.points += path
    region.segments.append(
      RegionSegment(
        name: name.segmentName, label: name.segmentName.rawValue, loop: 0, range: start...(region.points.count - 1),
        unmeasured: unmeasured))
  }

  try addCorner(.topLeft)
  if let path = notchPath {
    pending = (.topEdge, "top edge", region.points.count - 1)
    finishEdge(at: region.points.count)
    appendCutout(path, to: &region)
    pending = (.topEdge, "top edge", region.points.count - 1)
  } else {
    pending = (.topEdge, "top edge", region.points.count - 1)
  }
  try addCorner(.topRight)
  pending = (nil, "right edge", region.points.count - 1)
  try addCorner(.bottomRight)
  pending = (nil, "bottom edge", region.points.count - 1)
  try addCorner(.bottomLeft)
  pending = (nil, "left edge", region.points.count - 1)
  region.points.append(region.points[0])
  finishEdge(at: region.points.count - 1)
  region.loops.append(0..<region.points.count)

  if let hole = holeLoop {
    let start = region.points.count
    region.points += hole
    region.points.append(hole[0])
    region.loops.append(start..<region.points.count)
    region.segments.append(
      RegionSegment(
        name: .cutoutRing, label: "hole", loop: 1, range: start...(region.points.count - 1), unmeasured: false))
  }
  return region
}

/// A corner's vertices in clockwise order, and whether it is unmeasured, in which case it is the square corner alone.
private func cornerPath(
  _ corner: PanelCorner, _ name: PanelCornerName, width: Double, height: Double
) throws -> (points: [XY], unmeasured: Bool) {
  guard let measured = corner.measuredCorner else {
    let square: XY
    switch name {
    case .topLeft: square = XY(x: 0, y: 0)
    case .topRight: square = XY(x: width, y: 0)
    case .bottomRight: square = XY(x: width, y: height)
    case .bottomLeft: square = XY(x: 0, y: height)
    }
    return ([square], true)
  }
  var path = measured.outline.map(\.point)
  guard let first = path.first, let last = path.last, path.count >= 2 else {
    throw NotchedError(.profile, "corner \(name.rawValue) is measured but its outline has fewer than two vertices")
  }
  // clockwise: left edge to top edge, top to right, right to bottom, bottom to left
  let clockwise: Bool
  switch name {
  case .topLeft: clockwise = first.y >= last.y
  case .topRight: clockwise = first.x <= last.x
  case .bottomRight: clockwise = first.y <= last.y
  case .bottomLeft: clockwise = first.x >= last.x
  }
  if !clockwise { path.reverse() }
  return (path, false)
}

/// The cut-out's boundary from its left end on the top edge to its right end, one name per vertex.
private func topEdgePath(_ profile: Profile, named: Bool) throws -> [(point: XY, name: VisualCheckSegment?)] {
  let polygon = profile.polygon
  let split = try splitAtTopEdge(polygon)
  guard let top = split.top else {
    throw NotchedError(
      .profile,
      "profile \(profile.id): a cut-out attached to the top edge needs a contour vertex on the panel's top edge")
  }
  // contour order runs from the top edge's right end to its left end, clockwise; the visible region meets it the
  // other way
  let indices = Array(split.indices.reversed())
  // a hole in the top edge is one ring, named for every vertex like a hole in the interior
  guard named else { return indices.map { (polygon[$0], .cutoutRing) } }
  let curvature = try ContourCurvature(polygon)
  let centre = (top.lowerBound + top.upperBound) / 2
  var names: [VisualCheckSegment?] = indices.map { index in
    guard let segment = curvature.vertexSegments[index] else { return nil }
    let left = (segment.side.map { $0 == .left }) ?? (polygon[index].x < centre)
    switch segment.kind {
    case .shoulder: return left ? .shoulderLeft : .shoulderRight
    case .side: return left ? .cutoutSideLeft : .cutoutSideRight
    // a rounded lower corner belongs to the bottom: no visual-check segment names it
    case .bottom, .corner: return .cutoutBottom
    case .straight: return nil
    }
  }
  // a straight stretch takes the name of the stretch before it; the first takes the one after
  for i in names.indices.dropFirst() where names[i] == nil { names[i] = names[i - 1] }
  if let firstNamed = names.first(where: { $0 != nil }) {
    for i in names.indices where names[i] == nil { names[i] = firstNamed }
  } else {
    names = names.map { _ in .cutoutBottom }
  }
  return zip(indices, names).map { (polygon[$0], $1) }
}

/// Adds the cut-out's vertices after the top-left corner and its named stretches; the stretches share their end
/// vertices.
private func appendCutout(_ path: [(point: XY, name: VisualCheckSegment?)], to region: inout VisibleRegion) {
  let base = region.points.count
  region.points += path.map(\.point)
  var start = 0
  for i in 1..<path.count + 1 {
    let boundary = i == path.count || path[i].name != path[start].name
    guard boundary else { continue }
    let name = path[start].name
    region.segments.append(
      RegionSegment(
        name: name, label: name?.rawValue ?? "cut-out", loop: 0,
        range: (base + start)...(base + min(i, path.count - 1)),
        unmeasured: false))
    start = i
  }
}
