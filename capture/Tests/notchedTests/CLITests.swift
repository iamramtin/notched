import Foundation
import NotchedCore
import Testing

/// The built `notched` binary, beside the test bundle (macOS) or test executable (Linux).
private func binary() throws -> URL {
  #if os(macOS)
    let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    let products = Bundle.main.bundleURL
  #endif
  let url = products.appendingPathComponent("notched")
  try #require(FileManager.default.isExecutableFile(atPath: url.path), "no notched at \(url.path)")
  return url
}

private final class Marker {}

@Test func versionPrintsTheVersion() throws {
  let process = Process()
  process.executableURL = try binary()
  process.arguments = ["--version"]
  let out = Pipe()
  process.standardOutput = out
  try process.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  #expect(process.terminationStatus == 0)
  #expect(String(decoding: data, as: UTF8.self) == Notched.version + "\n")
}
