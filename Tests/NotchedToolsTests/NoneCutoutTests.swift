import Foundation
import NotchedCore
import NotchedDesign
import NotchedTools
import Testing

/// A profile whose cut-out kind is none is refused by validation, so no tool or loader returns one. A decoded one (the
/// report keeps the profile it decoded) has no contour: it is described, and every geometry operation still refuses
/// it with a `profile` error instead of trapping.
@Suite struct NoneCutoutTests {
  static let directory = packageRoot.appendingPathComponent("vectors/schema-0.4").path
  static let path = directory + "/profile-synthetic-none.json"
  let profile = try! validateProfile(bytes: [UInt8](FileManager.default.contents(atPath: path)!)).profile!

  func started() -> MCPServer {
    var s = MCPServer(profileDirectories: [Self.directory])
    _ = try? call(&s, #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#)
    return s
  }

  func expectRefused(_ what: String, _ body: () throws -> Void) {
    do {
      try body()
      Issue.record("\(what) did not throw")
    } catch let e as NotchedError {
      #expect(e.code == .profile && e.message.contains("cutout kind none"), "\(what): \(e)")
    } catch {
      Issue.record("\(what): \(error)")
    }
  }

  @Test func theVectorIsANoneProfile() {
    #expect(profile.cutout == Cutout.noOpening && profile.contour.isEmpty)
  }

  @Test func describeStatesNoContour() {
    let d = Operations.describe(profile)
    #expect(d["vertices"] == .integer(0))
    #expect(d["area"]?.doubleValue == 0)
    #expect(d["bounds"] == .null)
    #expect(d["ok"] == .bool(true) && d["id"] == .string("synthetic-none"))
  }

  @Test func describeStatesCutoutAndPanelOnlyWhenPresent() throws {
    let d = Operations.describe(profile)
    #expect(d["cutout"] == profile.json["cutout"] && d["panel"] == profile.json["panel"] && d["panel"] != nil)
    #expect(d["cutout"]?["kind"] == .string("none"))
    let old = try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
    let o = Operations.describe(old)
    #expect(o["cutout"] == nil && o["panel"] == nil)
  }

  @Test func validationRefusesIt() throws {
    let report = try validateProfile(bytes: [UInt8](try Data(contentsOf: URL(fileURLWithPath: Self.path))))
    #expect(report.problems.count == 1 && report.problems[0].hasPrefix("cutout-none-refused: "), "\(report.problems)")
    #expect(throws: NotchedError.self) { _ = try loadProfile(atPath: Self.path) }
  }

  /// By id the profile is not among the valid ones; by path it is refused with the named problem.
  @Test func toolsDoNotReturnIt() throws {
    var s = started()
    let byID = try tool(&s, "get_profile", #"{"profile":"synthetic-none"}"#)["result"]
    #expect(byID?["isError"] == .bool(true))
    #expect(byID?["structuredContent"]?["error"]?.stringValue == "profile")
    let byPath = try tool(&s, "get_profile", #"{"profile":"\#(Self.path)"}"#)["result"]
    #expect(byPath?["isError"] == .bool(true))
    #expect(byPath?["structuredContent"]?["message"]?.stringValue?.contains("cutout-none-refused") == true)
  }

  @Test func operationsRefuseIt() {
    expectRefused("coverage") { _ = try Operations.coverage(profile, mode: nil) }
    expectRefused("rows") { _ = try Operations.rows(profile) }
    expectRefused("path") { _ = try Operations.path(profile, format: .svg, offset: 0) }
    expectRefused("validateShape") { _ = try Operations.validateShape(profile, shape: "M0 0 H1 V1 Z", tolerance: 1) }
  }

  @Test func designRefusesIt() {
    expectRefused("NotchContour") { _ = try NotchContour(profile: profile) }
  }
}
