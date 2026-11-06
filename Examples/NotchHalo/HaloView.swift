// The halo: a ring of light around the notch, and a caption saying where its outline comes from.
import NotchedCore
import NotchedDesign
import NotchedMac
import NotchedSwiftUI
import SwiftUI

/// How far the window reaches past the notch on each side, in panel pixels: room for the ring, its glow, and the
/// caption.
let haloPadding = 64.0

/// Where the outline comes from: the profile's status and its 95% error, or the reported rectangle.
func caption(_ notch: Notch) -> String {
  guard let profile = notch.profile else {
    return notch.seed == nil ? "reported rectangle · no profile" : "reported rectangle · seed not shown"
  }
  let bounds = [profile.error.contourMax95Straight, profile.error.contourMax95Corner].compactMap { $0 }
  guard let worst = bounds.max() else { return notch.status.rawValue }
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
      shape.fill(scheme == .dark ? haloTint : haloPurple).blur(radius: 5)
      shape.fill(haloPurple)
      Text(caption(notch))
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(scheme == .dark ? Color.white : Color.black)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Capsule().fill(scheme == .dark ? Color.black.opacity(0.7) : Color.white.opacity(0.85)))
        .padding(.bottom, 2)
    }
  }
}
