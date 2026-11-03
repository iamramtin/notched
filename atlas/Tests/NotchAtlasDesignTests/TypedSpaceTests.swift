// Mixing coordinate spaces must not compile. These tests type-check small programs against the built modules.
import Foundation
import NotchAtlasDesign
import Testing

/// The newest directory of built modules holding NotchAtlasDesign, or nil.
let builtModules: URL? = {
  let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent(".build")
  let fm = FileManager.default
  var found: [(URL, Date)] = []
  for triple in (try? fm.contentsOfDirectory(at: build, includingPropertiesForKeys: nil)) ?? [] {
    for config in ["debug", "release"] {
      let dir = triple.appendingPathComponent(config).appendingPathComponent("Modules")
      let module = dir.appendingPathComponent("NotchAtlasDesign.swiftmodule")
      if let date = (try? fm.attributesOfItem(atPath: module.path))?[.modificationDate] as? Date {
        found.append((dir, date))
      }
    }
  }
  return found.max { $0.1 < $1.1 }?.0
}()

/// Type-checks `source`; returns the exit status and the compiler's output.
func typecheck(_ source: String) throws -> (Int32, String) {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notchatlas-typecheck-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  let file = dir.appendingPathComponent("main.swift")
  try Data(("import NotchAtlasCore\nimport NotchAtlasDesign\n" + source).utf8).write(to: file)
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

@Suite(.enabled(if: builtModules != nil, "needs the built modules")) struct TypedSpaceTests {
  @Test func matchingSpacesCompile() throws {
    let (status, out) = try typecheck(
      """
      let g = DisplayGeometry(panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964,
                              pointWidth: 1512, pointHeight: 982)
      let p = Point<PanelPixels>(x: 1, y: 2)
      let q: Point<GlobalPoints> = g.panelToGlobal.apply(p)
      let path = DesignPath<PanelPixels>(loops: [[p, p, p]]).transformed(by: g.panelToPoints)
      _ = (q, path)
      """)
    #expect(status == 0, "\(out)")
  }

  @Test(arguments: [
    // a panel point through a framebuffer transform
    "let t: Transform<FramebufferPixels, DisplayPoints> = .scale(1, 1)\n_ = t.apply(Point<PanelPixels>(x: 0, y: 0))",
    // a difference of points in two spaces
    "_ = Point<PanelPixels>(x: 0, y: 0) - Point<DisplayPoints>(x: 0, y: 0)",
    // a point result assigned to the wrong space
    "let t: Transform<PanelPixels, DisplayPoints> = .scale(1, 1)\nlet q: Point<GlobalPoints> = t.apply(Point<PanelPixels>(x: 0, y: 0))\n_ = q",
    // a design path transformed from the wrong space
    "let t: Transform<FramebufferPixels, ViewLocal> = .scale(1, 1)\n_ = DesignPath<PanelPixels>(loops: []).transformed(by: t)",
    // chaining transforms that do not meet
    "let a: Transform<PanelPixels, FramebufferPixels> = .scale(1, 1)\nlet b: Transform<DisplayPoints, GlobalPoints> = .scale(1, 1)\n_ = a.then(b)",
  ])
  func mixedSpacesDoNotCompile(_ source: String) throws {
    let (status, out) = try typecheck(source)
    #expect(status != 0)
    #expect(out.contains("error:"), "\(out)")
  }
}
