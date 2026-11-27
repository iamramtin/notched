import Foundation
import NotchedCore
import NotchedDesign
import NotchedTools
import Testing

/// A profile whose cut-out kind is none has no contour: it is described, and every geometry operation refuses it
/// with a `profile` error instead of trapping.
@Suite struct NoneCutoutTests {
  static let directory = packageRoot.appendingPathComponent("vectors/schema-0.4").path
  let profile = try! loadProfile(atPath: directory + "/profile-synthetic-none.json")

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

  @Test func getProfileDescribesIt() throws {
    var s = started()
    let r = try tool(&s, "get_profile", #"{"profile":"synthetic-none"}"#)["result"]
    #expect(r?["isError"] == .bool(false))
    #expect(r?["structuredContent"]?["vertices"] == .integer(0))
    #expect(r?["structuredContent"]?["bounds"] == .null)
  }

  @Test(arguments: [
    ("get_coverage", #"{"profile":"synthetic-none"}"#),
    ("export_path", #"{"profile":"synthetic-none","format":"svg-path"}"#),
    ("export_path", #"{"profile":"synthetic-none","format":"svg-path","offset":2}"#),
    ("validate_shape", #"{"profile":"synthetic-none","svg_or_path":"M0 0 H1 V1 Z"}"#),
  ])
  func geometryToolsFailWithAProfileError(name: String, arguments: String) throws {
    var s = started()
    let r = try tool(&s, name, arguments)["result"]
    #expect(r?["isError"] == .bool(true), "\(name)")
    #expect(r?["structuredContent"]?["error"]?.stringValue == "profile", "\(name)")
    #expect(r?["structuredContent"]?["message"]?.stringValue?.contains("cutout kind none") == true, "\(name)")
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
