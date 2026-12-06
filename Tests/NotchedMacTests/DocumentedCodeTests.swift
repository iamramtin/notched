// The Swift programs in the README, the design guide, and the Swift guide compile against the built modules, so they cannot drift from
// the API.
import Foundation
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The newest directory of built modules holding NotchedMac, or nil.
private let builtModules: URL? = {
  let fm = FileManager.default
  var found: [(URL, Date)] = []
  let build = packageRoot.appendingPathComponent(".build")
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

/// The fenced `swift` blocks in a document that are whole programs: those with an import.
private func programs(in document: String) throws -> [String] {
  let text = try String(contentsOf: packageRoot.appendingPathComponent(document), encoding: .utf8)
  return text.components(separatedBy: "```").enumerated()
    .filter { $0.offset % 2 == 1 && $0.element.hasPrefix("swift\n") }
    .map { String($0.element.dropFirst(6)) }
    .filter { $0.split(separator: "\n").contains { $0.hasPrefix("import ") } }
}

/// Type-checks `source` as a program's main file, in the Swift 6 language mode; the exit status and the compiler's
/// output.
private func typecheck(_ source: String) throws -> (Int32, String) {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-docs-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  let file = dir.appendingPathComponent("main.swift")
  try Data(source.utf8).write(to: file)
  let p = Process()
  p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  p.arguments = ["swiftc", "-typecheck", "-swift-version", "6", "-I", builtModules!.path, file.path]
  let pipe = Pipe()
  p.standardOutput = pipe
  p.standardError = pipe
  try p.run()
  let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  p.waitUntilExit()
  return (p.terminationStatus, out)
}

@Suite(.enabled(if: builtModules != nil, "needs the built modules")) struct DocumentedCodeTests {
  @Test(arguments: ["README.md", "docs/design.md", "docs/swift.md"])
  func everyProgramCompiles(_ document: String) throws {
    let found = try programs(in: document)
    #expect(!found.isEmpty, "no Swift program in \(document)")
    for source in found {
      let (status, out) = try typecheck(source)
      #expect(status == 0, "\(document):\n\(source)\n\(out)")
    }
  }
}
