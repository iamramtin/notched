import Foundation
import NotchedCore
import Testing

private func seed() throws -> Profile {
  try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
}

/// The native synthetic record with the notch moved `shift` pt right and `grow` pt wider, in the areas the way macOS
/// reports them.
private func record(shift: Double = 0, grow: Double = 0) throws -> ReportedGeometry {
  var inputs = syntheticReportedInputs()
  let left = 664 + shift
  let right = 664 - shift - grow
  inputs.auxiliaryTopLeftArea = Rect(x: 0, y: 950, width: left, height: 32)
  inputs.auxiliaryTopRightArea = Rect(x: 1512 - right, y: 950, width: right, height: 32)
  return try ReportedGeometry(inputs, libraryVersion: "0.3.0")
}

private func keys(_ v: JSONValue) -> [String] {
  guard let o = v.objectValue else { return [] }
  return o.keys.flatMap { [$0] + keys(o[$0]!) }
}

@Suite struct ReportedComparisonTests {
  @Test func equalRectanglesDifferByNothing() throws {
    let c = try ReportedComparison(profile: try seed(), record: try record())
    #expect(c.profileBounds == Rect(x: 1328, y: 0, width: 368, height: 64))
    #expect(c.reportedRectangle == c.profileBounds)
    #expect([c.left, c.top, c.right, c.bottom, c.width, c.height] == [0, 0, 0, 0, 0, 0])
  }

  /// Profile minus record, per edge: x right, y down.
  @Test func differencesArePinnedPerEdge() throws {
    // the record's notch 2 pt (4 px) right and 1 pt (2 px) wider: x 1332, right edge 1702
    let c = try ReportedComparison(profile: try seed(), record: try record(shift: 2, grow: 1))
    #expect(c.reportedRectangle == Rect(x: 1332, y: 0, width: 370, height: 64))
    #expect(c.left == -4 && c.right == -6 && c.width == -2 && c.top == 0 && c.bottom == 0 && c.height == 0)
  }

  /// The document is figures only: no verdict key at any depth, and exactly the documented set at the top.
  @Test func compareIsAFigureNotAVerdict() throws {
    let c = try ReportedComparison(profile: try seed(), record: try record(shift: 25))
    let doc = c.json
    #expect(Set(doc.objectValue!.keys) == ["ok", "note", "profile", "record", "difference"])
    #expect(Set(doc["difference"]!.objectValue!.keys) == ["left", "top", "right", "bottom", "width", "height"])
    #expect(Set(doc["profile"]!.objectValue!.keys) == ["id", "digest", "status", "authoritative", "bounds"])
    #expect(Set(doc["record"]!.objectValue!.keys) == ["id", "digest", "os", "mode", "cutoutRectangle"])
    let all = Set(keys(doc).map { $0.lowercased() })
    for verdict in ["within", "pass", "fail", "tolerance", "ok-within", "agrees", "verdict"] {
      #expect(!all.contains(verdict), "\(verdict) is not a key")
    }
    #expect(doc["ok"] == .bool(true), "a 50 px difference is still a figure")
    #expect(doc["difference"]?["left"]?.doubleValue == -50)
    #expect(doc["profile"]?["authoritative"] == .bool(false) && doc["profile"]?["status"] == .string("seed"))
    #expect(doc["note"]?.stringValue == ReportedComparison.note)
  }

  @Test func aRecordForAnotherPanelIsAUsageErrorNamingBothKeys() throws {
    var other = syntheticReportedInputs()
    other.key.displayProduct = 41228
    let e = try #require(
      thrown { _ = try ReportedComparison(profile: try seed(), record: try ReportedGeometry(other)) })
    #expect(e.code == .usage)
    #expect(e.message.contains("product 41227") && e.message.contains("product 41228"), "\(e.message)")
    // a terminal gets one short line without the vendor and product; --json keeps the full message
    let brief = try #require(e.brief)
    #expect(brief.count < 140 && !brief.contains("product") && !brief.contains("\n"), "\(brief)")
    #expect(brief.contains(try seed().id), "\(brief)")
  }

  @Test func aProfileWithoutAContourIsAProfileError() throws {
    // validation refuses a none profile; the report keeps the profile it decoded
    let none = try #require(
      try validateProfile(
        bytes: [UInt8](
          try Data(
            contentsOf: packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-none.json")))
      ).profile)
    let e = try #require(thrown { _ = try ReportedComparison(profile: none, record: try record()) })
    #expect(e.code == .profile && e.message.contains("no contour"), "\(e.message)")
  }

  @Test func aRecordWithoutACutoutIsADisplayError() throws {
    let bare = try ReportedGeometry(syntheticReportedInputs(notch: false))
    let e = try #require(thrown { _ = try ReportedComparison(profile: try seed(), record: bare) })
    #expect(e.code == .display, "\(e)")
  }

  private func thrown(_ body: () throws -> Void) -> NotchedError? {
    do { try body() } catch let e as NotchedError { return e } catch { return nil }
    return nil
  }
}
