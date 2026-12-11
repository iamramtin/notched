import Foundation
import NotchedCore
import NotchedTools
import Testing

private let key = ProfileKey(
  modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)

private func catalogue(expected: CutoutKind?) -> ModelCatalogue {
  let source = ModelCatalogue.Source(
    id: "s1", publisher: "P", title: "T", dated: nil, read: "2026-12-01", supports: "x", url: "https://example.com")
  return ModelCatalogue(
    sources: [source],
    models: [
      ModelCatalogue.Model(
        modelIdentifier: "Test1,1", name: "One", identifierSources: ["s1"],
        expectedCutout: expected.map { .init(kind: $0, sources: ["s1"]) })
    ])
}

private func record(notch: Bool) throws -> ReportedGeometry {
  let top = 32.0
  let inputs = ReportedInputs(
    key: key, osVersion: "0.0", osBuild: "0A0", framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
    pointHeight: 982, backingScale: 2, refreshRate: 60, screenFrame: Rect(x: 0, y: 0, width: 1512, height: 982),
    visibleFrame: Rect(x: 0, y: 0, width: 1512, height: 982 - top),
    safeAreaInsets: ReportedGeometry.Insets(top: notch ? top : 0, left: 0, bottom: 0, right: 0),
    auxiliaryTopLeftArea: notch ? Rect(x: 0, y: 950, width: 664, height: top) : nil,
    auxiliaryTopRightArea: notch ? Rect(x: 848, y: 950, width: 664, height: top) : nil)
  return try ReportedGeometry(inputs, libraryVersion: "0.5.0")
}

/// A model the catalogue states has no cut-out is answered `none` / `measured` by `doctor`, with no profile missing;
/// every other no-cut-out display stays `systemReported`.
@Suite struct NoCutoutAnswerTests {
  @Test func aCataloguedNoCutoutModelIsNoneAndMeasuredWithExitZero() throws {
    let report = Operations.doctor(
      record: try record(notch: false), profiles: [], catalogue: catalogue(expected: .noCutout))
    #expect(report.cutout.kind == .noCutout && report.cutout.trust == "measured" && report.cutout.sources == ["s1"])
    #expect(report.exitStatus == 0)
    #expect(report.safeAreaTop == 0)
    #expect(report.json["cutout"]?["kind"] == .string("none") && report.json["cutout"]?["trust"] == .string("measured"))
    #expect(report.json["safeAreaTop"]?.doubleValue == 0)
    #expect(report.text.contains("Profile: none needed: no cut-out"))
  }

  @Test func anUnstatedNoCutoutDisplayIsSystemReportedAndStillExitsFour() throws {
    for expected in [nil, CutoutKind.notch] {
      let report = Operations.doctor(
        record: try record(notch: false), profiles: [], catalogue: catalogue(expected: expected))
      #expect(report.cutout.kind == .noCutout && report.cutout.trust == "systemReported")
      #expect(report.exitStatus == DoctorReport.noProfileExitStatus)
    }
  }

  @Test func aReportedCutoutIsNeverOverruledByTheCatalogue() throws {
    let report = Operations.doctor(
      record: try record(notch: true), profiles: [], catalogue: catalogue(expected: .noCutout))
    #expect(report.cutout.kind == .notch && report.cutout.trust == "systemReported")
    #expect(report.safeAreaTop == 32)
    #expect(report.exitStatus == DoctorReport.noProfileExitStatus)
  }
}
