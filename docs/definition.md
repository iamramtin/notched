# Definition

For anyone who writes, reviews, or implements the profile format: the reference for what a profile measures, its coordinates, and its error figures. A Notched profile describes a display cut-out as **orthographic occlusion in panel pixels**: the set of points on the panel's pixel plane that the cut-out hides when viewed straight on, perpendicular to the panel. Schema 0.3 names this definition `orthographic-occlusion/1`. Schema 0.2 profiles stay valid; 0.3 adds the `hand-fit` method and a vertex `sigma` that may be null; 0.4 adds `cutout` and `panel`; 0.5 adds `corners`. Profiles that need none of them stay in schema 0.3, which is the schema the tools write by default, and still validate with the digest they were sealed with. A profile that uses `cutout` or `panel` is written in schema 0.4, and one that uses `corners` in schema 0.5.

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

In a mode whose framebuffer is not the panel's size, macOS resamples the framebuffer onto the panel. A framebuffer pixel's coverage is then the share of its area, mapped onto the panel, that the contour covers. Where the profile lists measured coverage, the listed panel pixel's difference from the contour's exact area is spread evenly over that pixel.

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
| `reported` | Only what macOS reports: a rectangle, never the real outline. Found in a 0.2 or 0.3 profile; new reported data is written as a record | no |
| `seed` | A starting point: a probe on the panel, an imported mask, a hand fit, or a shape not measured by a reduction method | no |
| `measured` | One session reduced by a reduction method (observer vernier and matching, edge integration, or photometry), with its error figures and evidence digest | yes |
| `corroborated` | Two independent sessions or methods that agree within their errors. By camera methods: sessions on two or more dates, or both camera methods. By the observer method: both tasks, on two or more days, agreeing on the straight edges, by an observer whose calibration allows it | yes |
| `validated` | Corroborated, with the method's error confirmed against an artefact of known shape: `instrumentVerification` is `artefact` | yes |

`notched validate` checks these markers: dates, methods, and the observer's calibration. Agreement between sessions is checked by the reduction that sets the status, not by `validate`.

A status above `seed` needs a measurement by a camera method (`edge-integration`, `photometry`) or an observer method (`observer-vernier`, `observer-matching`), and a sigma at every contour vertex. A status above `seed` by an observer method also needs a panel whose subpixel layout, `rgb-stripe` or `bgr-stripe`, a photo verified (`observer-layout-unverified`; see [`measuring.md`](measuring.md#subpixel-layout)). A `hand-fit` measurement, a shape set by eye against the housing, never reaches `measured`.

Code that presents geometry as the real outline requires an `AuthoritativeProfile`, which only `authoritative(_:)` produces, and only for `measured` or better. Every command and export reports the status beside the geometry. No profile is made from the rectangle macOS reports. Without a profile measured or better (or an allowed seed), `Notch` falls back to that rectangle as reported geometry: its `source` is `reportedGeometry`, its `status` is `reported`, and `contour()` refuses it.

## Reported geometry

Reported geometry is what macOS says about a display, in one mode, on one OS build. It is a second data product beside the profile, and the two never share a type: a record is `ReportedGeometry`, a profile is `Profile`, and neither converts to the other. A record never raises a profile's status, and a profile never needs one. The two meet only through the panel key: a record and a profile with equal keys are for the same panel.

`notched report` writes a record of the built-in display; `notched compare` sets a profile's bounding box against a record's rectangle per edge, as figures and never as a verdict. A record is a JSON document, schema [`schema/reported-geometry.schema.json`](../schema/reported-geometry.schema.json), `reported-geometry/1`. Every object is closed, every key is required, and no field holds free text: every string has a fixed pattern or value.

| Field | Meaning, unit | Source |
| --- | --- | --- |
| `schema` | `reported-geometry/1` | |
| `id` | `reported-MODEL-PANELWxPANELH-BUILD-PIXELWxPIXELH-POINTWxPOINTH` and `-HZhz` when the refresh rate is known; numbers in their shortest form, such as `736.5` | derived from the fields below |
| `key` | model identifier, panel size in pixels, display vendor and product: the profile key | the same reader as a profile's |
| `os` | `version`, patch left out when 0, and `build` | `ProcessInfo`, `kern.osversion` |
| `mode` | framebuffer `framebufferWidth`, `framebufferHeight` (the names of the `mode` in `identify --json`); `pointWidth`, `pointHeight` in points; `backingScale`; `native` (framebuffer equals the panel); `refreshRate` in Hz, null when macOS reports 0 | `CGDisplayMode`, `NSScreen.backingScaleFactor` |
| `frame` | the screen's size, points | `NSScreen.frame` |
| `visibleFrame` | rectangle, points | `NSScreen.visibleFrame`; it follows the Dock and menu bar settings, so two setups of one Mac can differ |
| `safeAreaInsets` | `top`, `left`, `bottom`, `right`, points | `NSScreen.safeAreaInsets` |
| `auxiliaryTopLeftArea`, `auxiliaryTopRightArea` | rectangles, points; null on a display that reports no notch | `NSScreen.auxiliaryTopLeftArea`, `auxiliaryTopRightArea` |
| `cutoutRectangle` | the notch rectangle the frame, the top inset, and the areas imply, in panel pixels, cut to the panel; null when macOS reports none; the derivation is below | derived |
| `libraryVersion` | `Notched.version` when the record was made | |
| `digest` | `sha256:` and 64 hex digits | below |

Points have their origin at the display's top-left and y down, whatever the display's place among others, so two identical setups give identical records. Panel pixels have their origin at the panel's top-left, y down. Every length is kept at 0.001.

The digest is the SHA-256 of the compact canonical JSON of the record without `digest`, as for a profile; `id` is part of the content. A file is the canonical pretty form with a final newline, and re-encoding a valid record gives its bytes exactly. A record holds no capture date: the same Mac, mode, OS build, and library version give the same bytes.

`notched validate` accepts a record and checks the schema, then these rules, each named in its output:

| Problem | Meaning |
| --- | --- |
| `areas-unpaired` | one auxiliary area is null and the other is not |
| `native-mismatch` | `mode.native` disagrees with the framebuffer and the key's panel size |
| `id-mismatch` | `id` is not the id the fields give |
| `rectangle-mismatch` | `cutoutRectangle` is not the rectangle the frame, insets, and areas give, to 0.001 px |
| `digest-mismatch` | the digest does not match the content |

`cutoutRectangle` derives from the other fields in two steps. In points, from the display's top-left, the notch starts at x = the `auxiliaryTopLeftArea` width, y = 0, with width = the `frame` width minus the widths of both areas and height = `safeAreaInsets.top`; there is no notch (`cutoutRectangle` is null) when either area is null, the top inset is not above 0, or the width is not above 0. In panel pixels, x and width are scaled by `panelWidth` over `mode.pointWidth`, y and height by `panelHeight` over `mode.pointHeight`, each edge is cut to the panel, and every edge and size is rounded to 0.001. For the synthetic native record, areas 664 pt wide on each side, a 32 pt top inset, and a 1512 × 982 pt frame on a 3024 × 1964 px panel give 184 × 32 pt at (664, 0), which is 368 × 64 px at (1328, 0). A record whose mode, frame, areas, or insets changed needs this rectangle recomputed, or `notched validate` reports `rectangle-mismatch`.

A record holds no serial number, host name, user name, home or other path, machine identifier, or date. A command that makes one reads the display's mode and properties and never changes the mode. A record of this Mac is made by running `notched report`.

## Hand fit

Schema 0.3's `hand-fit` method records a shape set by eye against the housing, with no camera and no reduction:

- `status` is `seed` and `scope` is `device`.
- Every vertex `sigma` is null, meaning not measured.
- `error`, `parallax`, `evidenceDigest`, and `observer` are null; `alignment` and `instrumentVerification` are `none`.
- The one measurement names the tool version, the date, and the contributor's handle.

A schema 0.2 profile has no `hand-fit` method and no null `sigma`.

## Cut-out kind

Schema 0.4's optional `cutout` says what the contour outlines and how it meets the panel:

| `kind` | `attachment` | Meaning |
| --- | --- | --- |
| `notch` | `top-edge` or `interior` | An opening with a flat lower edge and shoulders |
| `hole` | `top-edge` or `interior` | A closed rounded opening, such as a circle or a stadium |
| `none` | absent | No opening: the display has no cut-out. The schema accepts it and `notched validate` refuses it (`cutout-none-refused`) |

A profile without `cutout` is a notch attached to the top edge, as every profile before schema 0.4 is. The absence is never filled in when writing: such a profile stays byte for byte as it was, and its digest does not change.

A profile is physical geometry, so a profile of kind `none` is refused: `notched validate` reports `cutout-none-refused`, and the loaders, `notched show`, `get_profile`, and every tool that reads a profile file refuse it as invalid. That a model has no cut-out is stated by the catalogue's `expectedCutout` with a source, or by a record whose auxiliary areas are null. The refusal vector [`vectors/schema-0.4/profile-synthetic-none.json`](../vectors/schema-0.4/profile-synthetic-none.json) is a well-formed none profile (no `contour` key, no `coverage`, status `reported`, only `reported` measurements, `observer` and `parallax` null), so the refusal is its only problem. Where a none profile is decoded without being loaded, coverage, row spans, SVG paths, designs, and shape validation refuse it with a `profile` error.

A notch or hole has a contour, and the contour agrees with `attachment` when `cutout` is present: `top-edge` has a vertex on the panel's top edge (y = 0), and `interior` has every vertex strictly inside the panel's border.

The kind names the shape of the opening and the attachment says where it lies; the two are independent. The kind describes physical geometry. It is separate from the rectangle macOS reports for a display, which stays in `fingerprint.reportedNotch`.

## Panel

Schema 0.4's optional `panel` states how the panel is built:

- `technology`: `lcd`, `mini-led-lcd`, or `oled`.
- `subpixelLayout`, optional: `name`, a lowercase name such as `rgb-stripe`, and `verification`.
  - `none`: the layout is stated and not checked, and there is no `photoDigest`.
  - `photo`: the layout was checked against a photo of the panel, and `photoDigest` is the photo's SHA-256 (`sha256:` and 64 hex digits). The photo stays outside the repository.

`subpixelLayout` here is a statement in the profile. It is separate from the stripe model the observer method uses to plan its measurements.

## Corners

Schema 0.5's optional `corners` states the panel's four outer corners, in panel pixels (origin at the top-left, y down), as an object with exactly the keys `topLeft`, `topRight`, `bottomRight`, and `bottomLeft`. Each corner is one of:

- `{"measured": false}`: not measured. Nothing is guessed: no outline, no figure.
- `{"measured": true, "outline": [...], "method": ..., "status": ..., "error": {"max95": ...}}`: measured.
  - `outline` is an open polyline of vertices `{x, y, sigma}` (`sigma` null where not measured, as in a hand fit) with at least two vertices, running along the corner's arc from the panel's one edge to the other. Consecutive vertices are at most 0.25 px apart, as in the contour. It is not closed: the last vertex is not joined to the first.
  - `method` is a measurement method, the same names as `measurements[].method`.
  - `status` is a profile status, the corner's own: it does not change the profile's `status`, and the profile's `status` does not cap it.
  - `error.max95` is the 95th-percentile outline error along the normal, px; null where not measured.

A corner follows the cut-out's rules. A hand-fit corner is at most `seed`: a status above `seed` needs a camera or observer method (`corner-status-exceeds-method`, the same caps as the contour's, so `reported`, `row-mask`, and `probe` also stay at `seed`). A measured corner without `method` is refused by name (`corner-method-missing`); the schema leaves `method` optional so that this rule, and not an anonymous schema violation, is the refusal. A measured corner's outline lies on its own corner of the panel (`corner-outline-bounds`): every vertex inside the corner's quadrant (x and y each within the half of the panel the corner is in, so inside the panel), and its two end vertices on the two panel edges that meet at the corner, one on each. Each test allows 0.5 px.

A profile without `corners` is written as before: the absence is never filled in, and its digest does not change. `corners` is part of the digest when present. The vectors [`vectors/schema-0.5/profile-synthetic-corners.json`](../vectors/schema-0.5/profile-synthetic-corners.json) (one hand-fit corner at `seed`, one not measured, two measured) and the refusal vectors [`vectors/schema-0.5/profile-synthetic-corner-no-method.json`](../vectors/schema-0.5/profile-synthetic-corner-no-method.json) and [`vectors/schema-0.5/profile-synthetic-corner-outside.json`](../vectors/schema-0.5/profile-synthetic-corner-outside.json) (the bottom-right outline moved 10 px off the panel) show both.

## Visual check

A visual check is a record of what one person saw when a profile's outline was drawn over the real display: per segment, whether the drawn edge fits the housing. It is an opinion about a profile and never a measurement: it names the profile by `profileId` and `profileDigest`, never changes the profile, and never raises its `status`. Like a reported-geometry record, it shares no type with `Profile`: the library reads a profile's id, digest, and key to make a record and returns no profile. A record is a JSON document, schema [`schema/visual-check.schema.json`](../schema/visual-check.schema.json), `visual-check-1`, in canonical form with its own `digest` (the SHA-256 of the compact canonical form without the `digest` field).

| Field | Meaning |
| --- | --- |
| `schema` | `visual-check-1` |
| `profileId`, `profileDigest` | the profile that was drawn, by id and by the digest of its exact content |
| `display` | the profile key: model identifier, panel size in pixels, display vendor and product |
| `mode` | `framebufferWidth`, `framebufferHeight`, `native` (the framebuffer is the panel's size), and `scale` (framebuffer pixels per point) |
| `osBuild` | `kern.osversion`, such as `25B78` |
| `handle` | a pseudonymous handle, the pattern of a measurement's contributor |
| `date` | `YYYY-MM-DD` |
| `style` | `crisp`, a hairline edge to judge by, or `glow`, a soft edge that is not for judging |
| `segments` | a list of `{segment, result}` and, for a segment that does not fit, an optional `misfit` |

- `segment` is one of `top-edge`, `shoulder-left`, `shoulder-right`, `cutout-side-left`, `cutout-side-right`, `cutout-bottom`, `cutout-ring` (the ring round a hole), `corner-top-left`, `corner-top-right`, `corner-bottom-right`, `corner-bottom-left`.
- `result` is `fits`, `does-not-fit`, or `not-checked`.
- `misfit` is `gap` (unlit visible pixels between the line and the housing), `hidden` (the line is missing or under the housing), `doubled` (two separate lines with a dark row between them: the profile's edge doubles back, or runs 2 px or more from the housing in two places; a brightness split across two neighbouring rows at a fractional edge is normal and is a fit), or `step`, and only a segment whose `result` is `does-not-fit` has one; the schema refuses it elsewhere.

A `glow` record is labelled not for judging: every segment is `not-checked`, and a glow record that marks any segment is refused (`glow-not-for-judging`). A segment is listed at most once (`segment-duplicate`). Against a profile, a record is also refused for a segment the profile cannot have (`segment-not-in-profile`), by the profile's cut-out kind: the top edge and the four corners belong to every profile; `shoulder-left`, `shoulder-right`, `cutout-side-left`, `cutout-side-right`, and `cutout-bottom` only to a notch; `cutout-ring` only to a hole. A record kept for a profile is named `<profile-id>.<date>.<handle>.check.json` and lives in `Application Support/Notched/checks`, beside `seeds`. A record is never written over an earlier one: when that name is in use, the number `2`, then `3`, and so on, goes before `.check.json` (`<profile-id>.<date>.<handle>.2.check.json`). The vectors are in [`vectors/visual-check-1/`](../vectors/visual-check-1).

## Edge line

The edge line is the picture a visual check draws: a line one panel pixel wide on the last visible pixels of the display, so a person can look at the real display and judge whether the profile's outline is where the picture stops. `NotchFitCore` renders it as a pure function of a profile, the same bytes on every platform; the app only colours and marks the result.

- **Visible region.** The panel rectangle, less the outside of each corner, less the cut-out. A corner's outside is the part beyond its measured `outline`; a corner that is not measured is a square corner, nothing guessed, and the result flags it `unmeasured` so an app can draw it differently and say so. The cut-out is the contour: a notch or hole on the top edge is cut out of the top edge, a hole in the interior is a hole in the region. Cut-out kind `none` has no cut-out.
- **Line.** The coverage of the region minus the coverage of the region eroded by 1 px, both by exact area (the rasteriser of the derived artefacts), so the line is exactly the band 1 px wide inside the region's boundary. A pixel the band covers in part gets that share of 255 as its alpha. The erosion is the boundary moved 1 px inwards: straight sides, corner arcs and the cut-out's contour offset as polygons, with an arc where the offset edges part.
- **Listed coverage.** Where the profile lists measured `coverage` for a pixel, the listed value replaces the contour's derived coverage of the cut-out at that pixel, in the region's coverage, and the change it makes (the edge lies further in or out than the contour says) is applied to the eroded region at the pixel one step inwards, along the steeper rise of the contour's visibility. The line across the edge then still sums to one pixel at a listed pixel.
- **Native only.** The image is the panel's own pixel grid. A scaled mode is resampled by macOS, and no model of that resampling covers the panel edge and corners, so the edge line is judged only at the panel's own size; `edgeLineModeProblem` names the mode it refuses.
- **Segments.** The outline is returned with its named stretches, the names of a visual-check record's `segment` (the stretches the record has no name for, the panel's left, right and bottom edges, have none; a hole's ring is `cutout-ring`). A cut-out in the top edge leaves `top-edge` in two stretches. The cut-out's rounded lower corners belong to `cutout-bottom`.
- **Styles.** `crisp` is for judging. `glow` is the crisp line widened with a soft falloff 4 px either side, to find the outline, and is never for judging: its result carries `forJudging` false, as a `glow` record marks no segment.

The test vectors are in [`vectors/edge-line-1`](../vectors/README.md).

## Model catalogue

The model catalogue lists Mac models with what cited sources say about each. It is documentary: nothing that composites, selects, designs, or fits an outline reads it, and a profile's cut-out kind never comes from it. A test scans the sources to keep it that way.

The inclusion rule: a model is listed when a cited source gives its identifier. A listed model is not necessarily notched, and a notched model is not necessarily listed. `MacBookAir10,1` is listed with its expected kind `not sourced`, and the 14-inch and 16-inch MacBook Pro models of 2021 to 2024 are not catalogued.

The file is [`Sources/NotchedProfiles/Catalogue/models.json`](../Sources/NotchedProfiles/Catalogue/models.json), schema `model-catalogue/1` ([`schema/model-catalogue.schema.json`](../schema/model-catalogue.schema.json)). It ships with the published profiles, as `BundledCatalogue`, and is released under CC0-1.0. `notched validate` accepts it.

| Field | Meaning |
| --- | --- |
| `sources[].id` | A lowercase id, such as `apple-support-108052`, that models cite |
| `sources[].publisher`, `title` | Who published the source and what it is called |
| `sources[].dated` | Optional: when the source was published, as the source gives it: free text; absent when the page prints no date |
| `sources[].read` | The day the source was read, `YYYY-MM-DD` |
| `sources[].supports` | What the source is cited for |
| `sources[].url` | The source's address (`https://`); every source has one |
| `sources[].reference`, `quote` | Optional: where in the source, and the words that carry the cited value, verbatim |
| `models[].modelIdentifier` | The identifier macOS reports, such as `Mac17,11`; each appears once |
| `models[].name` | A short label for the model; `modelIdentifier` is the key |
| `models[].identifierSources` | The sources that give the identifier |
| `models[].panel` | Optional: native resolution `width` and `height` in pixels, and the `sources` that give it |
| `models[].expectedCutout` | Optional: `kind` (`notch`, `hole`, or `none`) and the `sources` that state it |

A model `name` and the text of a source (`publisher`, `title`, `dated`, `supports`, `reference`, `quote`) are one line each: the schema refuses a line break in them. Row names are short labels, not the wording of a cited source, so styles differ between rows; only the first row, `MacBook Air (M1, 2020)`, is the form of the Apple Support page title it cites.

A `quote` is a run of the page's text as served, copied byte for byte; a source has none when no single run carries its values (the two Apple identification pages, whose identifier sits in a bold label, and the two MacRumors and Macworld guides, whose resolutions sit in separate table cells). A value stays in the catalogue only while a cited source states it: the `hole` kind of the four PROLED models rests on one review, and the panel of the two 16-inch PROLED models on one review.

A value without a cited source is absent, never null and never guessed: a model whose panel no source gives has no `panel` key, and the coverage table shows `not sourced`. The `sources` array is sorted by byte order of `id` and every list of source ids is sorted by byte order with each id once (`notched validate` names `sources-unsorted` otherwise); every id is defined in `sources`, and every source is cited. The file is in canonical form, so its digest is the SHA-256 of its bytes. The form is the one under [Canonical form and digest](#canonical-form-and-digest): keys sorted by their UTF-8 bytes, two-space indentation, one key per line, one final newline, and an array or object that holds only scalars on one line, with `, ` between items and `: ` after a key (`["a", "b"]`, and each entry of `sources`). In an array of objects, such as `sources` and `models`, each item starts on its own line; an item that holds only scalars, as each entry of `sources` does, stays on one line. Output from `json.dumps(indent=2, sort_keys=True)` differs, and `notched validate` reports `not-canonical`. The published catalogue lists 21 model identifiers.

`notched validate FILE` prints `FILE: valid catalogue, 40 models` for the published catalogue, or `FILE: invalid catalogue` and one indented line per problem. `notched validate` reports these named problems, each as `name: sentence`, besides the schema's:

| Name | When |
| --- | --- |
| `duplicate-source` | a source id is defined twice |
| `duplicate-identifier` | a model identifier is listed twice |
| `unknown-source` | a model cites an id that `sources` does not define |
| `unused-source` | a source is cited by no model |
| `sources-unsorted` | a list of source ids is not sorted, or repeats an id |
| `not-canonical` | the file's bytes differ from the canonical form |

### Coverage

`notched models` prints one row per catalogue model: the catalogue's panel and expected kind, the records held, and the best profile. [`docs/coverage.md`](coverage.md) is its Markdown output; a test fails when the two differ.

```text
notched models (--markdown | --json) [--catalogue FILE] [--profiles DIR]... [--records DIR]...
```

Exactly one of `--markdown` and `--json` is needed. `--profiles` and `--records` each name one folder; repeat the flag for more (`--profiles A --profiles B`; `--profiles A B` makes `B` a stray argument, a usage error). The command takes no profile. The catalogue is the published one unless `--catalogue` names a file.

- A profile or record belongs to the row with its model identifier, when the row has no `panel` or the panel is the profile's or record's panel size. Others are listed apart, under `not in the catalogue` or `panel differs from the catalogue`; they are never counted in a row.
- Best profile is the most trusted profile of the row, with its status, scope, and its own cut-out kind. A profile without a `cutout` block reads as a notch, whatever the catalogue expects.
- Records are counted by distinct record ids, distinct `os.build` values, and distinct `mode` objects. A record holds no device identity, so devices are never counted, and two files of one record count once in a row.
- What is read: the published profiles, every valid `.json` profile in each `--profiles` folder, and every valid `.json` record in each `--records` folder. Other files, such as a `README.md`, are ignored, and an empty folder is accepted. A profile file with the same digest as a published profile replaces it, so the two count once; identical files in the folders each count. `inputs.profiles` (and "Profiles read" in the Markdown) is the number of profiles read; `inputs.records` ("Records read") is the number of record files read, so two files of one record add 2 there and 1 to the row's `records`.
- A `.json` file in a `--profiles` or `--records` folder that is not valid is an error, so the table never drops a file silently. The error names the first such file only.
- Without a catalogue file, `models` uses the published catalogue, which is compiled into the program, so a `notched` copied alone still has it (the resource bundle `Notched_NotchedProfiles.bundle` holds the same file). `validate` needs no bundle.

#### Markdown

The table's columns are the model, identifier, catalogue panel as `W × H` (U+00D7), expected kind, the three record counts, best profile with its status, scope, profile kind, and sources. `not sourced` stands for an absent panel or expected kind. A source is a number in brackets: the 1-based position of the source in the `## Sources` list at the end, which follows the catalogue's `sources` order (sorted by id).

#### JSON

`--json` prints one canonical compact JSON document. It is not a profile, a record, or a catalogue, and no schema file describes it.

| Key | Meaning |
| --- | --- |
| `ok` | `true` |
| `catalogue` | `digest` (`sha256:` and the SHA-256 of the catalogue file's bytes), `models` (how many), and `sources` (each source as in the catalogue file) |
| `inputs` | `profiles` and `records`: how many were read, as above |
| `models` | One entry per catalogue model, in catalogue order |
| `uncatalogued` | Profiles and records that match no row, sorted by `modelIdentifier`, then `panelWidth`, then `panelHeight`; `[]` when none |
| `note` | A sentence saying the expected kind and panel are documentary and that records count OS builds and modes, never devices |

An entry of `models`:

| Field | Meaning |
| --- | --- |
| `modelIdentifier`, `name`, `identifierSources` | As in the catalogue |
| `panel` | `width`, `height`, and `sources`, as in the catalogue; `null` when the catalogue has none |
| `expectedCutout` | `kind` and `sources`; `null` when the catalogue has none |
| `records` | `records`, `osBuilds`, and `modes`: distinct record ids, `os.build` values, and `mode` objects among the records of the row; 0 for none |
| `profile` | The best profile, or `null` when the row has none |

`null` appears only in this output. The catalogue file has no key for an absent value; `identifierSources` is the one list every entry has.

The best profile holds `id`, `digest`, `status`, `authoritative` (`true` for `measured` or better), `scope`, `kind` (the profile's own cut-out kind), and `count`, the number of profiles the row holds, of which `id` is the most trusted.

An entry of `uncatalogued` holds `modelIdentifier`, `panelWidth`, `panelHeight`, `reason` (`not in the catalogue` or `panel differs from the catalogue`), `records` (as above), and `profile` (as above, or `null`).

#### Errors

A failure exits 1 for `file` (an unreadable or invalid catalogue, record, or folder, including a missing folder, a file where a folder is named, and a bad record) and `profile` (an invalid profile in a `--profiles` folder), and 2 for `usage` (neither or both formats, an argument, an unknown option, a missing value). With `--json`, the error is the JSON document `{"ok": false, "error": CODE, "message": TEXT}` on standard output. Without `--json`, that is, with `--markdown` or with neither flag, the error is `notched: ` followed by the message on standard error and standard output is empty; the exit status is the same. A refusal by the argument parser, such as an unknown option or an option without its value, prints the message `Error: ...` and then the parser's usage lines (`Usage: notched models ...` and `See 'notched models --help' for more information.`), and with `--json` those lines are the `message`. A missing value adds the option's `Help:` line. An invalid `--catalogue` prints `notched: FILE is not a valid model-catalogue/1 catalogue:` and then one indented line per problem. Every other failure is one line.

## Problems the schema cannot express

The schema also requires a `contour` unless the cutout kind is `none`, allows `cutout` and `panel` only in schema 0.4 or 0.5, and `corners` only in schema 0.5. A document that breaks one of these fails the schema, and `notched validate` then lists the named problem below, when the document still decodes, ahead of the schema violation.

Besides the schema, `notched validate` reports these named problems, each as `name: sentence`:

| Name | When |
| --- | --- |
| `cutout-needs-schema-0.4` | `cutout` in a profile of schema 0.2 or 0.3 |
| `panel-needs-schema-0.4` | `panel` in a profile of schema 0.2 or 0.3 |
| `corners-need-schema-0.5` | `corners` in a profile of schema 0.2, 0.3, or 0.4 |
| `corner-method-missing` | a measured corner without `method` |
| `corner-status-exceeds-method` | a measured corner with a status above `seed` by a method that is not a camera or observer method, such as `hand-fit` |
| `corner-outline-spacing` | a corner outline with consecutive vertices more than 0.25 px apart |
| `corner-outline-bounds` | a corner outline with a vertex outside its corner's quadrant of the panel, or whose two ends are not on the two panel edges meeting at the corner, each within 0.5 px |
| `cutout-none-refused` | kind `none`, whatever else the profile states |
| `cutout-none-has-contour` | kind `none` with a contour or coverage |
| `cutout-none-not-reported` | kind `none` with a status other than `reported` |
| `cutout-none-evidence` | kind `none` without measurements, with a method other than `reported`, or with `observer` or `parallax` set |
| `contour-missing` | kind `notch` or `hole`, or no `cutout`, and no contour |
| `cutout-attachment-mismatch` | the contour does not meet the panel as `attachment` says |
| `corroborated-camera-independence` | status `corroborated` or above without observer methods, with fewer than two camera methods and fewer than two dates |
| `observer-layout-unverified` | status above `seed` by an observer method without a `panel` `subpixelLayout` named `rgb-stripe` or `bgr-stripe` whose `verification` is `photo` |
| `validated-needs-artefact` | status `validated` without `instrumentVerification` `artefact` |

A visual-check record has its own named problems, reported by `validateVisualCheck`:

| Name | When |
| --- | --- |
| `glow-not-for-judging` | `style` `glow` with any segment whose `result` is not `not-checked` |
| `digest-mismatch` | the digest does not match the canonical serialisation |

## Shapes each tool handles

A notch is the cut-out of kind `notch`, attached to the top edge. A hole is a closed contour inside the panel, `cutout` kind `hole` with attachment `interior`. A cut-out of kind `none` is refused by validation, so no tool below derives from one.

| Tool | Notch on the top edge | Hole |
| --- | --- | --- |
| `validate`, `show`, `export` (coverage, svg-path), `coverageRaster`, `svgPath` | yes | yes |
| `export --format rows`, `rowSpans` | yes | when each row is one run |
| `design` offsets and rings | yes | yes |
| `design` free rectangles | yes: left, right, and below | yes: above, beside, and below, each `clearance` px away |
| `design --fit` | yes, one corner radius and one shoulder radius for both sides | yes: a circle and a stadium, and Bézier curves; the notch models refuse it |
| NotchFit | yes, sides mirrored about the panel's centre or set apart | yes, a circle or a stadium; not checked on real hardware |
| Notched Measure probe | yes | no: the probe works row by row from the top edge |
| Notched Measure sample plan, `reduce` (observer) | yes; not assumed mirrored, symmetry is only reported | yes: matching round the whole contour, vernier on straight edges along a panel axis; tested on simulated sessions only, not on a display with a hole |
| `validate-shape` | yes | yes |
| `transform` | points only | points only |

A hole measured by the observer method reaches `measured` at most when it has no straight edge along a panel axis (a circle has none): `task-agreement` needs a vernier point and its matching twin, which only such an edge has, so the profile is never `corroborated`. A stadium's straight edges along an axis carry both tasks, so `task-agreement` is tested on them; two simulated stadium sessions on two dates pass it and reduce to `measured`. In these seeded sessions the first session's fatigue check fails (a block's lapse rate of 0.106 against a limit of 0.1); the figure belongs to these sessions, not to stadiums in general. No simulated pair has reached `corroborated`.

## Instrument verification

`instrumentVerification` records what checked the measuring instrument itself:

- `none`: nothing outside the session. The observer method's only check is the observer's own calibration against on-screen shapes of known geometry (V0 and M0). Such a profile states "Instrument verification: none (observer method)".
- `artefact`: the method's error was confirmed against a physical artefact of known shape.

`alignment` records how the line of sight was held square to the glass: `reflection` (the open eye's reflection centred in a ring at the region measured, before each block), `fixed` (a head position fixed and measured), or `none`.

## Observer method

An observer measures the cut-out on the panel itself, with two tasks at each sample point:

- **Vernier (V).** A rendered boundary, beyond the cut-out and in line with the hardware edge, moves in 1/16 px steps; the observer says whether it lies outward or inward of the edge. Vernier spread grows with the gap between the two windows, so it is used where the gap is short: on the sides, and on the bottom only within 40 px of each corner.
- **Occlusion matching (M).** A 1 × 3 px bar straddles the contour estimate, partly hidden by the housing, beside an unhidden reference bar at a linear level the procedure varies; the observer says which looks brighter. At the match, the reference level is the bar's visible share of light, which gives the edge's offset along the normal. Used everywhere, and primary on the bottom's middle, the corners, and the shoulders.

The observer judges light, and each pixel's light comes from three vertical stripes, red, green, and blue, inside a black matrix. An edge hides the luminance-weighted share of the stripes' lit apertures behind it, not the share of the pixel's area: one third of the way into a pixel from the left, it hides the red stripe, about 23% of the light. Reduction turns each judgement into an edge position through the stripe layout the session header records. Sessions assume RGB stripes, Display P3 luminance weights (0.2290, 0.6917, 0.0793), and apertures 80% of each stripe's width and 90% of the pixel's height. This layout is unverified unless a panel description says a photo verified the stripe order; an observer profile without that verification stays `seed`. Where a dim stripe is being cut, a small change of light means a large change of position, so intervals there are wider.

Each point's trials are fitted by a cumulative Gaussian with a lapse rate, by maximum likelihood, and its 95% interval comes from a seeded bootstrap, so reduction is deterministic. The same tasks against a virtual housing of known shape (V0 and M0) measure the observer's bias. The virtual housing is drawn by switching subpixel channels off, its edge on a stripe boundary across the stripes or a pixel boundary along them, so it cuts the light the way the real housing does. Every vernier point has its own V0 point with the same window gap and orientation, the stripe phase cycling across them. The bias is subtracted in units of light before the conversion to position, and recorded in the profile's `observer` record with the width and centre. Width is reported apart from position: a sideways head offset moves both sides the same way, so it cancels in the width but not in the centre.

A point's 95% interval combines, in quadrature:

- the fit's bootstrap interval, scaled by 1.15, because at 35 adaptive trials the fitted value scatters 10% to 15% more than the bootstrap says (found in simulation);
- the calibration's own uncertainty;
- for matching on a curve, the straight-edge model's error, |κ| × 1.5² / 4, from the start contour's curvature κ over the bar's half-length;
- the parallax the alignment leaves: with reflection alignment, the assumed edge depth (0.5 mm) times the point's distance from its block's ring plus 5 mm, over the viewing distance (50 cm); with a fixed head position, the depth times the distance from the cut-out's centre over the viewing distance.

The light terms are converted to position through the stripe layout, so an interval can be asymmetric. A point's bound is the larger half of the interval over 1.96, so an asymmetric interval is never narrowed.

A vertex's sigma is its 95% half-width over 1.96. Between two sample points the half-width is that of the point with the larger bound, not an interpolation, so it does not narrow between a wide point and a narrow one. On vertices that lie on a corner or shoulder of the contour, by the curvature definition below, it is 5 times wider; a straight vertex beside a corner is not. The contour is a smoothing spline of the points' offsets from the start, and where the start's corner differs from the housing's by more than the stimulus range reaches, the spline cannot follow: its error there is a bias the points' intervals do not carry. The factor is a conservative stand-in for modelling that bias: the smallest half-step factor at which at least 95% of corner vertices held the true outline in the seeded sessions from a rough hand-fit start (4.5 fell below 95%). It is not derived from the physics and does not transfer to other housings by calculation; the measured coverage is in `docs/measuring.md`.

## Segments

One definition of the contour's segments serves the sample plan, the error figures, both reductions, and design geometry. A smoothing spline runs through the contour off the panel's top edge, smoothing over 6 px. Where its curvature exceeds 0.015 px⁻¹ (a radius under 67 px) the contour is curved: a corner where convex, a shoulder where concave. Elsewhere it is straight: a side where mostly vertical, the bottom where mostly horizontal and lowest. A stretch shorter than 6 px joins its longer neighbour, and a curved stretch whose net turning is under 15° counts as straight, so noise and a probe's half-pixel row steps do not make segments.

## Error figures

- `contourMax95Straight` and `contourMax95Corner`: the 95th percentile, over contour vertices on straight segments and on curved segments (corners and shoulders) respectively, of 1.96 times the vertex's sigma, by the segments above; a vertex inserted between two others counts as curved when either of them is.
- `coverageRMS`: the RMS standard error of the measured coverage values.
- A vertex's `sigma` is its 95% half-width over 1.96, so 1.96 times it is the 95% bound in every profile. A camera vertex is the median of its photos' points. Its half-width is Student's t for the degrees of freedom times the combined uncertainty: the larger of the photos' spread (standard deviation across photos over the square root of their number, times the square root of π/2 for three or more photos, the limit of a median's spread over a mean's) and the spread across the parallel lines measured at it, combined in quadrature with the homography's reprojection RMS. The photos' spread has one fewer degrees of freedom than photos; the lines' spread and the homography's are taken as exact. Welch-Satterthwaite (JCGM 100:2008, G.4.1) gives the combined degrees of freedom, rounded down, and a lone photo or lines wider than the photos give 1.96. An even number of photos takes the upper middle value as the median, so two photos give their larger point; the factor for two is 1, and t for one degree of freedom (12.706) already covers that. Observer vertices are described above.

These figures describe the session's own repeatability. They include no error found against an artefact of known shape: `instrumentVerification: none` says no such check was made, and only `validated`, which requires `artefact`, claims one.

## Canonical form and digest

Profiles are stored in a canonical JSON form, so the same profile always has the same bytes:

- Object keys are sorted by their UTF-8 bytes.
- A number's form follows its field's type in the schema, not how it was written. An `integer` field is written as an integer, so `1328.0` there becomes `1328`. A `number` field is written with exactly three decimal places (0.001 px resolution), so `1328` there becomes `1328.000`.
- Three-decimal output is the IEEE 754 binary64 product `x × 1000`, computed in binary64 and rounded half away from zero to an integer m, then written as m / 1000 with three decimal places. Negative zero is written as `0.000`. Rounding the product, not the decimal value of x, matters at ties: 1.0005 is stored as 1.000499999999999989…, but its product rounds to exactly 1000.5, so it is written `1.001`; 2.675 is stored as 2.674999999999999822…, its product rounds to exactly 2675, and it is written `2.675`.
- Outside a profile, in JSON with no schema, the text decides: a number without a fraction or exponent is an integer.
- Strings escape only `"`, `\`, and control characters (as `\b`, `\f`, `\n`, `\r`, `\t`, or `\u00XX`).
- `cutout` and `panel` are written only when the profile has them, and `photoDigest` only when `verification` is `photo`. `contour` is written for every profile except a `none` cut-out with no contour.
- Files are pretty-printed: two-space indentation, one key per line, and any array or object holding only scalars on one line.

`digest` is `sha256:` followed by the SHA-256 of the compact form (no whitespace) of the profile without its `digest` field. `vectors/` holds cases for checking another implementation.

## Derived geometry

Derived geometry is a pure function of a profile and never changes it. Each result carries a derivation record: the profile's id and digest, the operation and its version, the parameters, and the library version. Everything Notched wrote with a version before 0.3.0 says 0.0.0: a derivation record's `libraryVersion`, the measurement version in camera-reduced profiles and in seed profiles (probe and import), the trial log's `tool` field (observer-reduced profiles carry their trial log's and, when it differs, the version of the library that reduced it, so a log written before 0.3.0 gives 0.0.0 whenever it is reduced), and the MCP server's version. Nothing already written is rewritten.

| Operation | Result |
| --- | --- |
| `coverage-raster/1` | Exact area coverage of every framebuffer pixel the contour touches, for one display mode, with listed measured coverage in place of the contour's at those pixels; the derivation's `measuredPixels` counts them |
| `row-spans/1` | Per panel row, the covered span's mean left and right edges and the fraction of the row's height covered, from the contour alone |
| `svg-path/1` | The contour as SVG path data in panel pixels at 0.001 px |
| `offset-polygon/1` | The outline offset by a distance (0 when none is given), as polygon loops in panel pixels, worked on the cut-out continued 64 px above the top edge and cut to the panel. The parameters are `distance`, `extension` (64), `smoothing` (6), and `tolerance` (0.001) |
| `coverage-png/1` | The coverage raster as an 8-bit greyscale PNG the size of the framebuffer: each pixel is the coverage times 255, rounded, and 0 outside the raster's bounds. The value is data, not a colour; the file is untagged and has no text or time chunks. The parameters are `framebufferWidth` and `framebufferHeight` |

`export` records one of two operations for an outline, and its flags choose which:

- `svg-path/1`: `--format svg` as text, with no `--offset` and no `--json`. The document carries the derivation in a `<metadata>` element, writes `viewBox`, `width`, and `height` as whole numbers, and its path is the contour's own points, including points along the straight edges. For the synthetic seed the path starts `M 1328.000 0.000 L 1328.250 0.000`.
- `offset-polygon/1`: every other outline output. That is `--format svg` with `--offset` (`--offset 0` too) or with `--json`, `--format svg-path` as text or with `--json` (the text is the path data alone), `--format points`, and the MCP `export_path` for all three formats. The offset method runs even at distance 0, so the path is not the contour's own points: for the synthetic seed it starts `M 1696.000 0.000 L 1696.000 0.250`. An SVG document from this operation has no `<metadata>`, and its `viewBox`, `width`, and `height` have three decimals.

`svg-path/1` is therefore reached only through the text form of `--format svg`, and the `svgPathSHA256` of the [test vectors](../vectors/README.md#digests-in-the-expected-files) and the `<id>.svg` of the release assets are that form.

The synthetic seed's coverage, cropped to 400 × 96 px round its notch, shows covered pixels white, uncovered pixels black, and the partly covered pixels of the edge in grey:

![The synthetic seed's coverage round its notch: white where the notch covers the panel, black where it does not, and grey for edge pixels it covers in part](images/coverage-seed.png)

The 8-bit alpha form of a raster rounds each value to the nearest 1/255, an error of at most 0.5/255, which the API reports with it.

A display mode for `coverage` or `coverage-png` (`export --mode`, the MCP `display_mode`) may be at most 16384 px on a side; a larger one is a `usage` error naming the limit, before any pixel is allocated. `--offset` belongs to `svg`, `svg-path`, and `points`: with `coverage`, `coverage-png`, or `rows` it is a `usage` error.

### Traced shapes

`validate-shape --image` compares a picture of a drawn shape with a profile's outline. It is not derived from a profile; this is how the picture becomes a shape.

- **Colour.** The picture is read through ImageIO on macOS and converted to 8-bit sRGB, alpha not premultiplied. A picture already in 8-bit sRGB or untagged is read byte for byte at every alpha, colour kept under alpha 0; any other picture converts its straight colour, so low alpha loses no more than an opaque pixel does. The ink given as hex is sRGB. A picture that declares no colour space is untagged and is taken as sRGB: its values are unchanged because they are already read as sRGB. Colours outside sRGB's gamut are clipped. The result's `traced.sourceColorSpace` is the file's colour space name, the name of its embedded profile when the colour space has no name, or `untagged`; `traced.convertedToSRGB` is `true` for every picture, and `traced.assumedSRGB` is `true` only for an untagged one. Untagged is detected for a PNG, by its colour chunks (sRGB, gAMA, cHRM; a palette PNG is judged by the same chunks, and its colour space is its palette's), and for a container that carries no profile, such as TIFF. A greyscale picture that declares no colour space is untagged too, and its levels are taken as sRGB grey (the same value for red, green, and blue), not converted from the grey space ImageIO would pick. ImageIO gives a JPEG with no profile the sRGB profile, so such a JPEG is reported as sRGB with `assumedSRGB` `false`, and its values are the same as for a tagged sRGB JPEG. Lossy formats move edges; a PNG is the evidence to give.
- **Pixels.** Pixel (i, j) is the square [i, i+1) × [j, j+1), the convention of the coverage raster, and the picture's top-left is the origin of the space it is in (panel-px, or framebuffer-px with a geometry). A full capture or a strip anchored at the top both fit.
- **Coverage.** Distance between colours is Euclidean in 8-bit sRGB (0 to 442), and the ink tolerance is in the same units, 0 to 442, fractions allowed. The background is the most frequent colour in the region among the pixels farther than the ink tolerance from the ink; ties go to the lowest RRGGBB. A pixel within the tolerance of the ink has coverage 1. Any other pixel lying within the tolerance of the segment from ink to background has coverage 1 − t, where t is its projection onto that segment, clamped to 0…1: exact for ink blended linearly over a flat background. Every other pixel, and every fully transparent one, has coverage 0.
- **Transparency.** Alpha is never coverage. A fully transparent pixel is skipped, so a transparent background leaves no background colour to compare with. When more than half of the region's pixels are fully transparent, or no opaque pixel has a colour other than the ink while some pixel is transparent, tracing stops with the usage error `the background is transparent; flatten the picture onto a solid colour first`. A picture with a few transparent pixels among an opaque background is traced, the transparent pixels having coverage 0.
- **Outline.** Ink areas are the 8-connected pixels with coverage 0.5 or more that include some pixel within the tolerance of the ink. The largest area, by pixel count, is traced; the first in reading order wins a tie. The outline is the 0.5 level of the coverage sampled at pixel centres (i + 0.5, j + 0.5), by marching squares with linear interpolation, with coverage 0 outside the region, so a shape touching the top edge closes along y = 0. Holes are filled first: what the area does not hold and the region's left, right, and bottom edges cannot reach is inside the shape, including a cavity open only at the top edge, so a ring around the notch traces as the notch's surround. Only the outer loop is kept. A cell with two diagonal inside corners joins them when the cell's mean is 0.5 or more.
- **Accuracy.** A straight edge on a pixel boundary traces exactly. A lone corner of whole pixels is cut by 0.354 px (half a pixel's diagonal), because the level line passes between pixel centres. An outline that is a staircase of one-pixel rows with fractional edges, as a seed's is, is cut more: at most 0.45 px over staircases of step width 1 to 4 px in quarter-pixel steps at four subpixel phases, and 0.464 px on the synthetic seed; each under 0.5 px. A straight edge antialiased by a box filter carries at most 0.09 px of bias. All of it is under the 0.5 px default tolerance.

The result is the same document as a path shape, plus `traced`.

## Release assets

`notched release-assets --out DIR` writes the files a release of the published profiles carries, from the profiles' bytes alone. `--profiles DIR` names the folder of profiles; without it the published profiles are used. The profile files of the folder (not its sub-folders) are its `.json` files except dot-files and `.digests.json` files; `--check` picks the profile files of a written set by the same rule. Each must be a valid profile in canonical form, with an id no other file has and not ending in `.digests` (the profile file of id `x.digests` is `x.digests.json`, which is not read as a profile file but as a digests file), and no two profiles may make file names that are equal when compared without regard to case (ids `x` and `X` make `x.json` and `X.json`). One that is not valid, has an id ending in `.digests`, has a cut-out and a panel with a side over 16384 px (the largest coverage picture), or whose names clash stops the run with exit 1 and `profile`, naming the file (both files for a clash), before anything is written. `DIR` is created when absent and must be empty; dot-files such as `.DS_Store` do not count as content. A write that fails partway leaves a partial set in `DIR`, which is then not empty: remove its files by hand before running again.

The files are flat, one set per profile, named by the profile's id:

| File | Holds |
| --- | --- |
| `<id>.json` | The profile, byte for byte as given |
| `<id>.svg` | The outline: the bytes of `notched export <id>.json --format svg` as text, with no `--offset` and no `--json` (operation `svg-path/1`) |
| `<id>.coverage.png` | The coverage at the panel's own size: the bytes of `notched export <id>.json --format coverage-png` |
| `<id>.digests.json` | The profile's id, digest, schema, status, and `authoritative`, and for each other file its kind, `bytes` (the size), and SHA-256, and for the outline and the picture their derivation (the profile's own entry has none) |
| `SHA256SUMS` | One line `<hex>  <file>` per file except itself, sorted by file name bytes: `shasum -a 256 -c SHA256SUMS` in the folder checks every file |

The digests file is in the canonical pretty form, in format `notched-release-digests/1`. Its keys are `assets`, `format`, `omitted`, and `profile`. `profile` has `authoritative`, `digest`, `id`, `schema`, and `status`. Each `assets` entry, in file name order and without the digests file and `SHA256SUMS`, has `bytes`, `file`, `kind` (`profile`, `outline-svg`, or `coverage-png`), and `sha256`, and the outline and the picture also have `derivation`. Each `sha256` is the hash of the file's bytes; `profile.digest` is the profile's own content digest, which is a different value. A profile of cut-out kind `none` is refused, so no release set holds one and `omitted` is empty.

The same profile files give the same bytes on every run. The `.svg` and `.digests.json` files record the library version in their derivation, so a set made by another version differs in those files and in `SHA256SUMS`. The coverage PNG is written by Notched's own encoder (one fixed-Huffman deflate block, no ancillary chunks), so its bytes do not depend on the platform's image library. The coverage is computed in floating point, so a PNG byte could differ between platforms only where a value falls on a rounding edge of 1/255; a test in the suite pins the seed's PNG digest on every platform that runs it.

`notched release-assets --check DIR` rebuilds the set from the profile files in `DIR` and compares every file byte for byte. Dot-files in `DIR` are ignored. It names each file that differs, is missing, or is not part of the set, and exits 1; recomputing the digests file and `SHA256SUMS` after changing a picture or an outline does not hide the change. A profile file replaced by another valid profile in canonical form is a different release, and passes. Without `--json`, `--out` prints `ID: N files` for each profile, and `--check` prints `ok: DIR holds a complete, unchanged release set` on success. A failed check prints one line per problem on standard error as `notched: FILE: differs from the file built from the profile (77734 bytes, expected 77727)`, or `notched: FILE: missing`; `DIR` and the `out` of the JSON are as the caller wrote them. With `--json` both commands print one JSON object: `{"ok", "out", "profiles"}` for `--out`, where each profile lists its `id`, `digest`, `status`, `authoritative`, `files`, and `omitted`; `{"ok", "problems"}` for `--check`. Exit 0 ok, 1 failed (an invalid profile, a failed check, or a `file` error: a `--profiles` or `--check` folder that is missing or unreadable, an unreadable `--out` folder, or an `--out` that is a file, each refused with a message naming the folder), 2 usage (a non-empty `--out`, both or neither of `--out` and `--check`, `--profiles` with `--check`).

The published profiles are compiled into the program, so a `notched` copied alone still knows them. `Notched_NotchedProfiles.bundle` (`Notched_NotchedProfiles.resources` on Linux) holds the same files; `release-assets` reads them from it as files, and exits 1 with `file` and asks for `--profiles DIR` when the bundle is not beside the executable.
