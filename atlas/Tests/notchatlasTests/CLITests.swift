import Foundation
import NotchAtlasCore
import Testing

/// The built `notchatlas` binary, beside the test bundle (macOS) or test executable (Linux) in the build products
/// directory.
private func binary() throws -> URL {
  #if os(macOS)
    let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    let products = Bundle.main.bundleURL
  #endif
  let url = products.appendingPathComponent("notchatlas")
  try #require(FileManager.default.isExecutableFile(atPath: url.path), "no notchatlas at \(url.path)")
  return url
}

private final class Marker {}

private func runCLI(_ arguments: [String]) throws -> (status: Int32, stdout: String) {
  let process = Process()
  process.executableURL = try binary()
  process.arguments = arguments
  let out = Pipe()
  process.standardOutput = out
  process.standardError = Pipe()
  try process.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

@Test func versionPrintsLibraryVersion() throws {
  let result = try runCLI(["--version"])
  #expect(result.status == 0)
  #expect(result.stdout == NotchAtlas.version + "\n")
}

@Test func unknownArgumentIsUsageError() throws {
  #expect(try runCLI(["--nope"]).status == 2)
}
