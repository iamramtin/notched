# Design geometry

For developers who design around the notch, in Swift or from the command line, and want offsets, rings, clearance, and fits from a profile. `NotchedDesign` turns a profile's contour into shapes to design with: offsets, rings, smooth unions, clearance, morph families, and fitted models. It is Foundation only and builds on Linux. It has no windows, timers, or animation curves; `NotchedSwiftUI` and `NotchedAppKit` draw its paths.

Every result names its profile by id and digest in a derivation record, and carries the profile's status. A `seed` stays a seed through every operation, so design geometry never makes an unmeasured outline look authoritative. Every approximation reports how far it departs from the exact shape.

## Quick start

```sh
swift build -c release
.build/release/notched design vectors/profile-synthetic-seed.json --offsets=-4,8 --ring 2,6 --disc 1512,74,10 --fit --svg preview.svg
```

```
synthetic-seed: status seed, not authoritative
spline residual: rms 0.076 px, max 0.474 px
side-right 0.00 to 43.25 px, mean curvature 0.0001 /px
corner-right 43.50 to 82.50 px, mean curvature 0.0511 /px
bottom 82.75 to 413.25 px, mean curvature -0.0001 /px
corner-left 413.50 to 452.50 px, mean curvature 0.0511 /px
side-left 452.75 to 496.00 px, mean curvature 0.0001 /px
offset -4.00 px: area 21477.9 px², deviation 0.0010 (polygon) 0.0260 (distance field), methods agree within 0.0291 px
offset +8.00 px: area 27334.1 px², deviation 0.0010 (polygon) 0.0155 (distance field), methods agree within 0.0195 px
ring 2.00 to 6.00 px: area 1971.4 px²
smooth union, blend 8.00 px: 1 loop(s), area 23728.7 px², deviation 0.0060 px
free left at 4.00 px clearance: x 0.000, y 0.000, 1324.000 × 64.000 px
free right at 4.00 px clearance: x 1700.000, y 0.000, 1324.000 × 64.000 px
free below at 4.00 px clearance: x 0.000, y 68.000, 3024.000 × 1896.000 px
fit superellipse: left 1328.003, right 1695.997, depth 64.001, corner 19.677 (n 1.959), shoulder 0.000; max deviation 0.512 px
fit two-radius: left 1328.001, right 1695.999, depth 64.002, corner 19.990 (n 2.000), shoulder 0.000; max deviation 0.491 px
fit bezier: 88 curves, max deviation 0.050 px
```

The vector is a whole-pixel staircase, so the smooth models miss its steps by half a pixel; the Bézier curves follow them. Negative offsets need the `--offsets=-4,8` form. `--json` prints the same as one object, with derivation records. Its keys:

- Always: `authoritative`, `digest`, `freeRectangles`, `length`, `offsets`, `ok`, `profile` (the profile's id), `residual`, `segments`, and `status`.
- `ring` with `--ring`, `union` with `--disc`, and `fits` with `--fit`.
- `residual`: `{"max", "rms"}`, the spline residual in px. `segments`: one `{"name", "from", "to", "meanCurvature", "peakCurvature"}` per segment, as the text lines show. `length` is a number in px: the arc length of the fitted spline over the whole contour, 478.97 for the synthetic seed. A segment's `from` and `to` are positions along the contour's own polyline, so the last `to` (496.00 for the seed) is not `length`.
- `offsets`: one `{"distance", "area", "maxDeviation", "agreement", "derivation"}` per offset. `maxDeviation` is `{"polygon", "distanceField"}`, the deviation of each method, and `agreement` is the distance within which the methods agree. `derivation` is the polygon method's record.
- `freeRectangles`: one `{"side", "rect"}` each, with `rect` as `{"x", "y", "width", "height"}`.
- `ring`: `{"area", "maxDeviation", "derivation"}`. `union`: `{"loops", "area", "maxDeviation", "derivation"}`.
- `fits`: one `{"kind", "maxDeviation", "rms", "model"}` per fitted model, with the model's parameters under `model` (the superellipse and two-radius fits have `cornerRadius`, `depth`, `exponent`, `left`, `right`, and `shoulderRadius`), and `{"kind": "bezier", "curves", "maxDeviation"}` for the Bézier fit. A hole's kinds are `circle`, `stadium`, and `bezier`.

In code:

```swift
let contour = try NotchContour(profile: profile)        // profile must be sealed
let grown = try contour.offset(8)                       // OffsetShape: loops, maxDeviation, status, derivation
let band = try contour.ring(inner: 2, outer: 6)
let blob = try contour.smoothUnion(with: Disc(centre: Point(x: 1512, y: 74), radius: 10), radius: 8)
let room = try contour.freeRectangle(.left, clearance: 4)
```

## The notch on this Mac

`Notch` in `NotchedMac` does the lookup, the fallback, and the coordinates in one value:

```swift
import NotchedMac
import NotchedSwiftUI

if let notch = Notch.builtIn() {
  let band = try notch.ring(6, 14)        // DesignPath<PanelPixels>, 6 to 14 px outside the outline
  let frame = notch.frame(padding: 64)    // the part of the panel a view over the notch shows
  let window = notch.screenRect(padding: 64)  // the same rectangle in AppKit global coordinates
  let shape = DesignShape(band, frame: frame)  // fills a view of window's size
}
```

- **Lookup.** `Notch.builtIn(extraProfiles:)` reads the built-in display's facts, then takes the most trusted profile for its key, and among equally trusted ones the most recently measured, from the published profiles (`BundledProfiles`) and any valid profiles in `extraProfiles`. It is nil when no built-in display is active or the display reports no notch. `Notch(display:profiles:)` holds the same logic for any `DisplayFacts` and list of profiles.
- **Packaging.** The published profiles and the model catalogue are compiled into `NotchedProfiles` from `scripts/embed-profiles.sh`, so a copied binary or an app packaged by its own script finds them with no other file. They also ship as the resource bundle `Notched_NotchedProfiles.bundle` (`Notched_NotchedProfiles.resources` on Linux), for tools that read the files; nothing needs it at run time except `release-assets`.
- **Fallback.** Only a profile measured or better gives the outline, and `status` is its status. Otherwise the outline is the rectangle macOS reports, converted to panel pixels: `source` is `reportedGeometry`, `profile` is nil, and `status` is `reported`. No profile is made from it. `source` is `profile` whenever a profile gives the outline, a seed included. A seed is never presented as the real outline: it is kept apart in `seed`. A caller can opt in with `allowSeed: true` on `Notch(display:profiles:)` or `Notch.builtIn(extraProfiles:allowSeed:)`. Then the most trusted seed, which includes the seeds Notched Measure and NotchFit keep in `~/Library/Application Support/Notched Measure/seeds`, gives the outline when no measured profile exists, and `status` stays `seed`.
- **Geometry.** `outline` and `bounds` are in panel pixels. `offset(_:)` and `ring(_:_:)` take panel pixels and return a `DesignPath<PanelPixels>`. For a profile, `contour()` gives the `NotchContour` for every other operation, and its results carry `status`. For reported geometry, `offset(_:)` and `ring(_:_:)` come from `TopEdgeRectangle`, the same polygon offset applied to the rectangle, and `contour()` throws a `profile` error: the rectangle is not a profile's contour.
- **Placement.** `frame(padding:)` is `bounds` grown by `padding` panel pixels and cut to the panel, so its top edge is the panel's. `screenRect(padding:)` is that rectangle in AppKit global coordinates, for a window whose content `DesignShape(_:frame:)` stretches the frame onto. On the 3024 × 1964 panel at 1512 × 982 pt, a 368 × 64 px notch at x 1328 px gives `screenRect()` of 184 × 32 pt at (664, 950): its top edge is the screen's. The conversion from the reported points to panel pixels is exact in every mode, scaled ones included; the reported rectangle itself is rounded by macOS to points, which in a mode with 1.68 panel pixels per point moves an edge by up to 0.84 px.

[`Examples/NotchHalo`](../Examples/NotchHalo) draws a ring around the notch this way.

## Coordinates

Results are in panel pixels (`Point<PanelPixels>`). Points, vectors, rectangles, transforms, and `DesignPath` carry their space in their type, so passing panel pixels where view coordinates are expected does not compile; a test type-checks such programs against the built modules and expects them to fail. Convert with a `Transform`, such as `DisplayGeometry.panelToPoints`, or `mapping(_:onto:flipY:)` from one rectangle onto another (`flipY` for AppKit's y-up views).

## The contour

`NotchContour` splits the contour at its run along the panel's top edge. The rest, from the run's right end round to its left, is the curve the spline follows. A contour that does not meet the top edge, a hole inside the panel, is closed (`isClosed`): the spline is periodic and the whole contour is the curve. A hole on the top edge (attachment `top-edge`, such as an island-style stadium) is split like a notch, so `isClosed` is false, but its region is not continued above the panel. `verticalExtent` is the curve's lowest and highest y; on a notch the lower bound is 0.

- **Spline.** The curve resampled every 0.25 px or less, smoothed by penalised least squares on second differences (a discrete smoothing spline), then interpolated by a cubic spline. `smoothing` (default 6 px) is the length scale averaged over: features shorter than it are attenuated by half or more. `residual` gives the RMS and largest distance from the contour's vertices to the spline; the largest sits where curvature jumps, at the ends of a radius.
- **Differential geometry.** `point(at:)`, `tangent(at:)`, `normal(at:)` (pointing out of the cut-out), `curvature(at:)` (positive where convex), and `arcLength(from:to:)`. The parameter is the arc length of the contour's own polyline.
- **Segments.** The definition shared with the sample plan and the error figures (see `definition.md`, Segments): stretches whose curvature exceeds `curvatureThreshold` (default 0.015 px⁻¹, a radius of 67 px) and whose net turning is at least 15° are corners when convex and shoulders when concave; the rest are straight, called sides when mostly vertical and bottom when horizontal and lowest. Stretches shorter than the smoothing length join their longer neighbour. Sides, corners, and shoulders are named with their side, such as `corner-left`. Nothing is assumed: a contour without shoulders has none, and one with two lower corners on a side gets numbered names.

## The region

The housing continues above the panel, so the operations work on the cut-out continued 64 px above the top edge (`extensionHeight`) and clip results to the panel. Inner offsets therefore run up to the panel's edge instead of closing below it, and must stay smaller than the extension. A hole is not continued, on the top edge or inside the panel: its region is the contour itself, so an inward offset of a stadium on the top edge is a smaller stadium whose top lies below the edge.

An inward offset of a hole must stay under the hole's inscribed radius, the radius of the largest circle inside it (just under 12 px for `vectors/schema-0.4/profile-synthetic-hole.json`, which the message prints as 11.999). At or past it the offset contour would vanish or turn inside out, so `offset`, `offsets` and `ring` throw a `usage` error naming the offset and the cut-out, and `notched design --offsets=-20` on that profile exits 2 with the same message. The check covers every closed region (a hole, wherever it lies) and no notch, whose inward offsets are limited by the extension above. The radius found is never above the true radius.

## Offsets

`offset(_:method:)` grows the cut-out by a distance (shrinks it when negative). Two independent implementations:

| Method | How | Error |
| --- | --- | --- |
| `polygon` | Each edge moved along its outward normal, joined at every vertex by an arc about it (swept backwards at a reflex vertex). The offset is the region this curve winds round a positive number of times; the curve is split where it crosses itself and each piece kept or dropped by its winding. | Arcs flattened to within `tolerance` (default 0.001 px). |
| `distanceField` | The exact signed distance sampled every `spacing` px (default 0.25), contoured by marching squares. Each crossing is found by root finding on the exact distance, and where a cell's two crossings have normals more than 30° apart, the corner where their tangents meet is added. | Detail finer than the grid is lost. |

`maxDeviation` is the largest gap between |the result's distance to the cut-out| and the offset, over the result's vertices and edge midpoints, measured with exact distances for both methods.

The two methods agree within 0.05 px for offsets from −8 to +32 px on these synthetic contours: circular corners with shoulders, an asymmetric superellipse corner, a row-traced probe start, a whole-pixel staircase, and a contour with 0.05 px of noise every 0.2 px. The noisy contour needs a 0.1 px grid; at 0.25 px its offsets near zero miss up to 0.09 px. Where edges overlap exactly, as on a staircase, the polygon method offsets a copy moved by at most 1e-7 px.

## Rings and smooth unions

- **Rings.** `ring(inner:outer:)` is the band between two offsets: the outer loops, then the inner loops reversed, filled by the nonzero rule.
- **Shapes as fields.** `ShapeField` values are negative inside: `Disc`, `RoundedRectangle`, and `PolygonShape` give exact signed distances. `contour.field` is the cut-out's.
- **Smooth unions.** `smoothUnion(with:radius:)` joins the cut-out to a shape, blending the seam with the quadratic polynomial smooth minimum, `min(a, b) − h²·radius/4` with `h = max(radius − |a − b|, 0)/radius`. Radius 0 is the plain union, and away from the seam the field is the exact distance to the union. `shape(_:)` contours any field built from these, such as a `Grown` or nested `SmoothUnion`. Results report the contour's departure from the field's zero set, estimated at each edge midpoint as |value| / |gradient|.

## Clearance

- `distance(to:)`: the signed distance from a panel point to the cut-out, and the nearest point of its outline.
- `freeRectangle(_:clearance:bandHeight:)` and `freeRectangle(_:clearance:band:)`: the largest rectangle that keeps `clearance` px from the cut-out, exact for the contour's polygon, or nil when there is no room. `freeRectangles(clearance:bandHeight:)` returns every side that has room.
  - A notch has `left`, `right` and `below`. `left` and `right` run from the panel's side to the cut-out within a band from the top edge (by default the cut-out's depth), and `below` spans the panel under it.
  - A hole has four. `above` spans the panel's width from the top edge to `clearance` above the hole. `left` and `right` cover the band from `clearance` above the hole to `clearance` below it, clamped to the panel, so the four rectangles meet along their seams. `below` starts `clearance` under the hole. The four corners round the hole are in none of them: the exact free region is the panel less `offset(clearance)`.
  - `band` is a range of y values within the panel; `bandHeight` is the range from 0 to that height. The derivation record of `left` and `right` of a notch holds `bandHeight`. For a hole, or a band that does not start at 0, it holds `bandBottom`, the band's largest y, and `bandTop`, written only when it is not 0; `band: bandTop...bandBottom` replays the rectangle.
  - `left` and `right` are nil when the band misses the cut-out grown by `clearance`, such as a band wholly above or below a hole: nothing limits them there.
  - `ClearanceSide` has the case `above`, added after `below`: a `switch` over the enum outside this package needs a case for it. A notch never yields `above`.

## Morph families

`MorphFamily(_:count:anchors:)` resamples several closed shapes to the same number of points so that point-by-point interpolation moves matching features together. Anchors are support points, the point of each shape furthest in each of `anchors` directions starting straight up (the middle of a flat run when several tie), and points between anchors are spread evenly by arc length. `shape(at:)` interpolates; `maxDeviation` is the largest distance between a shape and its resampled form. Shapes must be single loops close enough to convex that their support points come in order.

## Fits

Fits describe a contour; nothing in the library derives geometry from one, and the contour stays the shape of record.

- `fitModel(.superellipse)`: a rectangle hanging from the top edge, superellipse lower corners (radius and exponent fitted), and circular shoulders, by least squares.
- `fitModel(.twoRadius)`: the same with circular corners: a corner radius and a shoulder radius.
- `fitBezier(tolerance:)`: cubic Béziers by Schneider's method, split at segment boundaries with the spline's tangents there, so the curves join smoothly.

- `fitHole(.circle)` and `fitHole(.stadium)`: for a closed contour, a `HoleModel` (see Hole shapes) by least squares of the distance from the contour's vertices to the model, searched by simplex from the vertices' mean (circle) or the area centroid and principal axis (stadium). The result is a `HoleModelFit` with the `model`, `maxDeviation`, `rms` and `derivation`. A stadium whose half-length comes out under `HoleModel.outlineTolerance` (0.001 px) is reported as a circle, and its angle lies in (-pi/2, pi/2]. The fitted radius is at least 0.5 px. `fitHole` on a notch's contour, and `fitModel` on a closed contour or a hole's, throw a `profile` error; a hole on the top edge is fitted on its whole contour, the run along the edge included. `fitBezier` works on all of them.

Each reports `maxDeviation`, the symmetric Hausdorff distance to the contour off the top edge (for a hole fit, to the whole contour).

## Hole shapes

`HoleModel` describes a closed rounded opening inside the panel as a function of a few numbers: `.circle(centre:radius:)`, or `.stadium(centre:halfLength:radius:angle:)`, two semicircles of `radius` joined by straight sides, with `halfLength` running from `centre` to each semicircle's centre along `angle` (radians, y down, from +x towards +y; 0 is horizontal, pi/2 vertical). A stadium of half-length 0 is a circle, which `.circle` states.

- `area`, `bounds`, and `distance(to:)` (signed: negative inside) are exact; `contains(_:)` is `distance(to:) <= 0`.
- `outline(step:)` is a closed polygon, clockwise as seen on the panel, no vertex repeated, neighbours at most `step` px apart (0.2 by default), with every vertex on the shape and every chord within `HoleModel.outlineTolerance` (0.001 px) of it.
- `validated()` and `outline(step:)` throw a `profile` error for a radius or half-length that is not above 0, a value that is not finite, or a `step` that is not above 0.

## Adapters

| Adapter | Module | Input |
| --- | --- | --- |
| SVG path data and documents | `NotchedDesign` | `DesignPath<Space>.svgData()`, `svgDocument(layers:viewBox:)` |
| `CGPath` | `NotchedAppKit` | `DesignPath<ViewLocal>.cgPath` |
| `CAShapeLayer` | `NotchedAppKit` | `CAShapeLayer(path:)`, `setPath(_:)`, fill rule included |
| SwiftUI `Shape` | `NotchedSwiftUI` | `DesignShape(path, frame:)`, the panel rectangle `frame` stretched to the view |
| SwiftUI `Shape`, `Animatable` | `NotchedSwiftUI` | `MorphShape(family, frame:, position:)`; animating `position` moves along the family |

The AppKit adapters take view-local paths only, so the transform from panel pixels is always written out. SwiftUI fills take the fill rule at draw time: use `FillStyle(eoFill:)` to match `fillRule`.
