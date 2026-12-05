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

/// The 40 identifiers, in file order, with the values their cited sources state; the rows are pinned to the file.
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
  Pinned(
    identifier: "MacBookPro18,3", identifierSource: pro, panel: ([3024, 1964], ["apple-support-111902"]), kind: nil),
  Pinned(
    identifier: "MacBookPro18,4", identifierSource: pro, panel: ([3024, 1964], ["apple-support-111902"]), kind: nil),
  Pinned(
    identifier: "MacBookPro18,1", identifierSource: pro, panel: ([3456, 2234], ["apple-support-111901"]), kind: nil),
  Pinned(
    identifier: "MacBookPro18,2", identifierSource: pro, panel: ([3456, 2234], ["apple-support-111901"]), kind: nil),
  Pinned(identifier: "Mac14,5", identifierSource: pro, panel: ([3024, 1964], ["apple-support-111340"]), kind: nil),
  Pinned(identifier: "Mac14,9", identifierSource: pro, panel: ([3024, 1964], ["apple-support-111340"]), kind: nil),
  Pinned(identifier: "Mac14,6", identifierSource: pro, panel: ([3456, 2234], ["apple-support-111838"]), kind: nil),
  Pinned(identifier: "Mac14,10", identifierSource: pro, panel: ([3456, 2234], ["apple-support-111838"]), kind: nil),
  Pinned(identifier: "Mac15,3", identifierSource: pro, panel: ([3024, 1964], ["apple-support-117735"]), kind: nil),
  Pinned(identifier: "Mac15,6", identifierSource: pro, panel: ([3024, 1964], ["apple-support-117736"]), kind: nil),
  Pinned(identifier: "Mac15,8", identifierSource: pro, panel: ([3024, 1964], ["apple-support-117736"]), kind: nil),
  Pinned(identifier: "Mac15,10", identifierSource: pro, panel: ([3024, 1964], ["apple-support-117736"]), kind: nil),
  Pinned(identifier: "Mac15,7", identifierSource: pro, panel: ([3456, 2234], ["apple-support-117737"]), kind: nil),
  Pinned(identifier: "Mac15,9", identifierSource: pro, panel: ([3456, 2234], ["apple-support-117737"]), kind: nil),
  Pinned(identifier: "Mac15,11", identifierSource: pro, panel: ([3456, 2234], ["apple-support-117737"]), kind: nil),
  Pinned(identifier: "Mac16,1", identifierSource: pro, panel: ([3024, 1964], ["apple-support-121552"]), kind: nil),
  Pinned(identifier: "Mac16,6", identifierSource: pro, panel: ([3024, 1964], ["apple-support-121553"]), kind: nil),
  Pinned(identifier: "Mac16,8", identifierSource: pro, panel: ([3024, 1964], ["apple-support-121553"]), kind: nil),
  Pinned(identifier: "Mac16,7", identifierSource: pro, panel: ([3456, 2234], ["apple-support-121554"]), kind: nil),
  Pinned(identifier: "Mac16,5", identifierSource: pro, panel: ([3456, 2234], ["apple-support-121554"]), kind: nil),
  Pinned(
    identifier: "Mac17,2", identifierSource: pro,
    panel: ([3024, 1964], ["apple-support-125405", "macrumors-miniled-oled", "macworld-touchscreen-guide"]), kind: nil),
  Pinned(
    identifier: "Mac17,7", identifierSource: pro,
    panel: ([3024, 1964], ["apple-support-126318", "macrumors-miniled-oled", "macworld-touchscreen-guide"]), kind: nil),
  Pinned(
    identifier: "Mac17,9", identifierSource: pro,
    panel: ([3024, 1964], ["apple-support-126318", "macrumors-miniled-oled", "macworld-touchscreen-guide"]), kind: nil),
  Pinned(
    identifier: "Mac17,6", identifierSource: pro,
    panel: ([3456, 2234], ["apple-support-126319", "macrumors-miniled-oled", "macworld-touchscreen-guide"]), kind: nil),
  Pinned(
    identifier: "Mac17,8", identifierSource: pro,
    panel: ([3456, 2234], ["apple-support-126319", "macrumors-miniled-oled", "macworld-touchscreen-guide"]), kind: nil),
  Pinned(identifier: "Mac18,1", identifierSource: pro, panel: ([3024, 1964], ["apple-support-148300"]), kind: nil),
  Pinned(
    identifier: "Mac17,11", identifierSource: pro,
    panel: ([3024, 1986], ["apple-support-148301", "macrumors-miniled-oled", "macworld-touchscreen-guide"]),
    kind: (.hole, ["sixcolors-review"])),
  Pinned(
    identifier: "Mac17,13", identifierSource: pro,
    panel: ([3024, 1986], ["apple-support-148301", "macrumors-miniled-oled", "macworld-touchscreen-guide"]),
    kind: (.hole, ["sixcolors-review"])),
  Pinned(
    identifier: "Mac17,10", identifierSource: pro,
    panel: ([3472, 2266], ["apple-support-148302", "macworld-16-review"]), kind: (.hole, ["sixcolors-review"])),
  Pinned(
    identifier: "Mac17,12", identifierSource: pro,
    panel: ([3472, 2266], ["apple-support-148302", "macworld-16-review"]), kind: (.hole, ["sixcolors-review"])),
  Pinned(
    identifier: "Mac17,5", identifierSource: "ifixit-neo", panel: ([2408, 1506], ["apple-support-126322"]), kind: nil),
]

/// The sources as pinned: id, title, `dated` as the page prints it (nil where the page prints no date), and the day
/// read. The Apple technical-specifications pages first cited are pinned with the day they were first read, 2026-11-28;
/// the 2021 to 2024 MacBook Pro pages and the M5 pages were read on 2026-12-05; every other source on 2026-11-29.
private let pinnedSources: [(id: String, title: String, dated: String?, read: String)] = [
  ("apple-support-102869", "Identify your MacBook Air model (102869)", "September 14, 2026", "2026-11-29"),
  ("apple-support-108052", "Identify your MacBook Pro model (108052)", "November 05, 2026", "2026-11-29"),
  ("apple-support-111340", "MacBook Pro (14-inch, 2023) technical specifications (111340)", nil, "2026-12-05"),
  ("apple-support-111346", "MacBook Air (15-inch, M2, 2023) technical specifications (111346)", nil, "2026-11-28"),
  ("apple-support-111838", "MacBook Pro (16-inch, 2023) technical specifications (111838)", nil, "2026-12-05"),
  ("apple-support-111867", "MacBook Air (M2, 2022) technical specifications (111867)", nil, "2026-11-28"),
  ("apple-support-111883", "MacBook Air (M1, 2020) technical specifications (111883)", nil, "2026-11-28"),
  ("apple-support-111901", "MacBook Pro (16-inch, 2021) technical specifications (111901)", nil, "2026-12-05"),
  ("apple-support-111902", "MacBook Pro (14-inch, 2021) technical specifications (111902)", nil, "2026-12-05"),
  ("apple-support-117735", "MacBook Pro (14-inch, M3, Nov 2023) technical specifications (117735)", nil, "2026-12-05"),
  (
    "apple-support-117736", "MacBook Pro (14-inch, M3 Pro or M3 Max, Nov 2023) technical specifications (117736)", nil,
    "2026-12-05"
  ),
  ("apple-support-117737", "MacBook Pro (16-inch, Nov 2023) technical specifications (117737)", nil, "2026-12-05"),
  ("apple-support-118551", "MacBook Air (13-inch, M3, 2024) technical specifications (118551)", nil, "2026-11-28"),
  ("apple-support-118552", "MacBook Air (15-inch, M3, 2024) technical specifications (118552)", nil, "2026-11-28"),
  ("apple-support-121552", "MacBook Pro (14-inch, M4, 2024) technical specifications (121552)", nil, "2026-11-28"),
  (
    "apple-support-121553", "MacBook Pro (14-inch, M4 Pro or M4 Max, 2024) technical specifications (121553)", nil,
    "2026-12-05"
  ),
  ("apple-support-121554", "MacBook Pro (16-inch, 2024) technical specifications (121554)", nil, "2026-12-05"),
  ("apple-support-122209", "MacBook Air (13-inch, M4, 2025) technical specifications (122209)", nil, "2026-11-28"),
  ("apple-support-122210", "MacBook Air (15-inch, M4, 2025) technical specifications (122210)", nil, "2026-11-28"),
  ("apple-support-125405", "MacBook Pro (14-inch, M5) technical specifications (125405)", nil, "2026-12-05"),
  (
    "apple-support-126318", "MacBook Pro (14-inch, M5 Pro or M5 Max) technical specifications (126318)", nil,
    "2026-12-05"
  ),
  (
    "apple-support-126319", "MacBook Pro (16-inch, M5 Pro or M5 Max) technical specifications (126319)", nil,
    "2026-12-05"
  ),
  ("apple-support-126320", "MacBook Air (13-inch, M5) technical specifications (126320)", nil, "2026-11-28"),
  ("apple-support-126321", "MacBook Air (15-inch, M5) technical specifications (126321)", nil, "2026-11-28"),
  ("apple-support-126322", "MacBook Neo technical specifications (126322)", nil, "2026-11-28"),
  ("apple-support-148300", "MacBook Pro (14-inch, M6) technical specifications (148300)", nil, "2026-11-28"),
  (
    "apple-support-148301", "MacBook Pro (14-inch PROLED XDR, M5 Pro or M5 Max) technical specifications (148301)", nil,
    "2026-12-05"
  ),
  (
    "apple-support-148302", "MacBook Pro (16-inch PROLED XDR, M5 Pro or M5 Max) technical specifications (148302)", nil,
    "2026-12-05"
  ),
  ("ifixit-neo", "MacBook Neo device page", nil, "2026-11-29"),
  ("macrumors-miniled-oled", "Mini-LED vs OLED guide", "Thursday October 29, 2026 8:58 AM PDT", "2026-11-29"),
  (
    "macworld-16-review", "16-inch MacBook Pro with PROLED XDR Display review: Simply irresistible", "Nov 9, 2026",
    "2026-11-29"
  ),
  ("macworld-touchscreen-guide", "Touchscreen MacBook Pro guide", "Updated Nov 10, 2026", "2026-11-29"),
  ("sixcolors-review", "Six Colors review", "November 5, 2026 6:00 AM PT", "2026-11-29"),
]

/// The address of each source that is not an Apple technical-specifications page, and the quote it carries (nil where
/// no single run of the page's text carries the cited values).
private let pinnedAddresses: [String: (url: String, quote: String?)] = [
  "apple-support-102869": ("https://support.apple.com/en-us/102869", nil),
  "apple-support-108052": ("https://support.apple.com/en-us/108052", nil),
  "ifixit-neo": ("https://www.ifixit.com/Device/MacBook_Neo", "A3404 EMC 8984 2026 Mac17,5 A18 Pro"),
  "macrumors-miniled-oled": ("https://www.macrumors.com/guide/macbook-pro-mini-led-vs-oled/", nil),
  "macworld-16-review": (
    "https://www.macworld.com/article/3279129/touchscreen-macbook-pro-proled-display-review.html",
    "16.3-inch tandem OLED; 3472-by-2266 native resolution at 254 pixels per inch"
  ),
  "macworld-touchscreen-guide": (
    "https://www.macworld.com/article/2931833/touchscreen-macbook-pro-guide-design-processor-specs-release.html", nil
  ),
  "sixcolors-review": (
    "https://sixcolors.com/post/2026/11/macbook-pro-with-proled-review-you-could-even-say-it-glows/",
    "is now a small circular cut-out from the display."
  ),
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
              quote.contains("\(panel.width)-by-\(panel.height) native resolution"),
              "\(pinned.identifier): the quote of \(id) does not state \(panel.width) x \(panel.height)")
          }
        }
      }
      #expect(model.expectedCutout?.kind == pinned.kind?.value, "\(pinned.identifier) kind")
      #expect(model.expectedCutout?.sources == pinned.kind?.sources, "\(pinned.identifier) kind sources")
    }
  }

  /// Every source is one of the pinned ones, with its title, dates, and an `https` address; an Apple
  /// technical-specifications page has its address derived from the id and the words it is cited for, and each other
  /// source has the address and quote pinned in `pinnedAddresses`.
  @Test func everySourceIsPinnedWithItsDates() throws {
    let catalogue = try #require(validateModelCatalogue(bytes: try trackedBytes()).catalogue)
    #expect(catalogue.sources.map(\.id) == pinnedSources.map(\.id))
    for (source, pinned) in zip(catalogue.sources, pinnedSources) {
      #expect(source.title == pinned.title, "\(source.id) title")
      #expect(source.dated == pinned.dated, "\(source.id) dated")
      #expect(source.read == pinned.read, "\(source.id) read")
      #expect(source.url.hasPrefix("https://"), "\(source.id) url")
      if let address = pinnedAddresses[source.id] {
        #expect(source.url == address.url, "\(source.id) url")
        #expect(source.quote == address.quote, "\(source.id) quote")
      } else {
        #expect(source.url == "https://support.apple.com/en-us/\(source.id.dropFirst("apple-support-".count))")
        #expect(source.quote?.contains("native resolution") == true, "\(source.id) quote")
      }
    }
  }

  /// A value stays only with a source: no model cites a source that was removed, and every panel and cut-out source
  /// is defined.
  @Test func noValueCitesARemovedSource() throws {
    let catalogue = try #require(validateModelCatalogue(bytes: try trackedBytes()).catalogue)
    let removed: Set = ["apple-proled-specs", "appleinsider-review", "heise-review", "toms-hardware-review"]
    for model in catalogue.models {
      let cited = Set(model.identifierSources + (model.panel?.sources ?? []) + (model.expectedCutout?.sources ?? []))
      #expect(cited.isDisjoint(with: removed), "\(model.modelIdentifier) cites a removed source")
    }
    #expect(catalogue.sources.allSatisfy { !removed.contains($0.id) })
  }

  /// The resource bundle holds exactly the tracked file.
  @Test func theBundleHoldsTheTrackedCatalogue() throws {
    let directory = try #require(BundledCatalogue.directory(searching: BundledProfiles.candidates))
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() == [BundledCatalogue.fileName])
    let tracked = try trackedBytes()
    #expect(BundledCatalogue.bytes == tracked)
    #expect(BundledCatalogue.catalogue == validateModelCatalogue(bytes: tracked).catalogue)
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
