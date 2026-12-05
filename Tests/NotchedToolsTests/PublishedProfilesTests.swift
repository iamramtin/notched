import Foundation
import NotchedCore
import NotchedTools
import Testing

#if canImport(NotchedMac)
  import NotchedMac
#endif

/// The synthetic seed promoted to `status` in memory, with the fields that status needs, and sealed again. For tests
/// only: the geometry is the synthetic seed's, not a measurement.
private func promoted(to status: ProfileStatus, id: String, date: String = "2026-11-04") throws -> Profile {
  var p = try loadProfile(atPath: seedVector)
  p.id = id
  p.status = status
  p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
  p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: date, contributor: "test")]
  p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  return try p.sealed()
}

/// The published profiles are searched with any profile directories: by id, for the built-in display, and for each
/// display `identify` and `list_displays` report.
@Suite struct PublishedProfilesTests {
  let vectors = packageRoot.appendingPathComponent("vectors").path

  @Test func publishedProfilesJoinTheDirectoriesOnce() throws {
    let measured = try promoted(to: .measured, id: "synthetic-measured")
    let seed = try loadProfile(atPath: seedVector)
    #expect(Operations.profiles(in: [], published: [measured]).map(\.id) == ["synthetic-measured"])
    #expect(Operations.profiles(in: [vectors], published: []).map(\.id) == ["synthetic-seed"])
    // a published profile also in a directory is listed once
    #expect(
      Operations.profiles(in: [vectors], published: [seed, measured]).map(\.id) == [
        "synthetic-seed", "synthetic-measured",
      ])
  }

  @Test func aPublishedProfileResolvesByID() throws {
    let measured = try promoted(to: .measured, id: "synthetic-measured")
    #expect(
      try Operations.resolveProfile("synthetic-measured", directories: [vectors], published: [measured]) == measured)
    #expect(throws: NotchedError.self) {
      try Operations.resolveProfile("synthetic-measured", directories: [vectors], published: [])
    }
  }

  /// get_profile with a profile id finds a published profile the server's directories lack.
  @Test func theMCPServerSearchesThePublishedProfiles() throws {
    let measured = try promoted(to: .measured, id: "synthetic-measured")
    let initialize = #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#
    var s = MCPServer(profileDirectories: [], publishedProfiles: [measured])
    _ = try call(&s, initialize)
    let r = try tool(&s, "get_profile", #"{"profile":"synthetic-measured"}"#)
    #expect(r["result"]?["structuredContent"]?["status"]?.stringValue == "measured", "\(r)")
    var none = MCPServer(profileDirectories: [], publishedProfiles: [])
    _ = try call(&none, initialize)
    #expect(try tool(&none, "get_profile", #"{"profile":"synthetic-measured"}"#)["result"]?["isError"] == .bool(true))
  }

  #if canImport(NotchedMac)
    /// The synthetic profile's built-in display, and an external one.
    let facts: [DisplayFacts] = {
      let geometry = DisplayGeometry(
        panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
        pointHeight: 982)
      let key = ProfileKey(
        modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)
      return [
        DisplayFacts(
          displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in", key: key,
          fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2),
          geometry: geometry),
        DisplayFacts(
          displayID: 2, isMain: false, isBuiltIn: false, name: "External",
          key: ProfileKey(
            modelIdentifier: "external", panelWidth: 3024, panelHeight: 1964, displayVendor: 1, displayProduct: 2),
          fingerprint: Fingerprint(reportedNotch: nil, scale: 2), geometry: geometry),
      ]
    }()

    @Test func theBuiltInDisplaysProfileIsTheMostTrusted() throws {
      let seed = try loadProfile(atPath: seedVector)
      let measured = try promoted(to: .measured, id: "synthetic-measured")
      let corroborated = try promoted(to: .corroborated, id: "synthetic-corroborated")
      #expect(try Operations.builtInProfile(facts, profiles: [seed, measured]).id == "synthetic-measured")
      #expect(
        try Operations.builtInProfile(facts, profiles: [corroborated, seed, measured]).id == "synthetic-corroborated")
      #expect(try Operations.builtInProfile(facts, profiles: [seed]).id == "synthetic-seed")
      #expect(throws: NotchedError.self) { try Operations.builtInProfile(facts, profiles: []) }
      #expect(throws: NotchedError.self) { try Operations.builtInProfile(Array(facts.dropFirst()), profiles: [seed]) }
    }

    /// `identify` lists each display's profiles most trusted first, and a next step under a display without one.
    @Test func identifyListsTheMostTrustedFirst() throws {
      let seed = try loadProfile(atPath: seedVector)
      let older = try promoted(to: .measured, id: "synthetic-older", date: "2026-01-01")
      let measured = try promoted(to: .measured, id: "synthetic-measured")
      let text = try Operations.identifyText(facts, profiles: [seed, older, measured])
      #expect(
        text == """
          Built-in (1, main): Test1,1, panel 3024×1964, vendor 1552, product 41227, mode 3024×1964, reported rectangle 184.0×32.0 pt at (664.0, 0.0)
            profile synthetic-measured: measured
            profile synthetic-older: measured
            profile synthetic-seed: seed (not authoritative)
          External (2): external, panel 3024×1964, vendor 1, product 2, mode 3024×1964
            no published profile for external; outline falls back to the reported rectangle. Make one: docs/check-a-mac.md
          """)
      #expect(
        try Operations.identifyText(facts, profiles: [])
          == "Built-in (1, main): Test1,1, panel 3024×1964, vendor 1552, product 41227, mode 3024×1964, reported rectangle 184.0×32.0 pt at (664.0, 0.0)\n  no published profile for Test1,1; outline falls back to the reported rectangle. Make one: docs/check-a-mac.md\nExternal (2): external, panel 3024×1964, vendor 1, product 2, mode 3024×1964\n  no published profile for external; outline falls back to the reported rectangle. Make one: docs/check-a-mac.md"
      )
      #expect(throws: NotchedError.self) { try Operations.identifyText([], profiles: [seed]) }
    }

    /// `identify --json` and `list_displays` give the same order, with each profile's status.
    @Test func theDisplayListGivesTheMostTrustedFirst() throws {
      let seed = try loadProfile(atPath: seedVector)
      let measured = try promoted(to: .measured, id: "synthetic-measured")
      let doc = try Operations.displays(facts, profiles: [seed, measured])
      let listed = doc["displays"]?[0]?["profiles"]?.arrayValue ?? []
      #expect(listed.compactMap { $0["id"]?.stringValue } == ["synthetic-measured", "synthetic-seed"])
      #expect(listed.compactMap { $0["authoritative"] } == [.bool(true), .bool(false)])
      #expect(doc["displays"]?[1]?["profiles"] == .array([]))
    }
  #endif
}
