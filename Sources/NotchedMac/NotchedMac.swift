// NotchedMac: display identification and evidence images on macOS. Reads display facts from Core Graphics, IOKit
// flags, and NSScreen; never requests Screen Recording or microphone access.
import Accelerate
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

/// Reads a picture as 8-bit sRGB through ImageIO, alpha not premultiplied. Every image is converted to sRGB by vImage,
/// which converts straight colour, so no premultiply and divide round trip touches the values, and an ink given as a hex
/// colour always means sRGB; colours outside sRGB's gamut are clipped. An image with no colour profile is read as sRGB,
/// and the result's `sourceColorSpace` says `untagged`.
///
/// `acceptingSize`, when given, is called with the picture's pixel size from the file's properties before any pixel is
/// decoded, and may throw to refuse the picture. A picture over 32768 a side or 2^28 pixels is refused at that point too.
public func loadSRGBImage(_ url: URL, acceptingSize: ((_ width: Int, _ height: Int) throws -> Void)? = nil) throws
  -> SRGBImage
{
  guard let data = FileManager.default.contents(atPath: url.path) else {
    throw NotchedError(.file, "cannot read \(url.lastPathComponent)")
  }
  guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
    throw NotchedError(.file, "\(url.lastPathComponent) is not an image ImageIO can decode")
  }
  // the size comes from the file's properties, so that an oversize picture is refused before any pixel is decoded
  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
  if let pw = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
    let ph = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
  {
    guard pw > 0, ph > 0, pw <= 32768, ph <= 32768, pw <= (1 << 28) / ph else {
      throw NotchedError(.file, "\(url.lastPathComponent): \(pw)×\(ph) px is too large to read")
    }
    try acceptingSize?(pw, ph)
  }
  guard let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    throw NotchedError(.file, "\(url.lastPathComponent) is not an image ImageIO can decode")
  }
  let w = decoded.width
  let h = decoded.height
  guard w > 0, h > 0, w <= 32768, h <= 32768, w * h <= 1 << 28 else {
    throw NotchedError(.file, "\(url.lastPathComponent): \(w)×\(h) px is too large to read")
  }
  guard let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { throw NotchedError(.file, "no sRGB colour space") }
  var image = decoded
  let sourceName: String
  // A file declares a colour space by an embedded profile or, for a few formats, a tag. ImageIO gives a file that
  // declares nothing the sRGB space, and for a PNG even the profile name "sRGB IEC61966-2.1", so each container is told
  // apart by what it can carry:
  //   PNG: no sRGB, gAMA, or cHRM chunk, and ImageIO read sRGB (an iCCP of another profile would read as that profile).
  //   every other container (TIFF, ...): no profile name, and no EXIF ColorSpace tag.
  // ImageIO gives a JPEG with no profile the sRGB profile and its name, so it cannot be told from a tagged one: it is
  // reported as sRGB, not untagged, with the same values.
  // A PNG whose only declaration is an iCCP of the sRGB profile itself reads as untagged: ImageIO gives no way to tell
  // it from none, and the numbers mean the same either way.
  let png = properties?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
  let profileName = properties?[kCGImagePropertyProfileName] as? String
  let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any]
  // A greyscale file that declares nothing gets ImageIO's generic grey space instead of sRGB, so for grey the space
  // read must be that one.
  // A palette (indexed) PNG reads as an indexed space over the space its palette is declared in, so that base space is
  // the one judged and named.
  let space = decoded.colorSpace.map { $0.model == .indexed ? ($0.baseColorSpace ?? $0) : $0 }
  let readName = space?.name as String?
  let readsAsUndeclared =
    readName == CGColorSpace.sRGB as String || readName == CGColorSpace.genericGrayGamma2_2 as String
  let declaresNothing: Bool
  if let png {
    declaresNothing =
      png[kCGImagePropertyPNGsRGBIntent] == nil && png[kCGImagePropertyPNGGamma] == nil
      && png[kCGImagePropertyPNGChromaticities] == nil && readsAsUndeclared
  } else {
    declaresNothing = profileName == nil && exif?[kCGImagePropertyExifColorSpace] == nil
  }
  // an untagged greyscale picture is read as sRGB grey: its levels are taken as they are, not converted from a grey space
  let greyIsSRGB = declaresNothing && space?.model == .monochrome
  if declaresNothing, let declared = space, declared.model == .rgb || greyIsSRGB {
    sourceName = SRGBImage.untagged
  } else if let declared = space, let name = declared.name as String? {
    sourceName = name
  } else if let declared = space {
    // a profile ImageIO has no name for: the profile's own description
    sourceName = profileName ?? (declared.copyICCData() == nil ? "unnamed" : "ICC profile")
  } else {
    // no profile: the numbers are sRGB's, so tag them rather than let a default space convert them
    sourceName = SRGBImage.untagged
    guard let tagged = decoded.copy(colorSpace: srgb) else {
      throw NotchedError(.file, "cannot read \(url.lastPathComponent) as sRGB")
    }
    image = tagged
  }
  // vImage converts to straight-alpha 8-bit RGBA in sRGB (CoreGraphics has no such bitmap, only a premultiplied one,
  // whose divide-back loses colour at low alpha). Untagged grey keeps its own space, so its levels pass through
  // unchanged, and is expanded to RGB below.
  let bytesPerPixel = greyIsSRGB ? 2 : 4
  guard
    var format = vImage_CGImageFormat(
      bitsPerComponent: 8, bitsPerPixel: bytesPerPixel * 8,
      colorSpace: greyIsSRGB ? (decoded.colorSpace ?? srgb) : srgb,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue))
  else { throw NotchedError(.file, "cannot convert \(url.lastPathComponent) to sRGB") }
  var buffer = vImage_Buffer()
  guard vImageBuffer_InitWithCGImage(&buffer, &format, nil, image, vImage_Flags(kvImageNoFlags)) == kvImageNoError
  else { throw NotchedError(.file, "cannot convert \(url.lastPathComponent) to sRGB") }
  defer { free(buffer.data) }
  guard Int(buffer.width) == w, Int(buffer.height) == h else {
    throw NotchedError(.file, "cannot convert \(url.lastPathComponent) to sRGB")
  }
  let pixels = buffer.data.bindMemory(to: UInt8.self, capacity: buffer.rowBytes * h)
  var rgba = [UInt8](repeating: 0, count: w * h * 4)
  for y in 0..<h {
    for x in 0..<w {
      let s = y * buffer.rowBytes + x * bytesPerPixel
      let d = (y * w + x) * 4
      for c in 0..<3 { rgba[d + c] = pixels[s + (greyIsSRGB ? 0 : c)] }
      rgba[d + 3] = pixels[s + bytesPerPixel - 1]
    }
  }
  return SRGBImage(width: w, height: h, rgba: rgba, sourceColorSpace: sourceName)
}
