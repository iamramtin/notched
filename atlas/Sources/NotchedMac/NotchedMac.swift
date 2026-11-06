// NotchedMac: display identification and evidence images on macOS. Reads display facts from Core Graphics, IOKit
// flags, and NSScreen; never requests Screen Recording or microphone access.
import AppKit
import CoreGraphics
import ImageIO
import NotchedCore
import UniformTypeIdentifiers

/// Module identity.
public enum NotchedMac {
  /// Version of the core library this module was built against.
  public static let coreVersion = Notched.version
}

/// What macOS reports about one display.
public struct DisplayFacts: Equatable, Sendable {
  public let displayID: UInt32
  public let isMain: Bool
  public let isBuiltIn: Bool
  public let name: String
  public let key: ProfileKey
  public let fingerprint: Fingerprint
  public let geometry: DisplayGeometry

  public init(
    displayID: UInt32, isMain: Bool, isBuiltIn: Bool, name: String, key: ProfileKey, fingerprint: Fingerprint,
    geometry: DisplayGeometry
  ) {
    self.displayID = displayID
    self.isMain = isMain
    self.isBuiltIn = isBuiltIn
    self.name = name
    self.key = key
    self.fingerprint = fingerprint
    self.geometry = geometry
  }

  /// The profile key and geometry in the profile's JSON form, plus the display's id and flags.
  public var json: JSONValue {
    let g = geometry
    var notch: JSONValue = .null
    if let r = fingerprint.reportedNotch {
      notch = .object(["x": .number(r.x), "y": .number(r.y), "width": .number(r.width), "height": .number(r.height)])
    }
    return .object([
      "displayID": .integer(Int(displayID)), "main": .bool(isMain), "builtIn": .bool(isBuiltIn), "name": .string(name),
      "key": .object([
        "modelIdentifier": .string(key.modelIdentifier), "panelWidth": .integer(key.panelWidth),
        "panelHeight": .integer(key.panelHeight), "displayVendor": .integer(key.displayVendor),
        "displayProduct": .integer(key.displayProduct),
      ]),
      "fingerprint": .object(["reportedNotch": notch, "scale": .number(fingerprint.scale)]),
      "mode": .object([
        "framebufferWidth": .integer(g.framebufferWidth), "framebufferHeight": .integer(g.framebufferHeight),
        "pointWidth": .number(g.pointWidth), "pointHeight": .number(g.pointHeight), "native": .bool(g.isNative),
      ]),
    ])
  }
}

/// The Mac's model identifier (sysctl hw.model), such as Mac17,2.
public func hardwareModel() -> String {
  var size = 0
  guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
  var buffer = [CChar](repeating: 0, count: size)
  guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "unknown" }
  return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
}

/// The panel's native pixel size: the mode IOKit flags as native (kDisplayModeNativeFlag).
public func nativePixels(_ id: CGDirectDisplayID) -> (width: Int, height: Int)? {
  let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
  guard let modes = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] else { return nil }
  let nativeFlag: UInt32 = 0x0200_0000  // kDisplayModeNativeFlag, IOKit/graphics/IOGraphicsTypes.h
  guard let native = modes.first(where: { $0.ioFlags & nativeFlag != 0 }) else { return nil }
  return (native.pixelWidth, native.pixelHeight)
}

/// Every active display's facts. Needs no permission.
@MainActor
public func activeDisplayFacts() -> [DisplayFacts] {
  var ids = [CGDirectDisplayID](repeating: 0, count: 32)
  var count: UInt32 = 0
  guard CGGetActiveDisplayList(32, &ids, &count) == .success else { return [] }
  let model = hardwareModel()
  return ids.prefix(Int(count)).compactMap { id in
    guard let mode = CGDisplayCopyDisplayMode(id) else { return nil }
    let bounds = CGDisplayBounds(id)
    let native = nativePixels(id) ?? (mode.pixelWidth, mode.pixelHeight)
    let screen = NSScreen.screens.first {
      ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
    }
    let frame = screen.map {
      Rect<GlobalPoints>(x: $0.frame.minX, y: $0.frame.minY, width: $0.frame.width, height: $0.frame.height)
    }
    var notch: Rect<DisplayPoints>?
    if let screen, let frame,
      let global = reportedNotchRect(
        screenFrame: frame, safeTop: Double(screen.safeAreaInsets.top), leftArea: screen.auxiliaryTopLeftArea.map(rect),
        rightArea: screen.auxiliaryTopRightArea.map(rect))
    {
      notch = Rect(x: global.minX - frame.minX, y: frame.maxY - global.maxY, width: global.width, height: global.height)
    }
    let geometry = DisplayGeometry(
      panelWidth: native.0, panelHeight: native.1, framebufferWidth: mode.pixelWidth,
      framebufferHeight: mode.pixelHeight,
      pointWidth: bounds.width, pointHeight: bounds.height,
      globalOrigin: Point(x: frame?.minX ?? bounds.minX, y: frame?.minY ?? 0))
    let builtIn = CGDisplayIsBuiltin(id) != 0
    return DisplayFacts(
      displayID: id, isMain: id == CGMainDisplayID(), isBuiltIn: builtIn,
      name: screen?.localizedName ?? "display \(id)",
      key: ProfileKey(
        modelIdentifier: builtIn ? model : "external", panelWidth: native.0, panelHeight: native.1,
        displayVendor: Int(CGDisplayVendorNumber(id)), displayProduct: Int(CGDisplayModelNumber(id))),
      fingerprint: Fingerprint(reportedNotch: notch, scale: geometry.scale), geometry: geometry)
  }
}

private func rect(_ r: NSRect) -> Rect<GlobalPoints> { Rect(x: r.minX, y: r.minY, width: r.width, height: r.height) }

/// Reads an evidence image as linear channels: 16-bit or float TIFF, PNG, or PFM. JPEG and HEIC are refused: their
/// tone curves and compression move edges. Colour images are converted to linear sRGB primaries and returned as
/// three channels.
public func loadEvidenceImage(_ url: URL) throws -> (bytes: [UInt8], image: LinearImage) {
  guard let data = FileManager.default.contents(atPath: url.path) else {
    throw NotchedError(.file, "cannot read \(url.lastPathComponent)")
  }
  let bytes = [UInt8](data)
  if bytes.starts(with: Array("Pf".utf8)) || bytes.starts(with: Array("PF".utf8)) { return (bytes, try readPFM(bytes)) }
  guard let source = CGImageSourceCreateWithData(data as CFData, nil),
    let type = CGImageSourceGetType(source) as String?,
    let ut = UTType(type)
  else { throw NotchedError(.file, "\(url.lastPathComponent) is not an image") }
  if ut.conforms(to: .jpeg) || ut.conforms(to: .heic) || ut.conforms(to: .heif) {
    throw NotchedError(
      .file,
      "\(url.lastPathComponent) is \(ut.preferredFilenameExtension ?? type): tone curves and compression move edges; use RAW-derived 16-bit TIFF"
    )
  }
  guard ut.conforms(to: .tiff) || ut.conforms(to: .png) else {
    throw NotchedError(.file, "\(url.lastPathComponent): only TIFF, PNG, and PFM are read")
  }
  guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
    let space = CGColorSpace(name: CGColorSpace.linearSRGB)
  else { throw NotchedError(.file, "cannot decode \(url.lastPathComponent)") }
  let w = image.width
  let h = image.height
  let info = CGBitmapInfo(
    rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue
      | CGImageByteOrderInfo.order32Little.rawValue)  // host order: every supported Mac is little-endian
  guard
    let ctx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 32, bytesPerRow: w * 16, space: space, bitmapInfo: info.rawValue
    )
  else { throw NotchedError(.file, "cannot convert \(url.lastPathComponent) to linear values") }
  ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
  guard let raw = ctx.data else { throw NotchedError(.file, "cannot convert \(url.lastPathComponent)") }
  let floats = raw.bindMemory(to: Float.self, capacity: w * h * 4)
  var planes = [[Float]](repeating: [Float](repeating: 0, count: w * h), count: 3)
  for i in 0..<(w * h) {
    for c in 0..<3 { planes[c][i] = floats[i * 4 + c] }
  }
  let grey = image.colorSpace?.model == .monochrome
  let channels = (grey ? [planes[0]] : planes).map { Luma(pixels: $0, width: w, height: h) }
  return (bytes, LinearImage(channels: channels))
}
