// Reported geometry and a profile never share a Swift type: passing one where the other is expected must not compile.
// These tests type-check small programs against the built modules.
import Foundation
import Testing

/// The newest directory of built modules holding NotchedMac, or nil.
private let builtModules: URL? = {
  let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent(".build")
  let fm = FileManager.default
  var found: [(URL, Date)] = []
  for triple in (try? fm.contentsOfDirectory(at: build, includingPropertiesForKeys: nil)) ?? [] {
    for config in ["debug", "release"] {
      let dir = triple.appendingPathComponent(config).appendingPathComponent("Modules")
      let module = dir.appendingPathComponent("NotchedMac.swiftmodule")
      if let date = (try? fm.attributesOfItem(atPath: module.path))?[.modificationDate] as? Date {
        found.append((dir, date))
      }
    }
  }
  return found.max { $0.1 < $1.1 }?.0
}()

/// Type-checks `source` with the library modules imported; returns the exit status and the compiler's output.
private func typecheck(_ source: String) throws -> (Int32, String) {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
    "notched-reported-typecheck-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  let file = dir.appendingPathComponent("main.swift")
  try Data(("import NotchedCore\nimport NotchedDesign\nimport NotchedMac\n" + source).utf8).write(to: file)
  let p = Process()
  p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  p.arguments = ["swiftc", "-typecheck", "-I", builtModules!.path, file.path]
  let pipe = Pipe()
  p.standardOutput = pipe
  p.standardError = pipe
  try p.run()
  let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  p.waitUntilExit()
  return (p.terminationStatus, out)
}

@Suite(.enabled(if: builtModules != nil, "needs the built modules")) struct ReportedTypeTests {
  /// Positive controls: the same imports compile when the types are used where they belong, so a failure below is the
  /// type system's, not a missing module.
  @Test func recordCompilesWhereItBelongs() throws {
    let (status, out) = try typecheck(
      """
      func f(_ r: ReportedGeometry) -> Rect<PanelPixels>? { r.cutoutRectangle }
      func g(_ n: Notch) -> Bool { n.source == .reportedGeometry }
      func h(_ p: Profile, _ d: DisplayFacts) -> Notch? { Notch(display: d, profiles: [p]) }
      func k(_ p: Profile, _ r: ReportedGeometry) throws -> ReportedComparison { try ReportedComparison(profile: p, record: r) }
      """)
    #expect(status == 0, "\(out)")
  }

  @Test(arguments: [
    "func f(_ r: ReportedGeometry) throws { _ = try NotchContour(profile: r) }",
    "func f(_ r: ReportedGeometry, _ d: DisplayFacts) { _ = Notch(display: d, profiles: [r]) }",
    "func f(_ r: ReportedGeometry) { _ = authoritative(r) }",
    "func f(_ r: ReportedGeometry) throws { _ = try coverageRaster(r, mode: DisplayMode(width: 1, height: 1)) }",
    "func f(_ r: ReportedGeometry) { _ = mostTrusted([r]) }",
    "func f(_ r: ReportedGeometry) { let p: Profile = r; _ = p }",
    "func f(_ p: Profile) { let r: ReportedGeometry = p; _ = r }",
    "func f(_ r: ReportedGeometry) { _ = r.contour }",
    "func f(_ r: ReportedGeometry, _ p: Profile) { _ = r == p }",
  ])
  func aRecordNeverPassesAsAProfile(_ source: String) throws {
    let (status, out) = try typecheck(source)
    #expect(status != 0, "\(source) compiled")
    #expect(out.contains("error:"), "\(out)")
    #expect(out.contains("ReportedGeometry"), "\(out)")
  }
}
