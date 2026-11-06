import AppKit
import Foundation
import NotchAtlasCore
import NotchAtlasMac
import NotchedCapture
import NotchedCore
import Testing

let atlasVectors = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("atlas/vectors")

func scratch() throws -> URL {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-test-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  return dir
}

/// A BGRA image filled by `pixel(x, y)`.
func image(width w: Int, height h: Int, _ pixel: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage {
  var bytes = [UInt8](repeating: 255, count: w * h * 4)
  for y in 0..<h {
    for x in 0..<w {
      let (r, g, b) = pixel(x, y)
      let o = (y * w + x) * 4
      bytes[o] = b
      bytes[o + 1] = g
      bytes[o + 2] = r
    }
  }
  let ctx = CGContext(
    data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGImageByteOrderInfo.order32Little.rawValue)!
  return ctx.makeImage()!
}

/// An image's BGRA bytes, read in its own colour space.
func bgra(_ img: CGImage) -> [UInt8] {
  var bytes = [UInt8](repeating: 0, count: img.width * img.height * 4)
  let ctx = CGContext(
    data: &bytes, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
    space: img.colorSpace!,
    bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGImageByteOrderInfo.order32Little.rawValue)!
  ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
  return bytes
}

func measuredVectorProfile() throws -> Profile {
  let bytes = [UInt8](
    try #require(
      FileManager.default.contents(atPath: atlasVectors.appendingPathComponent("profile-synthetic-seed.json").path)))
  var m = try #require(validateProfile(bytes: bytes).profile)
  m.id = "synthetic-measured"
  m.status = .measured
  m.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
  m.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: "2026-11-04", contributor: "test")]
  m.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  return try m.sealed()
}

@Suite struct OutputTests {
  @Test func pngCarriesItsResolutionAndRecord() throws {
    let img = image(width: 8, height: 4) { x, y in (UInt8(x * 30), UInt8(y * 60), 7) }
    let data = try pngData(img, scale: 2, description: #"{"applied":true}"#)
    #expect(pngDescription(data) == #"{"applied":true}"#)
    let src = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let props = try #require(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
    #expect((props[kCGImagePropertyDPIWidth] as? Double) == 144)
    let back = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
    #expect(bgra(back) == bgra(img), "PNG is lossless")
    #expect(pngDescription(try pngData(img, scale: 1)) == nil)
  }

  @Test func theFolderFallsBackToMacOSsThenTheDesktop() {
    let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
    #expect(outputFolder("~/Shots", home: home, screencaptureLocation: "/x").path == "/Users/someone/Shots")
    #expect(outputFolder("/tmp/a", home: home, screencaptureLocation: nil).path == "/tmp/a")
    #expect(outputFolder("", home: home, screencaptureLocation: "~/Pictures").path == "/Users/someone/Pictures")
    #expect(outputFolder("", home: home, screencaptureLocation: nil).path == "/Users/someone/Desktop")
  }

  @Test @MainActor func clipboardHoldsPNGAndTIFF() throws {
    let board = NSPasteboard(name: NSPasteboard.Name("notched-test-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let img = image(width: 4, height: 4) { _, _ in (1, 2, 3) }
    let png = try pngData(img, scale: 2)
    copyImage(png: png, image: img, to: board)
    #expect(board.data(forType: .png) == png)
    #expect(board.data(forType: .tiff) != nil)
  }

  /// The notch copy of a captured image is the rule itself applied to its pixels: each colour channel c under alpha a
  /// becomes (c·(255 − a) + 127) / 255, worked out here from the raster, in a capture that starts left of the notch
  /// and below the panel's top, over pixels that are not white so the rounding term counts.
  @Test func theNotchCopyIsTheCoreRule() throws {
    let profile = try measuredVectorProfile()
    let capture = PixelRect(x: 1300, y: 4, width: 120, height: 70)
    let plan = try notchPlan(
      enabled: true, profile: profile, display: profile.key, mode: DisplayMode(width: 3024, height: 1964),
      capture: capture
    ).get()
    let img = image(width: capture.width, height: capture.height) { x, y in
      (UInt8((x * 7) % 256), UInt8((y * 11) % 256), 200)
    }
    let copy = try #require(notchCopy(of: img, plan: plan))
    let before = bgra(img)
    var want = before
    for py in 0..<capture.height {
      for px in 0..<capture.width {
        let a = Int((plan.raster.value(x: capture.x + px, y: capture.y + py) * 255).rounded())
        guard a > 0 else { continue }
        for c in 0..<3 {
          let o = (py * capture.width + px) * 4 + c
          want[o] = UInt8((Int(before[o]) * (255 - a) + 127) / 255)
        }
      }
    }
    #expect(want != before)
    #expect(bgra(copy) == want)
  }

  @Test @MainActor func deliverWritesBothFilesAndTheRecord() throws {
    let home = try scratch()
    defer { try? FileManager.default.removeItem(at: home) }
    let profile = try measuredVectorProfile()
    let display = DisplayFacts(
      displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in", key: profile.key,
      fingerprint: profile.fingerprint,
      geometry: DisplayGeometry(
        panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
        pointHeight: 982))
    let rect = PixelRect(x: 1320, y: 0, width: 400, height: 100)
    let still = Still(
      image: image(width: 400, height: 100) { _, _ in (250, 250, 250) }, rect: rect, display: display, scale: 2)
    var settings = resolveSettings(file: nil, flags: ["output.folder": home.path, "output.clipboard": "false"]).settings
    let date = Date(timeIntervalSince1970: 1_793_547_909)
    let r = try deliver(still, settings: settings, profile: profile, region: "region", date: date, home: home)
    let path = try #require(r.path)
    let notch = try #require(r.notchPath)
    #expect(path.lastPathComponent.hasPrefix("Notched-2026-11-0") && path.pathExtension == "png")
    #expect(notch.lastPathComponent == path.deletingPathExtension().lastPathComponent + ".notch.png")
    let record = try JSONValue.parse(Array(try #require(pngDescription(try Data(contentsOf: notch))).utf8))
    #expect(record["applied"] == .bool(true) && record["digest"]?.stringValue == profile.digest)
    #expect(pngDescription(try Data(contentsOf: path)) == nil, "the raw capture is left as captured")
    // a second capture at the same second takes the next free name for both files
    let again = try deliver(still, settings: settings, profile: profile, region: "region", date: date, home: home)
    #expect(again.path?.lastPathComponent == path.deletingPathExtension().lastPathComponent + "-2.png")
    // a seed profile: only the raw file, and the reason
    var seed = profile
    seed.status = .seed
    seed.error = ProfileError()
    seed.measurements = [Measurement(method: .probe, version: "0.0.0", date: "2026-11-04", contributor: "test")]
    seed.evidenceDigest = nil
    let refused = try deliver(
      still, settings: settings, profile: try seed.sealed(), region: "region", date: date, home: home)
    #expect(refused.notchPath == nil && refused.notch["refusal"] == .string("not-authoritative"))
    settings = resolveSettings(file: nil, flags: ["output.save": "false", "output.clipboard": "false"]).settings
    let unsaved = try deliver(still, settings: settings, profile: profile, region: "region", date: date, home: home)
    #expect(unsaved.path == nil && unsaved.json["ok"] == .bool(true))
  }
}

@Suite struct DisplayTests {
  func facts(_ id: UInt32, main: Bool, builtIn: Bool, x: Double, w: Double, h: Double) -> DisplayFacts {
    DisplayFacts(
      displayID: id, isMain: main, isBuiltIn: builtIn, name: "d\(id)",
      key: ProfileKey(
        modelIdentifier: builtIn ? "Mac17,2" : "external", panelWidth: 3024, panelHeight: 1964, displayVendor: 1,
        displayProduct: 2),
      fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      geometry: DisplayGeometry(
        panelWidth: 3024, panelHeight: 1964, framebufferWidth: Int(w * 2), framebufferHeight: Int(h * 2), pointWidth: w,
        pointHeight: h, globalOrigin: Point(x: x, y: 0)))
  }

  @Test func choosingTheDisplay() {
    let a = facts(1, main: true, builtIn: true, x: 0, w: 1512, h: 982)
    let b = facts(7, main: false, builtIn: false, x: 1512, w: 1920, h: 1080)
    let all = [a, b]
    #expect(chooseDisplay("main", among: all, pointer: CGPoint(x: 2000, y: 10))?.displayID == 1)
    #expect(chooseDisplay("pointer", among: all, pointer: CGPoint(x: 2000, y: 10))?.displayID == 7)
    #expect(chooseDisplay("pointer", among: all, pointer: CGPoint(x: -500, y: 10))?.displayID == 1)
    #expect(chooseDisplay("7", among: all, pointer: .zero)?.displayID == 7)
    #expect(chooseDisplay("9", among: all, pointer: .zero) == nil)
    #expect(a.settingsSections == ["builtin", "Mac17,2-3024x1964", "1"])
    #expect(b.settingsSections == ["external-3024x1964", "7"])
  }
}

@Suite struct StoreTests {
  @Test func theBestProfileForADisplay() throws {
    let dir = try scratch()
    defer { try? FileManager.default.removeItem(at: dir) }
    let measured = try measuredVectorProfile()
    let seedBytes = try #require(
      FileManager.default.contents(atPath: atlasVectors.appendingPathComponent("profile-synthetic-seed.json").path))
    try seedBytes.write(to: dir.appendingPathComponent("a-seed.json"))
    try Data("{ broken".utf8).write(to: dir.appendingPathComponent("b-broken.json"))
    #expect(ProfileStore.profile(for: measured.key, in: dir)?.status == .seed)
    try Data(try measured.fileBytes()).write(to: dir.appendingPathComponent("c-measured.json"))
    #expect(try validateProfile(bytes: try measured.fileBytes()).problems == [])
    #expect(ProfileStore.profile(for: measured.key, in: dir)?.id == "synthetic-measured")
    var other = measured.key
    other.panelWidth = 3456
    #expect(ProfileStore.profile(for: other, in: dir) == nil)
  }

  @Test func firstUseImportsShotAndEditsKeepComments() throws {
    let home = try scratch()
    defer { try? FileManager.default.removeItem(at: home) }
    let store = ConfigStore(home: home)
    try FileManager.default.createDirectory(
      at: home.appendingPathComponent(".config/shot"), withIntermediateDirectories: true)
    try Data(#"{"recording": {"fps": 30}}"#.utf8).write(to: home.appendingPathComponent(".config/shot/config.json"))
    let notes = try #require(try store.createIfMissing())
    #expect(notes.first == "imported Shot's settings")
    #expect(try store.createIfMissing() == nil, "only once")
    #expect(store.settings(environment: [:]).settings.fps == 30)
    try store.set(["notch", "copy"], .bool(false))
    let text = String(decoding: try Data(contentsOf: store.file), as: UTF8.self)
    #expect(text.contains("copy = false            # also write name.notch.png"))
    let (s, w) = store.settings(environment: [:])
    #expect(!s.notchCopy && w.isEmpty, "\(w)")
  }

  /// Shot's settings that cannot be read are said so, beside the import's own notes.
  @Test func aBrokenShotConfigIsNotedAndTheRestImported() throws {
    let home = try scratch()
    defer { try? FileManager.default.removeItem(at: home) }
    let store = ConfigStore(home: home)
    try FileManager.default.createDirectory(
      at: home.appendingPathComponent(".config/shot"), withIntermediateDirectories: true)
    try Data("{ broken".utf8).write(to: home.appendingPathComponent(".config/shot/config.json"))
    let notes = try #require(try store.createIfMissing())
    #expect(notes.first == "imported Shot's settings")
    #expect(notes.contains("Shot's config.json is not valid JSON; started from the defaults"), "\(notes)")
    #expect(store.settings(environment: [:]).settings == Settings.standard)
  }

  @Test func withoutShotTheDefaults() throws {
    let home = try scratch()
    defer { try? FileManager.default.removeItem(at: home) }
    let store = ConfigStore(home: home)
    #expect(try store.createIfMissing() == [])
    #expect(store.settings(environment: [:]).settings == Settings.standard)
    try Data("[capture\n".utf8).write(to: store.file)
    let broken = store.settings(environment: [:])
    #expect(broken.settings == Settings.standard && broken.warnings.count == 1)
  }
}

/// Captures the main display when Screen Recording is granted (never on CI); otherwise skipped, and listed as
/// UNVERIFIED in the manual checklist.
@Suite(.enabled(if: CGPreflightScreenCaptureAccess(), "needs Screen Recording")) struct CaptureSmokeTests {
  @Test @MainActor func capturesAPresetRegionAtItsPixelSize() async throws {
    let displays = activeDisplayFacts()
    let main = try #require(displays.first { $0.isMain })
    let r = regionRect(
      .topQuarter, pointWidth: Int(main.geometry.pointWidth), pointHeight: Int(main.geometry.pointHeight),
      scale: main.geometry.scale)
    let still = try await captureStill(.rect(r), on: main, cursor: false)
    #expect(still.image.width == r.width && still.image.height == r.height && still.rect == r)
  }

  /// A real capture of the built-in display's top quarter, delivered with the atlas vector's outline under this
  /// display's key as a measured profile (in memory only, at the panel's own size): the notch copy is black at the
  /// outline's centre, and the raw capture is not.
  @Test @MainActor func aRealCaptureGetsItsNotchCopy() async throws {
    let displays = activeDisplayFacts()
    guard let builtIn = displays.first(where: { $0.isBuiltIn }), builtIn.geometry.isNative,
      builtIn.key.panelWidth == 3024, builtIn.key.panelHeight == 1964
    else { return }
    var profile = try measuredVectorProfile()
    profile.key = builtIn.key
    profile = try profile.sealed()
    let g = builtIn.geometry
    let r = regionRect(.topQuarter, pointWidth: Int(g.pointWidth), pointHeight: Int(g.pointHeight), scale: g.scale)
    let still = try await captureStill(.rect(r), on: builtIn, cursor: false)
    let home = try scratch()
    defer { try? FileManager.default.removeItem(at: home) }
    let settings = resolveSettings(file: nil, flags: ["output.folder": home.path, "output.clipboard": "false"]).settings
    let result = try deliver(still, settings: settings, profile: profile, region: "top-quarter", home: home)
    let copyURL = try #require(result.notchPath)
    let copy = try #require(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(copyURL as CFURL, nil)!, 0, nil))
    let pixels = bgra(copy)
    // the outline spans x 1328 to 1696 and y 0 to 64: its centre is fully covered
    let o = (32 * copy.width + 1512) * 4
    #expect(pixels[o] == 0 && pixels[o + 1] == 0 && pixels[o + 2] == 0)
    let raw = bgra(still.image)
    let beside = (32 * copy.width + 1000) * 4
    #expect(Array(pixels[beside..<(beside + 3)]) == Array(raw[beside..<(beside + 3)]), "outside the notch, untouched")
  }
}
