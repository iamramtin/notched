// The picture NotchFit lays over the notch, as pixels: a black apron round the notch, mid grey inside the outline
// where the housing does not hide the panel, and the dots. One pixel here is one panel pixel.
import Foundation
import NotchedCore

/// The picture's colours, as sRGB bytes.
public enum FitColour {
  /// Slack: pixels inside the outline that the housing may not hide, #55555c.
  public static let slack: [UInt8] = [0x55, 0x55, 0x5c, 255]
  /// The apron round the notch.
  public static let apron: [UInt8] = [0, 0, 0, 255]
  /// The dots, #f6c27a.
  public static let dot: [UInt8] = [0xf6, 0xc2, 0x7a, 255]
  /// The target marks, Mimeo's gold #e8962e.
  public static let mark: [UInt8] = [0xe8, 0x96, 0x2e, 255]
}

/// How far the apron reaches past the outline, in points; the window's scale turns it into pixels.
public let apronPoints = 24.0

extension HandFit {
  /// The apron's shape: the outline grown by `distance` px, meeting the top edge with a small shoulder beyond the
  /// outline's own.
  public func apron(distance: Double) -> NotchShape {
    guard sides == .apart else { return shape.grown(by: distance, shoulder: shoulder + distance / 2) }
    return shape.grown(by: distance, shoulderGrowth: distance / 2)
  }

  /// RGBA bytes, row-major, for the panel pixels in `window`: the apron in black `apronDistance` px round the outline,
  /// slack grey inside it, and the dots in gold unless `dotsVisible` is false. Pixels beyond the apron are clear.
  public func raster(window: PixelRect, apronDistance: Double, dotsVisible: Bool = true) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: window.width * window.height * 4)
    let apron = apron(distance: apronDistance)
    let shape = shape
    let rows = min(window.height, Int((apron.depth).rounded(.up)) + 1 - window.y)
    func put(_ column: Int, _ row: Int, _ colour: [UInt8]) {
      let c = column - window.x
      let r = row - window.y
      guard c >= 0, c < window.width, r >= 0, r < window.height else { return }
      let i = (r * window.width + c) * 4
      out.replaceSubrange(i..<i + 4, with: colour)
    }
    if rows > 0 {
      for r in 0..<rows {
        let row = window.y + r
        for c in 0..<window.width {
          let column = window.x + c
          if shape.containsPixel(column: column, row: row) {
            put(column, row, FitColour.slack)
          } else if apron.containsPixel(column: column, row: row) {
            put(column, row, FitColour.apron)
          }
        }
      }
    }
    if dotsVisible { for d in dots { put(d.column, d.row, FitColour.dot) } }
    return out
  }
}
