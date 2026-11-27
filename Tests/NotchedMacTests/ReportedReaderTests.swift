import CoreGraphics
import Foundation
import NotchedCore
import NotchedTestSupport
import Testing

@testable import NotchedMac

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The active built-in display, or nil.
private func builtInID() -> CGDirectDisplayID? {
  var ids = [CGDirectDisplayID](repeating: 0, count: 32)
  var count: UInt32 = 0
  guard CGGetActiveDisplayList(32, &ids, &count) == .success else { return nil }
  return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
}

private let hasBuiltIn = builtInID() != nil

/// Synthetic inputs of a built-in 3024×1964 panel at its native mode (a 184×32 pt notch at x 664 pt) or the scaled
/// 2268×1473 px mode (138×24 pt at x 498 pt). Not what a device reported.
private func synthetic(scaled: Bool) -> ReportedInputs {
  let (w, h, top, side) = scaled ? (1134.0, 736.5, 24.0, 498.0) : (1512.0, 982.0, 32.0, 664.0)
  return ReportedInputs(
    key: ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227),
    osVersion: "0.0", osBuild: "0A0", pixelWidth: scaled ? 2268 : 3024, pixelHeight: scaled ? 1473 : 1964,
    pointWidth: w, pointHeight: h, backingScale: 2, refreshRate: 60, screenFrame: Rect(x: 0, y: 0, width: w, height: h),
    visibleFrame: Rect(x: 0, y: 0, width: w, height: h - top),
    safeAreaInsets: ReportedGeometry.Insets(top: top, left: 0, bottom: 0, right: 0),
    auxiliaryTopLeftArea: Rect(x: 0, y: h - top, width: side, height: top),
    auxiliaryTopRightArea: Rect(x: w - side, y: h - top, width: side, height: top))
}

@Suite(.serialized) struct ReportedReaderTests {
  /// A record per mode the display lists, built without switching to it: the panel key never moves, ids follow the
  /// mode, and the active mode is the same before and after.
  @MainActor
  @Test(.enabled(if: hasBuiltIn, "needs an active built-in display"))
  func everyListedModeKeepsThePanelKey() throws {
    let id = try #require(builtInID())
    let before = try #require(CGDisplayCopyDisplayMode(id))
    let active = try #require(captureReportedInputs(id))
    let activeRecord = try ReportedGeometry(active)
    let native = try #require(nativePixels(id))
    #expect(
      active.key.panelWidth == native.width && active.key.panelHeight == native.height,
      "the panel is the mode IOKit flags as native, whatever mode is active")
    let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
    let modes = try #require(CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode])
    #expect(!modes.isEmpty)
    var ids: [String: String] = [:]
    for m in modes {
      let record = try ReportedGeometry(active.replacingMode(m))
      #expect(record.key == activeRecord.key, "mode \(m.pixelWidth)×\(m.pixelHeight)")
      let tuple =
        "\(m.pixelWidth)x\(m.pixelHeight) \(reportedNumber(Double(m.width)))x\(reportedNumber(Double(m.height))) \(Int(m.refreshRate.rounded()))"
      if let seen = ids[record.id] {
        #expect(seen == tuple, "one id for two modes: \(record.id)")
      }
      ids[record.id] = tuple
    }
    #expect(Set(ids.values).count == ids.count, "each distinct mode has its own id")
    let after = try #require(CGDisplayCopyDisplayMode(id))
    #expect(
      before.ioDisplayModeID == after.ioDisplayModeID && before.pixelWidth == after.pixelWidth
        && before.width == after.width && before.refreshRate == after.refreshRate, "the active mode is unchanged")
    let again = try ReportedGeometry(try #require(captureReportedInputs(id)))
    #expect(again == activeRecord)
  }

  /// The reader reports; it never switches a mode.
  @Test func readerNeverSwitchesModes() throws {
    let forbidden = ["CGDisplaySetDisplayMode", "CGConfigureDisplayWithDisplayMode", "CGBeginDisplayConfiguration"]
    let sources = packageRoot.appendingPathComponent("Sources")
    let files = try #require(FileManager.default.enumerator(atPath: sources.path)).compactMap { $0 as? String }
      .filter { $0.hasSuffix(".swift") }
    #expect(files.contains("NotchedMac/Reported.swift"), "the scan reaches the reader")
    for file in files {
      let text = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
      for name in forbidden { #expect(!text.contains(name), "\(file) uses \(name)") }
    }
  }

  /// The notch and the record come from one capture: the fallback outline is the record's cut-out rectangle.
  @Test(arguments: [false, true])
  func fallbackMatchesTheRecord(scaled: Bool) throws {
    let inputs = synthetic(scaled: scaled)
    let record = try ReportedGeometry(inputs)
    let facts = DisplayFacts(inputs, displayID: 1, isMain: true, isBuiltIn: true, name: "Test display")
    let notch = try #require(Notch(display: facts, profiles: []))
    #expect(notch.bounds == record.cutoutRectangle)
    #expect(notch.bounds == Rect(x: 1328, y: 0, width: 368, height: 64))
  }

  @MainActor
  @Test(.enabled(if: hasBuiltIn, "needs an active built-in display"))
  func theLiveNotchMatchesTheLiveRecord() throws {
    let record = try ReportedGeometry.builtIn()
    #expect(validateReportedGeometry(record.json).ok)
    let all = activeDisplayFacts()
    let facts = try #require(all.first { $0.isBuiltIn })
    #expect(facts.key == record.key)
    #expect(facts.geometry.framebufferWidth == record.mode.pixelWidth)
    if let rect = record.cutoutRectangle {
      #expect(Notch(display: facts, profiles: [])?.bounds == rect)
    } else {
      #expect(facts.fingerprint.reportedNotch == nil || Notch(display: facts, profiles: []) == nil)
    }
  }

  /// No private value in the record, in either of its forms.
  @MainActor
  @Test(.enabled(if: hasBuiltIn, "needs an active built-in display"))
  func noPrivateFieldInTheLiveRecord() throws {
    let record = try ReportedGeometry.builtIn()
    let pretty = String(decoding: try record.fileBytes(), as: UTF8.self)
    let compact = String(decoding: try record.json.canonicalCompact(), as: UTF8.self)
    #expect(privateFieldsFound(in: pretty) == [])
    #expect(privateFieldsFound(in: compact) == [])
    #expect(privateValues().count > 6, "the check knows this machine's private values")
  }

  @Test func theOSVersionDropsAZeroPatch() {
    #expect(operatingSystemBuild().range(of: "^[0-9]+[A-Z][0-9]+[a-z]?$", options: .regularExpression) != nil)
    #expect(
      operatingSystemVersion().range(of: "^[0-9]+\\.[0-9]+(\\.[1-9][0-9]*)?$", options: .regularExpression) != nil)
  }
}
