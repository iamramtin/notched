import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import NotchedTools
import Testing

/// `validate-shape` on a picture. The shapes are built in memory from the profile, so everything here but the file
/// cases runs on Linux too.
@Suite struct ValidateShapeImageTests {
  static let width = 1800
  static let height = 80
  static let profile = try! Operations.loadProfile(seedVector)
  static let contour = try! NotchContour(profile: profile)
  static let geometry = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: 1512, framebufferHeight: 982, pointWidth: 1512,
    pointHeight: 982, globalOrigin: Point(x: 0, y: 0))

  func check(
    _ image: SRGBImage, ink: String = "000000", tolerance: Double = 0.5, region: PixelRect? = nil,
    space: Operations.Space = .panel, geometry: DisplayGeometry? = nil
  ) throws -> JSONValue {
    try Operations.validateShape(
      Self.profile, image: image, ink: ink, region: region, tolerance: tolerance, space: space, geometry: geometry)
  }

  @Test func theOutlineItselfIsWithinTheTolerance() throws {
    let doc = try check(picture(of: [Self.profile.polygon], width: Self.width, height: Self.height))
    #expect(doc["within"] == .bool(true))
    // the seed's stair-stepped corners are cut by up to half a pixel
    #expect(try #require(doc["maxDeviation"]?.doubleValue) <= 0.5)
    #expect(doc["traced"]?["blobs"] == .integer(1))
    #expect((doc["traced"]?["vertices"]?.intValue ?? 0) > 0)
    #expect(
      doc["traced"]?["region"]
        == .object(["x": .integer(0), "y": .integer(0), "width": .integer(Self.width), "height": .integer(Self.height)])
    )
    // additive: the path form's keys are all there
    for key in [
      "ok", "within", "tolerance", "maxDeviation", "space", "segments", "shapeArea", "profileArea", "profile", "digest",
    ] {
      #expect(doc[key] != nil, "\(key)")
    }
  }

  @Test func theResultSaysWhichColourSpaceWasRead() throws {
    let doc = try check(picture(of: [Self.profile.polygon], width: Self.width, height: Self.height))
    #expect(doc["traced"]?["sourceColorSpace"] == .string("untagged"))
    #expect(doc["traced"]?["convertedToSRGB"] == .bool(true))
    #expect(doc["traced"]?["assumedSRGB"] == .bool(true))
    let p3 = picture(
      coverage: coverage(of: [Self.profile.polygon], width: Self.width, height: Self.height), width: Self.width,
      height: Self.height, sourceColorSpace: "kCGColorSpaceDisplayP3")
    let tagged = try check(p3)["traced"]
    #expect(tagged?["sourceColorSpace"] == .string("kCGColorSpaceDisplayP3"))
    #expect(tagged?["convertedToSRGB"] == .bool(true))
    #expect(tagged?["assumedSRGB"] == .bool(false))
  }

  @Test func aRingBetweenTwoOffsetsIsOffByTheOuterOffset() throws {
    let ring = try Self.contour.ring(inner: 2, outer: 6)
    let image = picture(of: ring.loops, width: Self.width, height: Self.height)
    let outside = try check(image)
    #expect(outside["within"] == .bool(false))
    let known = try offsetDeviation(of: Self.profile, by: 6)
    #expect(abs(known - 6) <= 1, "\(known)")
    let gap = try #require(outside["maxDeviation"]?.doubleValue)
    #expect(abs(gap - known) <= 0.15, "\(gap) against \(known)")
    #expect(outside["traced"]?["blobs"] == .integer(1))
    let inside = try check(image, tolerance: known + 0.2)
    #expect(inside["within"] == .bool(true))
  }

  @Test func aShapeOffByAKnownDistanceIsReportedWithThatDistance() throws {
    let shifted = moved([Self.profile.polygon], dx: 1.25, dy: 0)
    let doc = try check(picture(of: shifted, width: Self.width, height: Self.height))
    #expect(doc["within"] == .bool(false))
    let gap = try #require(doc["maxDeviation"]?.doubleValue)
    #expect(abs(gap - 1.25) <= 0.2, "\(gap)")
    // the path form agrees on the same shape
    let byPath = try Operations.validateShape(Self.profile, shape: pathData(shifted), tolerance: 0.5)
    #expect(abs(gap - (byPath["maxDeviation"]?.doubleValue ?? 0)) <= 0.2)
  }

  @Test func aPictureWithNoInkIsAUsageErrorNamingTheRegion() throws {
    let blank = picture(
      coverage: [Double](repeating: 0, count: Self.width * Self.height), width: Self.width, height: Self.height)
    do {
      _ = try check(blank)
      Issue.record("expected a usage error")
    } catch let e as NotchedError {
      #expect(e.code == .usage && e.exitStatus == 2)
      #expect(
        e.message.hasPrefix("no pixel within 16 of 000000 in region 0,0,\(Self.width),\(Self.height)"), "\(e.message)")
      #expect(e.message.contains("nearest is 808080"))
    }
  }

  @Test func aSpeckIsCountedAndLeavesTheResultAlone() throws {
    let plain = try check(picture(of: [Self.profile.polygon], width: Self.width, height: Self.height))
    let speck = painting(
      picture(of: [Self.profile.polygon], width: Self.width, height: Self.height),
      PixelRect(x: 300, y: 40, width: 5, height: 5), (0, 0, 0))
    let doc = try check(speck)
    #expect(doc["traced"]?["blobs"] == .integer(2))
    #expect(doc["maxDeviation"] == plain["maxDeviation"])
    #expect(doc["within"] == plain["within"])
  }

  @Test func aRegionTracesThatAreaAndIsEchoed() throws {
    let both = painting(
      picture(of: [Self.profile.polygon], width: Self.width, height: Self.height),
      PixelRect(x: 100, y: 10, width: 400, height: 60),
      (0, 0, 0))
    #expect(try check(both)["within"] == .bool(false))
    let region = PixelRect(x: 1200, y: 0, width: 600, height: 80)
    let doc = try check(both, region: region)
    #expect(doc["within"] == .bool(true))
    #expect(doc["traced"]?["region"]?["x"] == .integer(1200))
    #expect(doc["traced"]?["blobs"] == .integer(1))
    #expect(throws: NotchedError.self) { try check(both, region: PixelRect(x: 1700, y: 0, width: 200, height: 80)) }
  }

  @Test func aHalfScalePictureIsCheckedInFramebufferPixels() throws {
    let half = moved([Self.profile.polygon], dx: 0, dy: 0).map {
      $0.map { Point<PanelPixels>(x: $0.x / 2, y: $0.y / 2) }
    }
    let image = picture(of: half, width: 900, height: 50)
    let doc = try check(image, tolerance: 1, space: .framebuffer, geometry: Self.geometry)
    #expect(doc["within"] == .bool(true))
    #expect(try #require(doc["maxDeviation"]?.doubleValue) <= 1)
    #expect(doc["space"] == .string("framebuffer-px"))
    // read as panel pixels it is a shape of the wrong size
    let wrong = try check(image)
    #expect(try #require(wrong["maxDeviation"]?.doubleValue) > 100)
    #expect(wrong["within"] == .bool(false))
  }

  @Test func aPictureLargerThanItsSpaceIsAUsageError() {
    let full = picture(of: [Self.profile.polygon], width: 1800, height: 80)
    #expect(throws: NotchedError.self) { try check(full, space: .framebuffer, geometry: Self.geometry) }
    #expect(throws: NotchedError.self) { try check(full, space: .framebuffer) }
  }

  /// The message reaches MCP callers as well as the command line, so it names no flag.
  @Test func theSizeHintForAPanelPictureNamesNoFlag() throws {
    let wide = picture(of: [Self.profile.polygon], width: 3100, height: 80)
    let error = try #require(throws: NotchedError.self) { try check(wide) }
    #expect(error.message.contains("use space framebuffer-px for a capture in framebuffer pixels"), "\(error.message)")
    #expect(!error.message.contains("--"), "\(error.message)")
  }

  @Test(arguments: [Operations.Space.points, .global])
  func aPictureIsOnlyInPixelSpaces(_ space: Operations.Space) {
    let image = picture(of: [Self.profile.polygon], width: Self.width, height: Self.height)
    #expect(throws: NotchedError.self) { try check(image, space: space, geometry: Self.geometry) }
  }

  @Test func aRegionIsBoundedBeforeAnySumOfItsValuesIsTaken() throws {
    let limit = Operations.maxRegionValue
    #expect(try Operations.pixelRegion([limit, 0, limit, 1], named: "region").width == limit)
    for v in [
      [Int.max, 0, 1, 1], [0, Int.max, 1, 1], [0, 0, Int.max, 1], [0, 0, 1, Int.max], [limit + 1, 0, 1, 1],
      [0, 0, 1, limit + 1],
    ] {
      let error = try #require(throws: NotchedError.self) { try Operations.pixelRegion(v, named: "region") }
      #expect(error.code == .usage && error.message.contains("no value above \(limit)"), "\(v): \(error.message)")
    }
  }

  @Test func theInkIsAnSRGBHexColour() throws {
    let image = picture(of: [Self.profile.polygon], width: Self.width, height: Self.height, ink: (255, 0, 0))
    #expect(try check(image, ink: "ff0000")["within"] == .bool(true))
    #expect(try check(image, ink: "#FF0000")["traced"]?["ink"] == .string("ff0000"))
    #expect(throws: NotchedError.self) { try check(image, ink: "red") }
  }

  /// Whatever is wrong with the arguments is a usage error whether or not the file exists: nothing is opened first.
  @Test func badArgumentsForAMissingFileAreUsageErrors() {
    let missing = "/nonexistent-notched-dir/missing.png"
    let bad: [(ink: String, inkTolerance: Double, tolerance: Double, space: Operations.Space)] = [
      ("red", 16, 0.5, .panel), ("000000", 500, 0.5, .panel), ("000000", .nan, 0.5, .panel),
      ("000000", 16, -1, .panel), ("000000", 16, 0.5, .points), ("000000", 16, 0.5, .framebuffer),
    ]
    for b in bad {
      do {
        _ = try Operations.validateShape(
          Self.profile, imageFile: missing, ink: b.ink, inkTolerance: b.inkTolerance, tolerance: b.tolerance,
          space: b.space)
        Issue.record("expected a usage error for \(b)")
      } catch let e as NotchedError {
        #expect(e.code == .usage, "\(b): \(e)")
      } catch {
        Issue.record("\(b): \(error)")
      }
    }
  }

  #if !canImport(ImageIO)
    @Test func aPictureFileNeedsMacOS() {
      #expect(throws: NotchedError(.usage, "reading a picture needs macOS (ImageIO)")) {
        try Operations.validateShape(Self.profile, imageFile: "x.png", ink: "000000", tolerance: 0.5)
      }
    }
  #endif

  @Test(.enabled(if: Operations.canReadImages, "reading a picture file needs macOS (ImageIO)"))
  func aMissingOrNonImageFileIsAFileError() throws {
    #if canImport(ImageIO)
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-image-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: dir) }
      let text = dir.appendingPathComponent("text.png")
      try Data("not a picture".utf8).write(to: text)
      for path in [dir.appendingPathComponent("missing.png").path, text.path] {
        do {
          _ = try Operations.validateShape(Self.profile, imageFile: path, ink: "000000", tolerance: 0.5)
          Issue.record("expected a file error for \(path)")
        } catch let e as NotchedError {
          #expect(e.code == .file, "\(e)")
        }
      }
    #endif
  }

  /// A colour drawn as sRGB #ff0000 and stored as Display P3 is read back as sRGB red, so it matches; the same bytes with
  /// no colour profile are read as sRGB, where they are a different colour, so they do not.
  @Test(.enabled(if: Operations.canReadImages, "colour conversion goes through ImageIO, macOS only"))
  func aDisplayP3PictureIsConvertedAndTheSameBytesUntaggedAreNot() throws {
    #if canImport(ImageIO)
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-image-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: dir) }
      let red = picture(of: [Self.profile.polygon], width: Self.width, height: Self.height, ink: (255, 0, 0))
      let tagged = pngData(red, colorSpace: .displayP3)
      let taggedFile = dir.appendingPathComponent("p3.png")
      let untaggedFile = dir.appendingPathComponent("untagged.png")
      try tagged.write(to: taggedFile)
      try untagged(tagged).write(to: untaggedFile)

      let doc = try Operations.validateShape(Self.profile, imageFile: taggedFile.path, ink: "ff0000", tolerance: 0.5)
      #expect(doc["within"] == .bool(true), "\(doc)")
      #expect(doc["traced"]?["convertedToSRGB"] == .bool(true))
      #expect(doc["traced"]?["sourceColorSpace"]?.stringValue?.contains("P3") == true, "\(doc["traced"] ?? .null)")

      do {
        _ = try Operations.validateShape(Self.profile, imageFile: untaggedFile.path, ink: "ff0000", tolerance: 0.5)
        Issue.record("the untagged pixels matched sRGB red")
      } catch let e as NotchedError {
        #expect(e.code == .usage && e.message.hasPrefix("no pixel within 16 of ff0000"), "\(e)")
      }
    #endif
  }

  @Test(.enabled(if: Operations.canReadImages, "reading a picture file needs macOS (ImageIO)"))
  func anSRGBPictureReadsBackWithItsColours() throws {
    #if canImport(ImageIO)
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notched-image-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: dir) }
      let image = picture(of: [Self.profile.polygon], width: Self.width, height: Self.height)
      for (name, data) in [("tagged", pngData(image)), ("untagged", untagged(pngData(image)))] {
        let file = dir.appendingPathComponent("\(name).png")
        try data.write(to: file)
        let doc = try Operations.validateShape(Self.profile, imageFile: file.path, ink: "000000", tolerance: 0.5)
        #expect(doc["within"] == .bool(true), "\(name)")
      }
    #endif
  }
}
