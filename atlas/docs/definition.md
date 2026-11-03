# Definition

A NotchAtlas profile describes a display cut-out as **orthographic occlusion in panel pixels**: the set of points on the panel's pixel plane that the cut-out hides when viewed straight on, perpendicular to the panel. Schema 0.2 names this definition `orthographic-occlusion/1`.

## Coordinates

- **Panel pixels.** The panel's native pixel grid, origin at the top-left corner of the active area, x to the right, y down. Pixel (i, j) is the unit square [i, i+1) × [j, j+1). Lengths are in panel pixels.
- **Contour.** A closed polyline: the last vertex joins the first. Vertices run clockwise as seen on the panel, so the shoelace area in y-down coordinates is positive. Consecutive vertices are at most 0.25 px apart, the closing edge included. Where the cut-out meets the panel's border, the contour runs along the border.
- **Coverage.** The fraction of a pixel's area inside the contour, from 0 to 1. A profile may list measured coverage for individual pixels. Any pixel not listed takes the exact area of the contour over it.

Other spaces derive from the panel by the display mode:

| Space | Origin and axes | From panel pixels |
| --- | --- | --- |
| Framebuffer pixels | top-left, y down | scale by framebuffer size / panel size, per axis |
| Display points | top-left, y down | framebuffer pixels / scale |
| AppKit global points | bottom-left of the main display, y up | display points flipped and offset by the screen's frame |

In a mode whose framebuffer is not the panel's size, macOS resamples the framebuffer onto the panel. A framebuffer pixel's coverage is then the share of its area, mapped onto the panel, that the contour covers.

## Parallax

The occluding edge sits a depth `d` above the pixel plane. Seen at angle θ from the panel's normal, the edge appears moved across the pixels by

```
shift = d · tan θ
```

away from the viewer. A camera at panel position C, height z above the panel, sees the pixel at p hidden when `p + (C − p) · d / z` falls inside the orthographic contour. Reduction corrects each measured edge point back by that amount when `d` is known, and solves for `d` from sessions at several camera positions. The profile records `d` and its standard error in millimetres, or null when not measured.

Even a straight-on photograph sees each side of the cut-out at a different angle: from 400 mm, a point 18 mm off-centre is seen at 2.6°. With `d` = 0.5 mm, that moves the edge by 0.023 mm, about 0.23 px at a 0.1 mm pitch.

## Status

| Status | Meaning | Authoritative |
| --- | --- | --- |
| `reported` | Only what macOS reports: a rectangle, never the real outline | no |
| `seed` | A starting point: a probe on the panel, an imported mask, or a shape not measured by a reduction method | no |
| `measured` | One session reduced by a reduction method (observer vernier and matching, edge integration, or photometry), with its error figures and evidence digest | yes |
| `corroborated` | Two independent sessions or methods that agree within their errors. By the observer method: both tasks, on two or more days, agreeing on the straight edges, by an observer whose calibration allows it | yes |
| `validated` | Corroborated, with the method's error confirmed against an artefact of known shape | yes |

Code that presents geometry as the real outline requires an `AuthoritativeProfile`, which only `authoritative(_:)` produces, and only for `measured` or better. Every command and export reports the status beside the geometry. No code path falls back to the rectangle macOS reports.

## Instrument verification

`instrumentVerification` records what checked the measuring instrument itself:

- `none`: nothing outside the session. The observer method's only check is the observer's own calibration against on-screen shapes of known geometry (V0 and M0). Such a profile states "Instrument verification: none (observer method)".
- `artefact`: the method's error was confirmed against a physical artefact of known shape.

`alignment` records how the line of sight was held square to the glass: `reflection` (the open eye's reflection centred in a ring at the region measured, before each block), `fixed` (a head position fixed and measured), or `none`.

## Observer method

An observer measures the cut-out on the panel itself, with two tasks at each sample point:

- **Vernier (V).** A rendered boundary, beyond the cut-out and in line with the hardware edge, moves in 1/16 px steps; the observer says whether it lies outward or inward of the edge. Used on the straight sides and the bottom.
- **Occlusion matching (M).** A 1 × 3 px bar straddles the contour estimate, partly hidden by the housing, beside an unhidden reference bar at a linear level the procedure varies; the observer says which looks brighter. At the match, the reference level is the bar's visible fraction, which gives the edge's offset along the normal. Used everywhere, and primary on the corners and shoulders.

Each point's trials are fitted by a cumulative Gaussian with a lapse rate, by maximum likelihood, and its 95% interval comes from a seeded bootstrap, so reduction is deterministic. The same tasks against a virtual housing of known shape (V0 and M0) measure the observer's bias, which is subtracted and recorded in the profile's `observer` record with the width and centre. Width is reported apart from position: a sideways head offset moves both sides the same way, so it cancels in the width but not in the centre.

## Error figures

- `contourMax95Straight` and `contourMax95Corner`: the 95th percentile, over contour vertices on straight segments and on corners respectively, of 1.96 times the vertex's sigma. A vertex is on a corner when the start contour turns faster there than a 200 px radius would.
- `coverageRMS`: the RMS standard error of the measured coverage values.
- A vertex's `sigma` combines the spread of its position across photos (standard error), the spread across the parallel lines measured at it, and the homography's reprojection RMS.

These figures describe the session's own repeatability. A profile never claims better than the error its method achieved on an artefact of known shape.

## Canonical form and digest

Profiles are stored in a canonical JSON form, so the same profile always has the same bytes:

- Object keys are sorted by their UTF-8 bytes.
- Integers are written as integers. Every other number is written with exactly three decimal places (0.001 px resolution), rounding half away from zero, with negative zero written as `0.000`.
- Strings escape only `"`, `\`, and control characters (as `\b`, `\f`, `\n`, `\r`, `\t`, or `\u00XX`).
- Files are pretty-printed: two-space indentation, one key per line, and any array or object holding only scalars on one line.

`digest` is `sha256:` followed by the SHA-256 of the compact form (no whitespace) of the profile without its `digest` field. `atlas/vectors/` holds cases for checking another implementation.

## Derived geometry

Derived geometry is a pure function of a profile and never changes it. Each result carries a derivation record: the profile's id and digest, the operation and its version, the parameters, and the library version.

| Operation | Result |
| --- | --- |
| `coverage-raster/1` | Exact area coverage of every framebuffer pixel the contour touches, for one display mode |
| `row-spans/1` | Per panel row, the covered span's mean left and right edges and the fraction of the row's height covered |
| `svg-path/1` | The contour as SVG path data in panel pixels at 0.001 px |

The 8-bit alpha form of a raster rounds each value to the nearest 1/255, an error of at most 0.5/255, which the API reports with it.
