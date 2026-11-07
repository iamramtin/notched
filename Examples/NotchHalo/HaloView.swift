// The halo: a ring of light around the notch, and a caption saying where its outline comes from.
import NotchedCore
import NotchedDesign
import NotchedMac
import NotchedSwiftUI
import SwiftUI

/// How far the window reaches past the notch on each side, in panel pixels: room for the ring, its glow, and the
/// caption below it. The glow's blur reaches about 3 radii past the ring, 22 pt below the notch, and the caption sits
/// beyond that, so the glow fades to nothing before the caption and before the window's edge.
let haloPadding = 112.0

/// The blur radii of the glow's layers, widest first, in points. Stacked, they fade out in steps with no visible edge.
let glowRadii: [Double] = [7, 5.5, 4, 2.5, 1]

/// The space between the caption and the window's bottom edge, in points.
let captionInset = 6.0

/// The numbers a hardware check needs: the display mode, what macOS reports for the notch, and where the outline and
/// the window land.
func describe(_ notch: Notch) -> String {
  let g = notch.display.geometry
  func n(_ v: Double) -> String { String(format: "%.3f", v) }
  func rect<S>(_ r: Rect<S>) -> String { "\(n(r.width)) × \(n(r.height)) at (\(n(r.x)), \(n(r.y)))" }
  var lines = [
    "mode: \(n(g.pointWidth)) × \(n(g.pointHeight)) pt, framebuffer \(g.framebufferWidth) × \(g.framebufferHeight) px, "
      + "panel \(g.panelWidth) × \(g.panelHeight) px",
    "scale: \(n(g.scale)) framebuffer px per point, \(n(Double(g.panelWidth) / g.pointWidth)) × "
      + "\(n(Double(g.panelHeight) / g.pointHeight)) panel px per point",
  ]
  if let r = notch.display.fingerprint.reportedNotch { lines.append("reported notch: \(rect(r)) pt, top-left origin") }
  lines.append("outline bounds: \(rect(notch.bounds)) panel px")
  let w = notch.screenRect(padding: haloPadding)
  lines.append("window: \(n(w.width)) × \(n(w.height)) at (\(n(w.minX)), \(n(w.minY))) pt, AppKit global")
  return lines.joined(separator: "\n")
}

/// Where the outline comes from: the profile's status and its 95% error, or the reported rectangle.
func caption(_ notch: Notch) -> String {
  guard let profile = notch.profile else {
    return notch.seed == nil ? "reported rectangle · no profile" : "reported rectangle · seed not shown"
  }
  let bounds = [profile.error.contourMax95Straight, profile.error.contourMax95Corner].compactMap { $0 }
  guard let worst = bounds.max() else {
    // a seed has no error to give: say how it was made
    let how = profile.measurements.first.map { " · " + $0.method.rawValue.replacingOccurrences(of: "-", with: " ") }
    return notch.status.rawValue + (notch.status == .seed ? how ?? "" : "")
  }
  return notch.status.rawValue + " · ±" + String(format: "%.1f", worst) + " px"
}

/// Notched's purple, #5b3fc4, for the ring.
let haloPurple = Color(.sRGB, red: 0x5b / 255.0, green: 0x3f / 255.0, blue: 0xc4 / 255.0)
/// A lighter tint of it, #9482d9, for the glow on a dark background, where the purple itself would barely show.
let haloTint = Color(.sRGB, red: 0x94 / 255.0, green: 0x82 / 255.0, blue: 0xd9 / 255.0)

/// The ring from 6 to 14 px outside the notch, glowing, with the caption under it. Shows `notch.frame(padding:)`
/// stretched to the view, so it lines up with the notch in a window at `notch.screenRect(padding:)`.
struct HaloView: View {
  let notch: Notch
  let ring: DesignPath<PanelPixels>
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let shape = DesignShape(ring, frame: notch.frame(padding: haloPadding))
    ZStack(alignment: .bottom) {
      ForEach(glowRadii, id: \.self) { radius in
        shape.fill(scheme == .dark ? haloTint : haloPurple).opacity(0.4).blur(radius: radius)
      }
      shape.fill(haloPurple)
      Text(caption(notch))
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(scheme == .dark ? Color.white : Color.black)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Capsule().fill(scheme == .dark ? Color.black.opacity(0.4) : Color.white.opacity(0.85)))
        .padding(.bottom, captionInset)
    }
  }
}
