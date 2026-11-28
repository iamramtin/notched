import Foundation
import Testing

private let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appendingPathComponent("scripts/check-release-version.sh")

/// Runs a process with git's user and system configuration switched off, so the tests do not depend on the
/// machine's git setup. `environment` adds to that.
private func run(
  _ executable: String, _ arguments: [String], in directory: URL, environment: [String: String] = [:]
) throws -> (status: Int32, stderr: String) {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: executable)
  process.arguments = arguments
  process.currentDirectoryURL = directory
  process.environment = ProcessInfo.processInfo.environment
    .merging(["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]) { _, isolated in isolated }
    .merging(environment) { _, added in added }
  let errors = Pipe()
  process.standardError = errors
  process.standardOutput = FileHandle.nullDevice
  try process.run()
  let data = errors.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

private func git(_ arguments: [String], in directory: URL) throws {
  let result = try run("/usr/bin/env", ["git"] + arguments, in: directory)
  try #require(result.status == 0, "git \(arguments) failed: \(result.stderr)")
}

private func temporaryDirectory() throws -> URL {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  return directory
}

private func infoPlist(version: String) -> String {
  """
  <?xml version="1.0" encoding="UTF-8"?>
  <plist version="1.0">
  <dict>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleShortVersionString</key>
    <string>\(version)</string>
  </dict>
  </plist>

  """
}

/// A temporary repository whose Notched.swift holds `version` and whose two app Info.plist files hold `measure` and
/// `notchFit` (both default to `version`). A nil plist version leaves that file out.
private func repository(version: String, measure: String? = "", notchFit: String? = "") throws -> URL {
  let directory = try temporaryDirectory()
  let source = directory.appendingPathComponent("Sources/NotchedCore")
  try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
  try "public enum Notched {\n  public static let version = \"\(version)\"\n}\n"
    .write(to: source.appendingPathComponent("Notched.swift"), atomically: true, encoding: .utf8)
  for (app, plist) in [("Measure", measure), ("NotchFit", notchFit)] {
    guard let plist else { continue }
    let folder = directory.appendingPathComponent("apps/\(app)/Resources")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try infoPlist(version: plist.isEmpty ? version : plist)
      .write(to: folder.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
  }
  try git(["init", "-q"], in: directory)
  try git(["config", "user.name", "t"], in: directory)
  try git(["config", "user.email", "t@example.com"], in: directory)
  try git(["config", "commit.gpgsign", "false"], in: directory)
  try git(["add", "."], in: directory)
  try git(["commit", "-q", "-m", "version"], in: directory)
  return directory
}

private func check(
  _ arguments: [String], in directory: URL, environment: [String: String] = [:]
) throws -> (status: Int32, stderr: String) {
  try run("/bin/sh", [script.path] + arguments, in: directory, environment: environment)
}

@Suite struct ReleaseVersionScriptTests {
  @Test func equalExitsZero() throws {
    let repo = try repository(version: "0.3.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    #expect(try check(["0.3.0"], in: repo).status == 0)
    #expect(try check(["0.3.0", "HEAD"], in: repo).status == 0)
  }

  @Test func differExitsOneNamingBoth() throws {
    let repo = try repository(version: "0.0.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    let result = try check(["0.3.0"], in: repo)
    #expect(result.status == 1)
    #expect(result.stderr.contains("0.3.0") && result.stderr.contains("0.0.0"))
  }

  @Test func measurePlistDifferingExitsOneNamingTheFile() throws {
    let repo = try repository(version: "0.4.0", measure: "0.0.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    let result = try check(["0.4.0"], in: repo)
    #expect(result.status == 1)
    #expect(result.stderr.contains("apps/Measure/Resources/Info.plist") && result.stderr.contains("0.0.0"))
    #expect(!result.stderr.contains("NotchFit"))
  }

  @Test func notchFitPlistDifferingExitsOneNamingTheFile() throws {
    let repo = try repository(version: "0.4.0", notchFit: "0.1.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    let result = try check(["0.4.0"], in: repo)
    #expect(result.status == 1)
    #expect(result.stderr.contains("apps/NotchFit/Resources/Info.plist") && result.stderr.contains("0.1.0"))
    #expect(!result.stderr.contains("Measure"))
  }

  @Test func everyMismatchIsNamed() throws {
    let repo = try repository(version: "0.3.0", measure: "0.0.0", notchFit: "0.1.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    let result = try check(["0.4.0"], in: repo)
    #expect(result.status == 1)
    #expect(result.stderr.contains("Notched.version is 0.3.0"))
    #expect(result.stderr.contains("Measure/Resources/Info.plist"))
    #expect(result.stderr.contains("NotchFit/Resources/Info.plist"))
  }

  @Test func missingPlistExitsTwo() throws {
    let noMeasure = try repository(version: "0.4.0", measure: nil)
    let noNotchFit = try repository(version: "0.4.0", notchFit: nil)
    defer {
      try? FileManager.default.removeItem(at: noMeasure)
      try? FileManager.default.removeItem(at: noNotchFit)
    }
    #expect(try check(["0.4.0"], in: noMeasure).status == 2)
    #expect(try check(["0.4.0"], in: noNotchFit).status == 2)
  }

  @Test func plistWithoutVersionKeyExitsTwoNamingTheFile() throws {
    let repo = try repository(version: "0.4.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    let plist = repo.appendingPathComponent("apps/Measure/Resources/Info.plist")
    try infoPlist(version: "0.4.0").replacingOccurrences(of: "CFBundleShortVersionString", with: "CFBundleName")
      .write(to: plist, atomically: true, encoding: .utf8)
    try git(["commit", "-q", "-a", "-m", "plist without the version key"], in: repo)
    let result = try check(["0.4.0"], in: repo)
    #expect(result.status == 2)
    #expect(result.stderr.contains("no CFBundleShortVersionString in apps/Measure/Resources/Info.plist"))
  }

  @Test func usageAndBadRevExitTwo() throws {
    let repo = try repository(version: "0.3.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    #expect(try check([], in: repo).status == 2)
    #expect(try check(["0.3.0", "HEAD", "extra"], in: repo).status == 2)
    #expect(try check(["0.3.0", "no-such-rev"], in: repo).status == 2)
  }

  /// Feeds the script to `sh -s` on standard input, as the Releasing section of CONTRIBUTING.md does. An empty input would exit 0
  /// too, so the input is checked first.
  private func piped(_ arguments: String, in directory: URL) throws -> (status: Int32, stderr: String) {
    let text = try String(contentsOf: script, encoding: .utf8)
    try #require(text.contains("Notched.version"), "the script to pipe is empty or wrong")
    return try run("/bin/sh", ["-c", "cat '\(script.path)' | sh -s -- \(arguments)"], in: directory)
  }

  @Test func pipedMatchExitsZero() throws {
    let repo = try repository(version: "0.3.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    #expect(try piped("0.3.0 HEAD", in: repo).status == 0)
  }

  @Test func pipedMismatchExitsOneNamingBoth() throws {
    let repo = try repository(version: "0.0.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    let result = try piped("0.3.0 HEAD", in: repo)
    #expect(result.status == 1)
    #expect(result.stderr.contains("0.3.0") && result.stderr.contains("0.0.0"))
  }

  @Test func repositoryFromEnvironmentWhenOutsideAnyRepository() throws {
    let repo = try repository(version: "0.3.0")
    let elsewhere = try temporaryDirectory()
    defer {
      try? FileManager.default.removeItem(at: repo)
      try? FileManager.default.removeItem(at: elsewhere)
    }
    let environment = ["NOTCHED_REPO": repo.path]
    #expect(try check(["0.3.0"], in: elsewhere, environment: environment).status == 0)
    #expect(try check(["0.4.0"], in: elsewhere, environment: environment).status == 1)
  }
}
