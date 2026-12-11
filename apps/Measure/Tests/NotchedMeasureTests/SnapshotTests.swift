import AppKit
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotchedMeasure

/// The folder `NOTCHMEASURE_SNAPSHOTS` names, where the tabs are saved to look at. The test does nothing otherwise.
private let snapshotFolder: URL? = ProcessInfo.processInfo.environment["NOTCHMEASURE_SNAPSHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

@Suite(.enabled(if: snapshotFolder != nil, "set NOTCHMEASURE_SNAPSHOTS to save the tabs as pictures"))
struct SnapshotTests {
  /// `view` drawn by AppKit at 2x into a bitmap, in a window that is never shown.
  @MainActor private func render<V: View>(_ view: V, size: CGSize) throws -> CGImage {
    _ = NSApplication.shared
    let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    return try #require(rep.cgImage)
  }

  @Test @MainActor func savesTheTabs() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try withTemporaryStorageRoot {
      let model = AppModel()
      let tabs: [(String, AnyView)] = [
        ("measure", AnyView(MeasureTab(model: model).measureLook())),
        ("report", AnyView(ReportTab(model: model).measureLook())),
        ("inspector", AnyView(InspectorTab(model: model).measureLook())),
      ]
      for (name, view) in tabs {
        let image = try render(view, size: CGSize(width: 760, height: 620))
        let url = folder.appendingPathComponent("measure-\(name).png")
        let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(out, image, nil)
        #expect(CGImageDestinationFinalize(out))
      }
    }
  }
}
