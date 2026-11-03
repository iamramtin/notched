// A path in one coordinate space, the common form every design result converts to, and its SVG serialisation. The
// AppKit and SwiftUI adapters draw the same path.
import Foundation
import NotchAtlasCore

public enum FillRule: String, Sendable {
  case nonZero = "nonzero"
  case evenOdd = "evenodd"
}

/// Closed subpaths of lines and cubic Bézier curves in `Space`.
public struct DesignPath<Space: CoordinateSpace>: Equatable, Sendable {
  public enum Element: Equatable, Sendable {
    case move(Point<Space>)
    case line(Point<Space>)
    case cubic(Point<Space>, Point<Space>, Point<Space>)
    case close
  }

  public var elements: [Element]
  public var fillRule: FillRule

  public init(elements: [Element], fillRule: FillRule = .nonZero) {
    self.elements = elements
    self.fillRule = fillRule
  }

  /// One closed subpath per loop.
  public init(loops: [Loop<Space>], fillRule: FillRule = .nonZero) {
    var e: [Element] = []
    for loop in loops where !loop.isEmpty {
      e.append(.move(loop[0]))
      for p in loop.dropFirst() { e.append(.line(p)) }
      e.append(.close)
    }
    self.init(elements: e, fillRule: fillRule)
  }

  /// The path mapped into another space.
  public func transformed<To: CoordinateSpace>(by t: Transform<Space, To>) -> DesignPath<To> {
    DesignPath<To>(
      elements: elements.map { e -> DesignPath<To>.Element in
        switch e {
        case .move(let p): return .move(t.apply(p))
        case .line(let p): return .line(t.apply(p))
        case .cubic(let a, let b, let c): return .cubic(t.apply(a), t.apply(b), t.apply(c))
        case .close: return .close
        }
      }, fillRule: fillRule)
  }

  /// The bounding box of every point, control points included; nil when empty.
  public var bounds: Rect<Space>? {
    var xs: [Double] = []
    var ys: [Double] = []
    for e in elements {
      switch e {
      case .move(let p), .line(let p):
        xs.append(p.x)
        ys.append(p.y)
      case .cubic(let a, let b, let c):
        xs += [a.x, b.x, c.x]
        ys += [a.y, b.y, c.y]
      case .close: break
      }
    }
    guard let x0 = xs.min(), let y0 = ys.min() else { return nil }
    return Rect(x: x0, y: y0, width: xs.max()! - x0, height: ys.max()! - y0)
  }

  /// SVG path data with coordinates at 0.001.
  public func svgData() throws -> String {
    var parts: [String] = []
    func pt(_ p: Point<Space>) throws -> String { try fixedDecimal(p.x) + " " + fixedDecimal(p.y) }
    for e in elements {
      switch e {
      case .move(let p): parts.append("M " + (try pt(p)))
      case .line(let p): parts.append("L " + (try pt(p)))
      case .cubic(let a, let b, let c): parts.append("C " + (try pt(a)) + " " + (try pt(b)) + " " + (try pt(c)))
      case .close: parts.append("Z")
      }
    }
    return parts.joined(separator: " ")
  }
}

/// One layer of an SVG drawing.
public struct SVGLayer: Sendable {
  public var path: DesignPath<PanelPixels>
  public var fill: String
  public var stroke: String
  public var strokeWidth: Double
  public var label: String

  public init(
    _ path: DesignPath<PanelPixels>, fill: String = "none", stroke: String = "none", strokeWidth: Double = 0,
    label: String = ""
  ) {
    self.path = path
    self.fill = fill
    self.stroke = stroke
    self.strokeWidth = strokeWidth
    self.label = label
  }
}

/// An SVG document of `layers` in panel pixels, y down, showing `viewBox` at `scale` screen pixels per panel pixel.
public func svgDocument(layers: [SVGLayer], viewBox: Rect<PanelPixels>, scale: Double = 1, background: String? = nil)
  throws -> String
{
  let vb = try [viewBox.x, viewBox.y, viewBox.width, viewBox.height].map(fixedDecimal).joined(separator: " ")
  var out =
    "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"\(vb)\" width=\"\(try fixedDecimal(viewBox.width * scale))\" height=\"\(try fixedDecimal(viewBox.height * scale))\">\n"
  if let background {
    out +=
      "<rect x=\"\(try fixedDecimal(viewBox.x))\" y=\"\(try fixedDecimal(viewBox.y))\" width=\"\(try fixedDecimal(viewBox.width))\" height=\"\(try fixedDecimal(viewBox.height))\" fill=\"\(background)\"/>\n"
  }
  for l in layers {
    var attrs = "d=\"\(try l.path.svgData())\" fill=\"\(l.fill)\" fill-rule=\"\(l.path.fillRule.rawValue)\""
    if l.stroke != "none" {
      attrs += " stroke=\"\(l.stroke)\" stroke-width=\"\(try fixedDecimal(l.strokeWidth))\" stroke-linejoin=\"round\""
    }
    if !l.label.isEmpty { attrs += " data-label=\"\(l.label)\"" }
    out += "<path \(attrs)/>\n"
  }
  return out + "</svg>\n"
}
