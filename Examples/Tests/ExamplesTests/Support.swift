import CoreGraphics
import Foundation
import ImageIO
import NotchedCore
import Testing
import UniformTypeIdentifiers

let repositoryRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent()

/// The synthetic seed vector: a 368×64 px notch at x 1328 on a 3024×1964 panel, key Test1,1. Not a measurement of any
/// device.
let seedVector = repositoryRoot.appendingPathComponent("vectors/profile-synthetic-seed.json")

func syntheticSeed() throws -> Profile { try loadProfile(atPath: seedVector.path) }

/// `profile` promoted to `status` in memory, with the fields that status needs, and sealed again. For tests only: the
/// geometry is the synthetic seed's, not a measurement.
func promoted(_ profile: Profile, to status: ProfileStatus, id: String) throws -> Profile {
  var p = profile
  p.id = id
  p.status = status
  if status.isAuthoritative {
    p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
    p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: "2026-11-04", contributor: "test")]
    p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  }
  return try p.sealed()
}

/// A new empty directory under the temporary directory.
func scratch() throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-examples-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  return dir
}

/// Where visual snapshots go: the directory in `NOTCHED_SNAPSHOTS`, or nowhere when it is not set.
let snapshotDirectory: URL? = ProcessInfo.processInfo.environment["NOTCHED_SNAPSHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

/// Writes `image` as a PNG at `url`.
func writePNG(_ image: CGImage, to url: URL) throws {
  let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
  CGImageDestinationAddImage(dest, image, nil)
  #expect(CGImageDestinationFinalize(dest))
}

/// Saves `image` as `name` in the snapshot directory, when one is set.
func snapshot(_ image: CGImage, _ name: String) throws {
  guard let dir = snapshotDirectory else { return }
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  try writePNG(image, to: dir.appendingPathComponent(name))
}

/// An image's pixels as sRGB RGBA8, premultiplied, top row first.
struct Pixels {
  let width: Int
  let height: Int
  let bytes: [UInt8]

  init(_ image: CGImage) throws {
    width = image.width
    height = image.height
    let ctx = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    bytes = Array(UnsafeBufferPointer(start: ctx.data!.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
  }

  init(contentsOf url: URL) throws {
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    try self.init(try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)))
  }

  /// Red, green, blue, and alpha at (x, y), y down.
  subscript(x: Int, y: Int) -> [Int] {
    let o = (y * width + x) * 4
    return bytes[o..<(o + 4)].map(Int.init)
  }
}
