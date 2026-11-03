// NotchAtlasAppKit: CGPath and CAShapeLayer adapters for NotchAtlasDesign geometry. Paths must be in view-local
// coordinates first, so the conversion from panel pixels is always an explicit transform.
import CoreGraphics
import NotchAtlasCore
import NotchAtlasDesign
import QuartzCore

/// Module identity.
public enum NotchAtlasAppKit {
  /// Version of the core library this module was built against.
  public static let coreVersion = NotchAtlasDesign.coreVersion
}

extension DesignPath where Space == ViewLocal {
  /// The path as a Core Graphics path.
  public var cgPath: CGPath {
    let p = CGMutablePath()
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

  /// The fill rule for a shape layer.
  public var shapeLayerFillRule: CAShapeLayerFillRule { fillRule == .evenOdd ? .evenOdd : .nonZero }
}

extension CAShapeLayer {
  /// Sets the layer's path and fill rule from `path`.
  public func setPath(_ path: DesignPath<ViewLocal>) {
    self.path = path.cgPath
    fillRule = path.shapeLayerFillRule
  }

  /// A shape layer drawing `path`.
  public convenience init(path: DesignPath<ViewLocal>) {
    self.init()
    setPath(path)
  }
}
