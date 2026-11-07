import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Saves `image` as `name` in the folder `NOTCHFIT_SNAPSHOTS` names, when it is set, to look at.
func snapshot(_ image: CGImage, _ name: String) throws {
  guard let dir = ProcessInfo.processInfo.environment["NOTCHFIT_SNAPSHOTS"] else { return }
  try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
  let url = URL(fileURLWithPath: dir).appendingPathComponent(name)
  guard let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    return
  }
  CGImageDestinationAddImage(out, image, nil)
  CGImageDestinationFinalize(out)
}
