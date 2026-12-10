// ScreenShape on macOS: a shape for any NSScreen, the built-in display and its changes, CGPath, CAShapeLayer, SwiftUI,
// and screenshots.
#if canImport(AppKit)
  import AppKit
  import NotchedCore
  import NotchedDesign
  import NotchedMac
  import NotchedProfiles
  import QuartzCore
  import SwiftUI

  extension ScreenShape {
    /// The shape of `screen`, from the profiles published with Notched and, with `allowSeed`, the seeds of Notched
    /// Measure and NotchFit (`trust` is then `seed`). A screen with no cut-out, such as an external display, has
    /// `cutout == .none`.
    @MainActor
    public init(for screen: NSScreen, allowSeed: Bool = true) {
      let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
      if let facts = activeDisplayFacts().first(where: { $0.displayID == number?.uint32Value }) {
        self.init(facts: facts, allowSeed: allowSeed)
      } else {
        let scale = screen.backingScaleFactor
        let width = Int((screen.frame.width * scale).rounded())
        let height = Int((screen.frame.height * scale).rounded())
        let geometry = DisplayGeometry(
          panelWidth: width, panelHeight: height, framebufferWidth: width, framebufferHeight: height,
          pointWidth: screen.frame.width, pointHeight: screen.frame.height,
          globalOrigin: Point(x: screen.frame.minX, y: screen.frame.minY))
        self.init(
          key: ProfileKey(
            modelIdentifier: "", panelWidth: width, panelHeight: height, displayVendor: 0, displayProduct: 0),
          geometry: geometry, reportedNotch: nil, profiles: [], allowSeed: allowSeed)
      }
    }

    @MainActor
    init(facts: DisplayFacts, allowSeed: Bool) {
      let seeds = allowSeed ? currentNotchSeeds() : []
      self.init(
        key: facts.key, geometry: facts.geometry, reportedNotch: facts.fingerprint.reportedNotch,
        profiles: seeds + BundledProfiles.all, allowSeed: allowSeed)
    }

    /// The shape of the built-in display, seeds allowed; nil only when no built-in display is active.
    @MainActor
    public static var builtIn: ScreenShape? {
      activeDisplayFacts().first(where: \.isBuiltIn).map { ScreenShape(facts: $0, allowSeed: true) }
    }

    /// The built-in display's shape now, and again after every change to the screens (a mode change, a display
    /// connected or disconnected). Nothing is sent while no built-in display is active.
    @MainActor
    public static var changes: AsyncStream<ScreenShape> {
      AsyncStream { continuation in
        if let shape = builtIn { continuation.yield(shape) }
        let observer = ObserverToken(
          NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
          ) { _ in
            MainActor.assumeIsolated {
              if let shape = builtIn { continuation.yield(shape) }
            }
          })
        continuation.onTermination = { _ in NotificationCenter.default.removeObserver(observer.token) }
      }
    }

    /// The outline grown by `outset` points, in points from the screen's top-left, y down; empty with no cut-out, or
    /// when the offset cannot be made (such as shrinking past the outline).
    public func notchPath(outset: CGFloat = 0) -> CGPath {
      cgPath(outlinePath(outset: Double(outset)))
    }

    /// The visible area as a path in points, from the screen's top-left, y down: `visibleOutline()` as a `CGPath`. Fill
    /// it with the nonzero rule.
    public func visiblePath() -> CGPath {
      cgPath(visibleDesignPath())
    }

    /// The band between the outline grown by `inner` and by `outer` points (inner < outer): a stroke around the
    /// cut-out. Fill it with the nonzero rule. Empty with no cut-out, or when the distances are out of range.
    public func notchRing(inner: CGFloat, outer: CGFloat) -> CGPath {
      cgPath(ringPath(inner: Double(inner), outer: Double(outer)))
    }

    /// A layer the size of the screen in points, geometry flipped so its coordinates match `notchPath`, filled black
    /// with `notchPath(outset:)`: a mask or an overlay.
    public func cutoutLayer(outset: CGFloat = 0) -> CAShapeLayer {
      let layer = CAShapeLayer()
      layer.frame = CGRect(origin: .zero, size: size)
      layer.isGeometryFlipped = true
      layer.path = notchPath(outset: outset)
      layer.fillColor = CGColor(gray: 0, alpha: 1)
      return layer
    }

    /// `coverageAlpha(width:height:)` as an 8-bit greyscale image of `pixelSize` (255 = hidden).
    public func coverage(for pixelSize: CGSize) -> CGImage {
      let width = max(1, Int(pixelSize.width.rounded()))
      let height = max(1, Int(pixelSize.height.rounded()))
      let bytes = coverageAlpha(width: width, height: height)
      let provider = CGDataProvider(data: Data(bytes) as CFData)!
      return CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    /// `screenshot`, a capture of the whole screen, with the cut-out drawn in black over it at its own pixel size;
    /// unchanged with no cut-out.
    public func applied(to screenshot: CGImage) -> CGImage {
      guard cutout != .none else { return screenshot }
      let width = screenshot.width
      let height = screenshot.height
      let space = screenshot.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
      guard
        let context = CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: space.model == .rgb ? space : CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return screenshot }
      let all = CGRect(x: 0, y: 0, width: width, height: height)
      context.draw(screenshot, in: all)
      context.clip(to: all, mask: coverage(for: CGSize(width: width, height: height)))
      context.setFillColor(CGColor(gray: 0, alpha: 1))
      context.fill(all)
      return context.makeImage() ?? screenshot
    }

    /// The outline as a SwiftUI shape, scaled from the screen's size to the frame it is drawn in.
    public var swiftUIShape: some Shape { ScreenNotchShape(path: notchPath(), size: size) }
  }

  /// `notchPath()` scaled from the screen's size in points to the rectangle it is drawn in.
  struct ScreenNotchShape: Shape {
    nonisolated(unsafe) let path: CGPath
    let size: CGSize

    func path(in rect: CGRect) -> Path {
      guard size.width > 0, size.height > 0 else { return Path() }
      let t = CGAffineTransform(translationX: rect.minX, y: rect.minY)
        .scaledBy(x: rect.width / size.width, y: rect.height / size.height)
      return Path(path).applying(t)
    }
  }

  private final class ObserverToken: @unchecked Sendable {
    let token: NSObjectProtocol
    init(_ token: NSObjectProtocol) { self.token = token }
  }

  private func cgPath(_ path: DesignPath<DisplayPoints>?) -> CGPath {
    let out = CGMutablePath()
    for element in path?.elements ?? [] {
      switch element {
      case .move(let p): out.move(to: CGPoint(x: p.x, y: p.y))
      case .line(let p): out.addLine(to: CGPoint(x: p.x, y: p.y))
      case .cubic(let a, let b, let p):
        out.addCurve(
          to: CGPoint(x: p.x, y: p.y), control1: CGPoint(x: a.x, y: a.y), control2: CGPoint(x: b.x, y: b.y))
      case .close: out.closeSubpath()
      }
    }
    return out
  }

  /// The current notch seeds of Notched Measure and NotchFit, as `Notch.currentSeeds(in: Notch.seedsFolder)` reads them.
  private func currentNotchSeeds() -> [Profile] {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    _ = try? SeedsFolder.migrate(applicationSupport: support)
    let folder = SeedsFolder.url(applicationSupport: support)
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    return names.sorted().filter { $0.hasSuffix(".json") && !$0.hasSuffix(".previous.json") }.compactMap {
      try? loadProfile(atPath: folder.appendingPathComponent($0).path)
    }.filter { $0.status == .seed && $0.resolvedCutout.kind == .notch }
  }
#endif
