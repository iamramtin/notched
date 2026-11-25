import Foundation
import Testing

private let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appendingPathComponent("scripts/check-release-version.sh")

private func run(_ executable: String, _ arguments: [String], in directory: URL) throws -> (
  status: Int32, stderr: String
) {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: executable)
  process.arguments = arguments
  process.currentDirectoryURL = directory
  let errors = Pipe()
  process.standardError = errors
  process.standardOutput = FileHandle.nullDevice
  try process.run()
  let data = errors.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

private func git(_ arguments: [String], in directory: URL) throws {
  let result = try run(
    "/usr/bin/env",
    ["git", "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"] + arguments,
    in: directory)
  try #require(result.status == 0, "git \(arguments) failed: \(result.stderr)")
}

/// A temporary repository whose Notched.swift holds `version`.
private func repository(version: String) throws -> URL {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  let source = directory.appendingPathComponent("Sources/NotchedCore")
  try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
  try "public enum Notched {\n  public static let version = \"\(version)\"\n}\n"
    .write(to: source.appendingPathComponent("Notched.swift"), atomically: true, encoding: .utf8)
  try git(["init", "-q"], in: directory)
  try git(["add", "."], in: directory)
  try git(["commit", "-q", "-m", "version"], in: directory)
  return directory
}

private func check(_ arguments: [String], in directory: URL) throws -> (status: Int32, stderr: String) {
  try run("/bin/sh", [script.path] + arguments, in: directory)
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

  @Test func usageAndBadRevExitTwo() throws {
    let repo = try repository(version: "0.3.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    #expect(try check([], in: repo).status == 2)
    #expect(try check(["0.3.0", "HEAD", "extra"], in: repo).status == 2)
    #expect(try check(["0.3.0", "no-such-rev"], in: repo).status == 2)
  }

  @Test func worksPipedThroughShellFromAnotherRepository() throws {
    let repo = try repository(version: "0.3.0")
    defer { try? FileManager.default.removeItem(at: repo) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", "cat '\(script.path)' | sh -s -- 0.3.0 HEAD"]
    process.currentDirectoryURL = repo
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
  }
}
