import Foundation
import Testing

private let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appendingPathComponent("scripts/install.sh")

/// `scripts/install.sh` run against a stand-in clone and a scratch home, so nothing real is touched.
@Suite struct InstallScriptTests {
  struct Sandbox {
    let root: URL
    var home: URL { root.appendingPathComponent("home") }
    var bin: URL { home.appendingPathComponent("bin") }
    var rc: URL { home.appendingPathComponent("rc") }
    var clone: URL { root.appendingPathComponent("clone") }

    init() throws {
      root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let fm = FileManager.default
      try fm.createDirectory(at: root.appendingPathComponent("home"), withIntermediateDirectories: true)
      let scripts = root.appendingPathComponent("clone/scripts")
      let release = root.appendingPathComponent("clone/.build/release")
      try fm.createDirectory(at: scripts, withIntermediateDirectories: true)
      try fm.createDirectory(at: release, withIntermediateDirectories: true)
      try fm.copyItem(at: script, to: scripts.appendingPathComponent("install.sh"))
      for name in ["notched", "notched-mcp"] {
        let file = release.appendingPathComponent(name)
        try Data("#!/bin/sh\necho 0.0.0\n".utf8).write(to: file)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
      }
      try Data("alias a=b\n".utf8).write(to: root.appendingPathComponent("home/rc"))
    }

    func run(_ arguments: [String]) throws -> (status: Int32, out: String, err: String) {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/bin/sh")
      process.arguments =
        [clone.appendingPathComponent("scripts/install.sh").path, "--bin", bin.path, "--rc", rc.path] + arguments
      process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
      let out = Pipe()
      let err = Pipe()
      process.standardOutput = out
      process.standardError = err
      try process.run()
      let outData = out.fileHandleForReading.readDataToEndOfFile()
      let errData = err.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      return (
        process.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self)
      )
    }

    func rcText() throws -> String { try String(contentsOf: rc, encoding: .utf8) }
    func linkTarget(_ name: String) -> String? {
      try? FileManager.default.destinationOfSymbolicLink(atPath: bin.appendingPathComponent(name).path)
    }
    func cleanUp() { try? FileManager.default.removeItem(at: root) }
  }

  @Test func dryRunPrintsEveryChangeAndMakesNone() throws {
    let box = try Sandbox()
    defer { box.cleanUp() }
    let r = try box.run(["--dry-run"])
    #expect(r.status == 0, "\(r.err)")
    #expect(r.out.contains("would: link") && r.out.contains("would: append the PATH line"), "\(r.out)")
    #expect(!FileManager.default.fileExists(atPath: box.bin.path))
    #expect(try box.rcText() == "alias a=b\n")
    #expect(!FileManager.default.fileExists(atPath: box.rc.path + ".notched-backup"))
  }

  @Test func installIsSafeToRepeatAndRemoveUndoesIt() throws {
    let box = try Sandbox()
    defer { box.cleanUp() }
    let first = try box.run([])
    #expect(first.status == 0, "\(first.err)")
    let release = box.clone.appendingPathComponent(".build/release").resolvingSymlinksInPath().path
    #expect(box.linkTarget("notched") == release + "/notched")
    #expect(box.linkTarget("notched-mcp") == release + "/notched-mcp")
    let afterFirst = try box.rcText()
    #expect(afterFirst.hasPrefix("alias a=b\n") && afterFirst.hasSuffix("# added for notched\n"), "\(afterFirst)")
    #expect(try String(contentsOfFile: box.rc.path + ".notched-backup", encoding: .utf8) == "alias a=b\n")

    let second = try box.run([])
    #expect(second.status == 0 && !second.out.contains("link /") && !second.out.contains("append"), "\(second.out)")
    #expect(try box.rcText() == afterFirst)

    let status = try box.run(["status"])
    #expect(status.out.contains("notched: linked") && status.out.contains("rc: ") && status.out.contains("marked line"))

    let removed = try box.run(["remove"])
    #expect(removed.status == 0, "\(removed.err)")
    #expect(box.linkTarget("notched") == nil && box.linkTarget("notched-mcp") == nil)
    #expect(try !box.rcText().contains("added for notched") && box.rcText().contains("alias a=b"))
  }

  @Test func aNameThatIsNotItsOwnLinkIsLeftAlone() throws {
    let box = try Sandbox()
    defer { box.cleanUp() }
    try FileManager.default.createDirectory(at: box.bin, withIntermediateDirectories: true)
    try Data("mine".utf8).write(to: box.bin.appendingPathComponent("notched"))
    let r = try box.run([])
    #expect(r.status == 1 && r.err.contains("not this install's link"), "\(r.err)")
    #expect(try String(contentsOf: box.bin.appendingPathComponent("notched"), encoding: .utf8) == "mine")
    #expect(box.linkTarget("notched-mcp") != nil)
    let removed = try box.run(["remove"])
    #expect(removed.out.contains("keep:"), "\(removed.out)")
    #expect(try String(contentsOf: box.bin.appendingPathComponent("notched"), encoding: .utf8) == "mine")
  }
}
