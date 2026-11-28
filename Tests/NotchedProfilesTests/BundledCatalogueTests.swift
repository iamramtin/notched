import Foundation
import NotchedCore
import NotchedProfiles
import Testing

/// The tracked folder the module's resources are copied from.
private let catalogueFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appendingPathComponent("Sources/NotchedProfiles/Catalogue")

private typealias Cited<Value: Equatable> = (value: Value, sources: [String])

/// One catalogue row as pinned here: what the file must hold, so a change to a value, a source, or the set of
/// identifiers is a change to this table too.
private struct Pinned {
  let identifier: String
  let identifierSource: String
  let panel: Cited<[Int]>?
  let kind: Cited<CutoutKind>?
}

private let air = "apple-support-102869"
private let pro = "apple-support-108052"
private let mini = ["macrumors-miniled-oled", "macworld-touchscreen-guide"]
private let holeSources = ["heise-review", "sixcolors-review", "toms-hardware-review"]
private let proled14: Cited<[Int]> = ([3024, 1986], ["apple-proled-specs"] + mini)
private let proled16: Cited<[Int]> = ([3472, 2266], ["apple-proled-specs", "appleinsider-review"])
private let hole: Cited<CutoutKind> = (.hole, holeSources)

/// The 21 identifiers, in file order, with the values their cited sources state; the rows are pinned to the file.
private let pinnedRows: [Pinned] = [
  Pinned(
    identifier: "MacBookAir10,1", identifierSource: air, panel: ([2560, 1600], ["apple-support-111883"]), kind: nil),
  Pinned(identifier: "Mac14,2", identifierSource: air, panel: ([2560, 1664], ["apple-support-111867"]), kind: nil),
  Pinned(identifier: "Mac15,12", identifierSource: air, panel: ([2560, 1664], ["apple-support-118551"]), kind: nil),
  Pinned(identifier: "Mac16,12", identifierSource: air, panel: ([2560, 1664], ["apple-support-122209"]), kind: nil),
  Pinned(identifier: "Mac17,3", identifierSource: air, panel: ([2560, 1664], ["apple-support-126320"]), kind: nil),
  Pinned(identifier: "Mac14,15", identifierSource: air, panel: ([2880, 1864], ["apple-support-111346"]), kind: nil),
  Pinned(identifier: "Mac15,13", identifierSource: air, panel: ([2880, 1864], ["apple-support-118552"]), kind: nil),
  Pinned(identifier: "Mac16,13", identifierSource: air, panel: ([2880, 1864], ["apple-support-122210"]), kind: nil),
  Pinned(identifier: "Mac17,4", identifierSource: air, panel: ([2880, 1864], ["apple-support-126321"]), kind: nil),
  Pinned(identifier: "Mac16,1", identifierSource: pro, panel: ([3024, 1964], ["apple-support-121552"]), kind: nil),
  Pinned(identifier: "Mac17,2", identifierSource: pro, panel: ([3024, 1964], mini), kind: nil),
  Pinned(identifier: "Mac17,7", identifierSource: pro, panel: ([3024, 1964], mini), kind: nil),
  Pinned(identifier: "Mac17,9", identifierSource: pro, panel: ([3024, 1964], mini), kind: nil),
  Pinned(identifier: "Mac17,6", identifierSource: pro, panel: ([3456, 2234], mini), kind: nil),
  Pinned(identifier: "Mac17,8", identifierSource: pro, panel: ([3456, 2234], mini), kind: nil),
  Pinned(identifier: "Mac18,1", identifierSource: pro, panel: ([3024, 1964], ["apple-support-148300"]), kind: nil),
  Pinned(identifier: "Mac17,11", identifierSource: pro, panel: proled14, kind: hole),
  Pinned(identifier: "Mac17,13", identifierSource: pro, panel: proled14, kind: hole),
  Pinned(identifier: "Mac17,10", identifierSource: pro, panel: proled16, kind: hole),
  Pinned(identifier: "Mac17,12", identifierSource: pro, panel: proled16, kind: hole),
  Pinned(
    identifier: "Mac17,5", identifierSource: "ifixit-neo", panel: ([2408, 1506], ["apple-support-126322"]),
    kind: (.noCutout, ["ifixit-neo"])),
]

/// The sources as pinned: id, title, `dated` as the source gives it (nil where the page prints no date), and the day
/// read. The first ten were read on 2026-11-25; the Apple pages were read on 2026-11-28.
private let pinnedSources: [(id: String, title: String, dated: String?, read: String)] = [
  ("apple-proled-specs", "PROLED XDR technical specifications", "about 14 November 2026", "2026-11-25"),
  ("apple-support-102869", "Identify your MacBook Air model (102869)", "September 2026", "2026-11-25"),
  ("apple-support-108052", "Identify your MacBook Pro model (108052)", "early November 2026", "2026-11-25"),
  ("apple-support-111346", "MacBook Air (15-inch, M2, 2023) technical specifications (111346)", nil, "2026-11-28"),
  ("apple-support-111867", "MacBook Air (M2, 2022) technical specifications (111867)", nil, "2026-11-28"),
  ("apple-support-111883", "MacBook Air (M1, 2020) technical specifications (111883)", nil, "2026-11-28"),
  ("apple-support-118551", "MacBook Air (13-inch, M3, 2024) technical specifications (118551)", nil, "2026-11-28"),
  ("apple-support-118552", "MacBook Air (15-inch, M3, 2024) technical specifications (118552)", nil, "2026-11-28"),
  ("apple-support-121552", "MacBook Pro (14-inch, M4, 2024) technical specifications (121552)", nil, "2026-11-28"),
  ("apple-support-122209", "MacBook Air (13-inch, M4, 2025) technical specifications (122209)", nil, "2026-11-28"),
  ("apple-support-122210", "MacBook Air (15-inch, M4, 2025) technical specifications (122210)", nil, "2026-11-28"),
  ("apple-support-126320", "MacBook Air (13-inch, M5) technical specifications (126320)", nil, "2026-11-28"),
  ("apple-support-126321", "MacBook Air (15-inch, M5) technical specifications (126321)", nil, "2026-11-28"),
  ("apple-support-126322", "MacBook Neo technical specifications (126322)", nil, "2026-11-28"),
  ("apple-support-148300", "MacBook Pro (14-inch, M6) technical specifications (148300)", nil, "2026-11-28"),
  ("appleinsider-review", "AppleInsider review", "16 November 2026", "2026-11-25"),
  ("heise-review", "heise", "6 November 2026", "2026-11-25"),
  ("ifixit-neo", "MacBook Neo device page", "2026", "2026-11-25"),
  ("macrumors-miniled-oled", "Mini-LED vs OLED guide", "late October 2026", "2026-11-25"),
  ("macworld-touchscreen-guide", "Touchscreen MacBook Pro guide", "11 November 2026", "2026-11-25"),
  ("sixcolors-review", "Six Colors review", "6 November 2026", "2026-11-25"),
  ("toms-hardware-review", "Tom's Hardware review", "6 November 2026", "2026-11-25"),
]

@Suite struct BundledCatalogueTests {
  private func trackedBytes() throws -> [UInt8] {
    [UInt8](try Data(contentsOf: catalogueFolder.appendingPathComponent("models.json")))
  }

  /// The bundled catalogue is valid, in canonical form, and holds exactly the pinned identifiers with the pinned
  /// panels, kinds, and sources.
  @Test func bundledCatalogueIsTheVerifiedMatrix() throws {
    let report = validateModelCatalogue(bytes: try trackedBytes())
    #expect(report.ok, "\(report.problems)")
    let catalogue = try #require(report.catalogue)
    #expect(catalogue.models.map(\.modelIdentifier) == pinnedRows.map(\.identifier))
    for (model, pinned) in zip(catalogue.models, pinnedRows) {
      #expect(model.identifierSources == [pinned.identifierSource], "\(pinned.identifier) identifier sources")
      #expect(model.panel.map { [$0.width, $0.height] } == pinned.panel?.value, "\(pinned.identifier) panel")
      #expect(model.panel?.sources == pinned.panel?.sources, "\(pinned.identifier) panel sources")
      // a quoted source carries the words of the value it is cited for
      if let panel = model.panel {
        for id in panel.sources {
          if let quote = catalogue.source(id)?.quote {
            #expect(
              quote.hasPrefix("\(panel.width)-by-\(panel.height) native resolution"),
              "\(pinned.identifier): the quote of \(id) does not state \(panel.width) x \(panel.height)")
          }
        }
      }
      #expect(model.expectedCutout?.kind == pinned.kind?.value, "\(pinned.identifier) kind")
      #expect(model.expectedCutout?.sources == pinned.kind?.sources, "\(pinned.identifier) kind sources")
    }
  }

  /// Every source is one of the pinned ones, with its title and dates; an Apple technical-specifications page, whenever it was
  /// read, also has its address and the words it is cited for. The two Apple identification pages and the PROLED
  /// specifications carry neither.
  @Test func everySourceIsPinnedWithItsDates() throws {
    let catalogue = try #require(validateModelCatalogue(bytes: try trackedBytes()).catalogue)
    #expect(catalogue.sources.map(\.id) == pinnedSources.map(\.id))
    for (source, pinned) in zip(catalogue.sources, pinnedSources) {
      #expect(source.title == pinned.title, "\(source.id) title")
      #expect(source.dated == pinned.dated, "\(source.id) dated")
      #expect(source.read == pinned.read, "\(source.id) read")
      if source.id.hasPrefix("apple-support-") && ![air, pro].contains(source.id) {
        #expect(source.url == "https://support.apple.com/en-us/\(source.id.dropFirst("apple-support-".count))")
        #expect(source.quote?.contains("native resolution") == true, "\(source.id) quote")
      }
    }
  }

  /// The resource bundle holds exactly the tracked file.
  @Test func theBundleHoldsTheTrackedCatalogue() throws {
    let directory = try #require(BundledCatalogue.directory(searching: BundledProfiles.candidates))
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() == [BundledCatalogue.fileName])
    #expect(BundledCatalogue.bytes == (try trackedBytes()))
    #expect(BundledCatalogue.catalogue == validateModelCatalogue(bytes: try trackedBytes()).catalogue)
  }

  /// The second resource folder does not hide the first: the profiles are still found beside the catalogue.
  @Test func theProfilesAreStillFoundBesideTheCatalogue() throws {
    let profiles = try #require(BundledProfiles.directory)
    let catalogue = try #require(BundledCatalogue.directory(searching: BundledProfiles.candidates))
    #expect(profiles.deletingLastPathComponent() == catalogue.deletingLastPathComponent())
    #expect(!BundledProfiles.all.isEmpty)
  }

  @Test func noBundleGivesNoCatalogue() throws {
    let empty = FileManager.default.temporaryDirectory.appendingPathComponent("notched-cat-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: empty) }
    #expect(BundledCatalogue.directory(searching: [empty]) == nil)
    #expect(BundledCatalogue.bytes(searching: [empty]) == nil)
  }
}
