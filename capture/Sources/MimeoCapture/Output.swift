// Output: PNG files at the display's resolution, the notch copy's record in its PNG metadata, the clipboard, file
// names from the template, and the folder.
import AppKit
import ImageIO
import MimeoCore
import NotchedCore
import UniformTypeIdentifiers

/// PNG bytes for `image`, marked at 72 dpi × `scale` so it opens at its size in points, with `description` (JSON)
/// in the PNG's Description text.
public func pngData(_ image: CGImage, scale: Double, description: String? = nil) throws -> Data {
  let data = NSMutableData()
  guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
    throw NotchedError(.encoder, "cannot make a PNG")
  }
  var png: [CFString: Any] = [kCGImagePropertyPNGSoftware: "Mimeo \(Mimeo.version)"]
  if let description { png[kCGImagePropertyPNGDescription] = description }
  let props: [CFString: Any] = [
    kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale, kCGImagePropertyPNGDictionary: png,
  ]
  CGImageDestinationAddImage(dest, image, props as CFDictionary)
  guard CGImageDestinationFinalize(dest) else { throw NotchedError(.encoder, "cannot write the PNG") }
  return data as Data
}

/// The PNG Description text of an image file's data, if any.
public func pngDescription(_ data: Data) -> String? {
  guard let src = CGImageSourceCreateWithData(data as CFData, nil),
    let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
    let png = props[kCGImagePropertyPNGDictionary] as? [CFString: Any]
  else { return nil }
  return png[kCGImagePropertyPNGDescription] as? String
}

/// The folder captures are saved in: `output.folder` with `~` expanded when set; otherwise the folder macOS saves
/// screenshots to (`location` in com.apple.screencapture); otherwise the Desktop.
public func outputFolder(_ setting: String, home: URL, screencaptureLocation: String?) -> URL {
  func expand(_ path: String) -> URL {
    if path == "~" { return home }
    if path.hasPrefix("~/") { return home.appendingPathComponent(String(path.dropFirst(2)), isDirectory: true) }
    return URL(fileURLWithPath: path, isDirectory: true)
  }
  if !setting.isEmpty { return expand(setting) }
  if let loc = screencaptureLocation, !loc.isEmpty { return expand(loc) }
  return home.appendingPathComponent("Desktop", isDirectory: true)
}

/// macOS's screenshot folder setting, if set.
public func screencaptureLocation() -> String? {
  CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String
}

/// Puts a PNG on the pasteboard, with TIFF beside it for apps that read only that.
@MainActor
public func copyImage(png: Data, image: CGImage, to pasteboard: NSPasteboard = .general) {
  pasteboard.clearContents()
  let item = NSPasteboardItem()
  item.setData(png, forType: .png)
  if let tiff = NSBitmapImageRep(cgImage: image).tiffRepresentation { item.setData(tiff, forType: .tiff) }
  pasteboard.writeObjects([item])
}

/// Puts a file on the pasteboard, as Finder's Copy does.
@MainActor
public func copyFile(_ url: URL, to pasteboard: NSPasteboard = .general) {
  pasteboard.clearContents()
  pasteboard.writeObjects([url as NSURL])
}

/// Writes `data` atomically, making the folder.
public func write(_ data: Data, to url: URL) throws {
  do {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
  } catch {
    throw NotchedError(.file, "cannot write \(url.path): \(error.localizedDescription)")
  }
}

/// What a still capture produced.
public struct StillResult: @unchecked Sendable {
  public let path: URL?
  public let notchPath: URL?
  public let notch: JSONValue
  public let still: Still
  public let clipboard: Bool

  /// The result as the app reports it.
  public var json: JSONValue {
    .object([
      "ok": .bool(true), "kind": .string("screenshot"), "path": path.map { .string($0.path) } ?? .null,
      "notchPath": notchPath.map { .string($0.path) } ?? .null, "notch": notch,
      "width": .integer(still.image.width), "height": .integer(still.image.height),
      "rect": .array([
        .integer(still.rect.x), .integer(still.rect.y), .integer(still.rect.width), .integer(still.rect.height),
      ]),
      "display": .integer(Int(still.display.displayID)), "scale": .number(still.scale), "clipboard": .bool(clipboard),
    ])
  }
}

/// Saves and copies a still as the settings say: `name.png`, and `name.notch.png` with the notch drawn in when
/// `notch.copy` is on and the display's profile allows it. The clipboard gets the notch copy when there is one.
@MainActor
public func deliver(
  _ still: Still, settings: Settings, profile: Profile?, region: String, date: Date = Date(),
  home: URL = FileManager.default.homeDirectoryForCurrentUser, pasteboard: NSPasteboard = .general
) throws -> StillResult {
  let plan = notchPlan(
    enabled: settings.notchCopy, profile: profile, display: still.display.key, mode: still.display.mode,
    capture: still.rect)
  let record = notchRecord(plan, mode: still.display.mode)
  var copy: CGImage?
  if case .success(let p) = plan {
    copy = notchCopy(of: still.image, plan: p)
    if copy == nil { throw NotchedError(.encoder, "cannot read the captured pixels to draw the notch") }
  }
  let raw = try pngData(still.image, scale: still.scale)
  let mimeo = try copy.map {
    try pngData($0, scale: still.scale, description: String(decoding: try record.canonicalCompact(), as: UTF8.self))
  }
  var path: URL?
  var notchPath: URL?
  if settings.save {
    let folder = outputFolder(settings.folder, home: home, screencaptureLocation: screencaptureLocation())
    let name = settings.screenshotTemplate.name(
      date: date, kind: "screenshot", display: still.display.fileLabel, region: region)
    let url = availableURL(in: folder, name: name, ext: "png", companions: ["notch.png"]) {
      FileManager.default.fileExists(atPath: $0.path)
    }
    try write(raw, to: url)
    path = url
    if let mimeo {
      let n = url.deletingPathExtension().appendingPathExtension("notch.png")
      try write(mimeo, to: n)
      notchPath = n
    }
    if settings.openAfter { NSWorkspace.shared.open(notchPath ?? url) }
  }
  if settings.clipboard { copyImage(png: mimeo ?? raw, image: copy ?? still.image, to: pasteboard) }
  return StillResult(path: path, notchPath: notchPath, notch: record, still: still, clipboard: settings.clipboard)
}
