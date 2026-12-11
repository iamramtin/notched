// Golden file for the design library on top-edge contours: free rectangles, fits and distances for every synthetic
// shape, as numbers in shortest round-trip text, so equal text is equal bits. They pin what existed before interior
// contours were handled. Every line is compared byte for byte, except the `fit` lines, which are compared as numbers
// (see `fitLinesMatch`); elsewhere than macOS every line is compared as numbers (see `numbersMatch`). Regenerate
// with NOTCHED_WRITE_GOLDEN=1 from a release build and review the diff.
import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import Testing

private let goldenFile = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(
  "Golden/design-shapes.json")

private func text(_ d: Double) -> String { "\(d)" }

private func lines(for shape: String, _ points: [Point<PanelPixels>]) throws -> [String] {
  let c = try Shapes.contour(points)
  var out: [String] = []
  func rect(_ r: Rect<PanelPixels>) -> String { [r.x, r.y, r.width, r.height].map(text).joined(separator: ",") }
  for clearance in [0.0, 2, 4, 16] {
    for band in [nil, 32.0, 64.0] {
      // the sides a top-edge contour has; `above` belongs to interior contours and is not part of this golden
      for side in [ClearanceSide.left, .right, .below] {
        let label = "\(shape) free \(side.rawValue) c=\(text(clearance)) band=\(band.map(text) ?? "nil")"
        guard let r = try c.freeRectangle(side, clearance: clearance, bandHeight: band) else {
          out.append("\(label) none")
          continue
        }
        let params = r.derivation.parameters.keys.sorted().map { k in
          "\(k)=\(String(decoding: (try? r.derivation.parameters[k]!.canonicalCompact()) ?? [], as: UTF8.self))"
        }
        out.append("\(label) rect=\(rect(r.rect)) op=\(r.derivation.operation) \(params.joined(separator: " "))")
      }
    }
  }
  for kind in ModelFit.Kind.allCases {
    let f = try c.fitModel(kind)
    let m = f.model
    out.append(
      "\(shape) fit \(kind.rawValue) model=\([m.left, m.right, m.depth, m.cornerRadius, m.exponent, m.shoulderRadius].map(text).joined(separator: ",")) max=\(text(f.maxDeviation)) rms=\(text(f.rms))"
    )
  }
  let b = try c.fitBezier()
  out.append("\(shape) bezier curves=\(b.curves.count) max=\(text(b.maxDeviation))")
  var rng = SplitMix64(seed: 99)
  for _ in 0..<50 {
    let p = Point<PanelPixels>(
      x: 1100 + 900 * Double(rng.next() % 10_000) / 10_000, y: -20 + 160 * Double(rng.next() % 10_000) / 10_000)
    let r = c.distance(to: p)
    out.append(
      "\(shape) distance \(text(p.x)),\(text(p.y)) d=\(text(r.distance)) nearest=\(text(r.nearest.x)),\(text(r.nearest.y))"
    )
  }
  return out
}

/// Compares the `fit` lines of a debug build, on macOS, as numbers with a relative tolerance of 1e-6.
///
/// Why it holds: a fit line holds the least-squares result, which a debug build reaches through a different order of
/// floating-point operations than the release build the golden was written from, so it differs in the last digits and,
/// for the weakly determined parameters of the asymmetric and staircase fits, up to 7e-8 relative (measured in a debug
/// build on the Air, 2026-12-11), so 1e-6 leaves a margin of more than 10x. A change in the fit itself moves the
/// numbers by far more than 1e-6, and every non-fit line (free rectangles, bezier counts and deviations, distances)
/// stays byte for byte.
private func fitLinesMatch(_ a: String, _ b: String) -> Bool {
  let separators = CharacterSet(charactersIn: " ,=\"")
  let x = a.components(separatedBy: separators)
  let y = b.components(separatedBy: separators)
  guard x.count == y.count else { return false }
  return zip(x, y).allSatisfy { p, q in
    if p == q { return true }
    guard let u = Double(p), let v = Double(q) else { return false }
    return abs(u - v) <= 1e-6 * max(abs(u), abs(v))
  }
}

/// Used off macOS only. Measured on Linux (swift:6.0.3): fit parameters differ from the macOS golden by up to 9e-7
/// while the residuals agree to 1e-13, so the numbers match within 1e-5.
private func numbersMatch(_ a: String, _ b: String) -> Bool {
  let separators = CharacterSet(charactersIn: " ,=\"")
  let x = a.components(separatedBy: separators)
  let y = b.components(separatedBy: separators)
  guard x.count == y.count else { return false }
  return zip(x, y).allSatisfy { p, q in
    if p == q { return true }
    guard let u = Double(p), let v = Double(q) else { return false }
    return abs(u - v) <= 1e-5
  }
}

@Suite struct DesignGoldenTests {
  @Test func topEdgeResultsMatchTheGoldenFile() throws {
    var all: [String] = []
    for (name, points) in Shapes.all { all += try lines(for: name, points) }
    let body =
      "[\n" + all.map { "  \"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" }.joined(separator: ",\n") + "\n]\n"
    if ProcessInfo.processInfo.environment["NOTCHED_WRITE_GOLDEN"] == "1" {
      try FileManager.default.createDirectory(
        at: goldenFile.deletingLastPathComponent(), withIntermediateDirectories: true)
      try body.write(to: goldenFile, atomically: true, encoding: .utf8)
      return
    }
    let expected = try String(contentsOf: goldenFile, encoding: .utf8)
    #if os(macOS)
      let a = body.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
      let e = expected.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
      #expect(a.count == e.count)
      for (p, q) in zip(a, e) {
        if p.contains(" fit ") {
          #expect(fitLinesMatch(p, q), "\(p)")
        } else {
          #expect(p == q, "\(p)")
        }
      }
    #else
      let a = body.split(separator: "\n").map(String.init)
      let e = expected.split(separator: "\n").map(String.init)
      #expect(a.count == e.count)
      for (p, q) in zip(a, e) { #expect(numbersMatch(p, q), "\(p)") }
    #endif
  }
}
