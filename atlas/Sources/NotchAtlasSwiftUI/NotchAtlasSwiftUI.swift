// NotchAtlasSwiftUI: SwiftUI adapters for NotchAtlasDesign geometry. Each shape shows a rectangle of the panel,
// `frame`, stretched to the view's bounds; fill with `FillStyle(eoFill:)` matching the path's fill rule.
import NotchAtlasCore
import NotchAtlasDesign
import SwiftUI

/// Module identity.
public enum NotchAtlasSwiftUI {
  /// Version of the core library this module was built against.
  public static let coreVersion = NotchAtlasDesign.coreVersion
}

extension DesignPath where Space == ViewLocal {
  /// The path as a SwiftUI path.
  public var swiftUIPath: Path {
    var p = Path()
    for e in elements {
      switch e {
      case .move(let a): p.move(to: CGPoint(x: a.x, y: a.y))
      case .line(let a): p.addLine(to: CGPoint(x: a.x, y: a.y))
      case .cubic(let a, let b, let c):
        p.addCurve(to: CGPoint(x: c.x, y: c.y), control1: CGPoint(x: a.x, y: a.y), control2: CGPoint(x: b.x, y: b.y))
      case .close: p.closeSubpath()
      }
    }
    return p
  }
}

func viewRect(_ r: CGRect) -> Rect<ViewLocal> {
  Rect(x: r.minX, y: r.minY, width: r.width, height: r.height)
}

/// A design path as a SwiftUI shape.
public struct DesignShape: Shape {
  public var path: DesignPath<PanelPixels>
  /// The part of the panel the view shows.
  public var frame: Rect<PanelPixels>

  public init(_ path: DesignPath<PanelPixels>, frame: Rect<PanelPixels>) {
    self.path = path
    self.frame = frame
  }

  public func path(in rect: CGRect) -> Path {
    path.transformed(by: mapping(frame, onto: viewRect(rect))).swiftUIPath
  }
}

/// A shape of a morph family; animating `position` moves between the family's shapes point by point.
public struct MorphShape: Shape, Animatable {
  public var family: MorphFamily<PanelPixels>
  public var frame: Rect<PanelPixels>
  /// From 0 (the first shape) to the number of shapes − 1 (the last).
  public var position: Double

  public init(_ family: MorphFamily<PanelPixels>, frame: Rect<PanelPixels>, position: Double) {
    self.family = family
    self.frame = frame
    self.position = position
  }

  public var animatableData: Double {
    get { position }
    set { position = newValue }
  }

  public func path(in rect: CGRect) -> Path {
    DesignPath(loops: [family.shape(at: position)]).transformed(by: mapping(frame, onto: viewRect(rect))).swiftUIPath
  }
}
