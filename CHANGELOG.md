# Changelog

All notable changes to Notched are listed here, newest first. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/). Releases before 0.4.0 are listed by their tags.

Notched is 0.x: a minor release may break callers, and each break is listed under Changed. The supported surface is the command line and MCP contracts (arguments, `--json` documents, and exit statuses) and, from 0.5.0, `ScreenShape`; the other library types carry no promise.

## Unreleased (0.5.0)

### Added

- **Design tokens and rules.** `docs/design/tokens.json` holds every colour, radius, and type size NotchFit and Notched Measure use; `scripts/gen-tokens.py` writes them into each app, and `docs/design/rules.md` numbers the house rules (R1 on). A test fails a colour literal outside the generated file and a token no app uses. No visible change.
- **`ScreenShape` and the `Notched` product.** One product and one call: a screen's cut-out in points with `trust` on every value, never nil for a real screen. `ScreenShape(for:)`, `builtIn`, and `changes` on macOS; `model(_:mode:)`, outlines, and coverage on Linux too. See `docs/screen-shape.md`.

- **Schema 0.5.** `panel.corners` states the panel's four outer corners, each a circular or superellipse curve with a radius in panel pixels (`corners-need-schema-0.5`, `corner-radius-too-large`). Corners are hand-fit and carry no error of their own. A cut-out of kind `none`, a notchless panel with no contour, is valid in schema 0.5 and still refused in 0.4 and earlier (`cutout-none-refused`). New synthetic vectors are under `vectors/schema-0.5/`. Library: `PanelCorners`, `PanelCorner`, and `PanelConstruction.corners`.
- **`ScreenShape.visibleOutline()`.** The visible area in points: the panel with its corners rounded as the profile states them and a top-edge notch cut out. On macOS, `visiblePath()` gives it as a `CGPath`. No published profile states corners yet.

- **No cut-out is an answer.** `ScreenShape.hasCutout` and `safeAreaTop` (0 with no cut-out), so placement needs no special case. A model the catalogue states has no cut-out (`expectedCutout` kind `none`) is `cutout: none` with trust `measured`, from `ScreenShape` and `model(_:)`; with nothing stated it stays `systemReported`. `notched doctor` and its JSON gain `cutout` (`kind`, `trust`, `sources`) and `safeAreaTop`, exit 0 for such a model (4 stays for a Mac with a cut-out and no profile, or no statement), and take `--catalogue FILE`. `identify --json` and the MCP `list_displays` gain `cutout` per display.

- **A profile id or path, or neither, on every profile command.** `show`, `export`, `design`, and `validate-shape` take an id as `compare` does, and all five use the built-in display's best profile when none is given, naming it (id, digest, status) on standard error. `--profiles DIR` joins them. `show` and `compare` with no argument no longer exit 2.

- **Documentation.** A DocC catalog for `Notched`, and `.spi.yml` so the Swift Package Index builds it.
- **One table of operations.** `docs/agents.md` maps each operation to its Swift call, command, MCP tool, and JSON shape, and gives the reason for each operation on fewer than all three. `SurfaceParityTests` runs the command and the tool against the Swift result for every operation they share. No name changed.

- **Holes on the top edge and inside the panel in every tool.** Two schema 0.5 vectors, `profile-synthetic-island.json` (an island-style stadium on the top edge, kind `hole`, attachment `top-edge`) and `profile-synthetic-hole-punch.json` (a circle inside the panel), with their expected files. Every row of "Shapes each tool handles" in `docs/definition.md` is now checked against them. The cells that remain "no" say why: NotchFit keeps its box clear of every panel edge, and a row mask cannot hold an interior hole.
- **Probe and sample plan for a hole on the top edge.** `defaultProbeRows(_:kind:)` and `Probe.seedProblems(updated:kind:)` take `.hole`, which probes every row and checks the result with the hole plan; `seedProfile(from:...cutout:)` states the kind. `samplePlan(seedKind: .hole)` plans a contour that runs along the top edge as a hole whose run along the edge is left out, and the observer reduction states attachment `top-edge` for it. Tested on simulated answers and sessions only. The Measure app passes the kind to its probe when launched with `NOTCHED_MEASURE_PROBE_KIND=hole`, with no control in the window, and saves the hole seed to `<model>-<width>x<height>.hole.json`; unset, its probe is a notch's.
- **`ScreenShape` for a hole.** A published or seed profile of kind `hole` is the screen's shape (`cutout == .hole`), whether or not macOS reports a notch rectangle. A hole on the top edge is merged into the top edge in `visibleOutline()` and gives `safeAreaTop`; a hole inside the panel is a second, counterclockwise loop.

### Deprecated

- **`Notch`.** Use `ScreenShape`; `Notch` is removed at 1.0.

### Changed

Each change below alters what an existing caller sees.
- **A hole on the top edge is its own region in `design`.** `NotchContour` no longer continues the region of a hole above the panel when the hole's cut-out kind is `hole` and it lies on the top edge, so an inward offset shrinks it on every side and past its inscribed radius is refused, as for a hole inside the panel. `fitHole` fits such a hole on its whole contour, and `fitModel` refuses a hole's contour. `notched design --fit` follows the cut-out kind, not only whether the contour meets the edge.
- **`samplePlan(seedKind: .hole)` on a contour that meets the top edge.** It was refused by name; it is now planned as a hole on the edge, and refused only when the contour touches the edge at one point instead of running along it.
- **Seeds folder.** `~/Library/Application Support/Notched Measure/seeds` is now `~/Library/Application Support/Notched/seeds`, for Notched Measure, NotchFit, and `Notch.builtIn`. The old folder moves there once, on first use, unless the new one already exists. Library: `measureSeedsDirectory(applicationSupport:)` is now `seedsDirectory(applicationSupport:)`, and `SeedsFolder` holds the paths and the move. Announced for 0.4.1 so that dependents can follow in the same cycle.
- **`coverage` is `models`.** `notched models` is the model table; `coverage` stays as a hidden alias for one release.
- **`notched mcp`.** Runs the MCP server; `notched-mcp` stays as an alias.
- **The command line's target is `NotchedCLI`.** The executable is still `notched`; the module was renamed so it does not share a build folder with `Notched` on a case-insensitive disk.
- **Help groups.** `notched --help` lists commands as Everyday, Design, Measuring, and Maintenance. Needs swift-argument-parser 1.6.
- **Error codes.** `permission`, `capture`, `encoder`, `timeout`, and `unreachable` are removed from `ErrorCode`: nothing reported them. Exit status 3 (unreachable) is gone with `unreachable`.

## 0.4.0

### Added

- **Schema 0.4.** A profile can state its cut-out kind (`cutout`: `notch` or `hole`, with an attachment; the schema also accepts `none`, which `notched validate` refuses as `cutout-none-refused`) and describe its `panel`, including the subpixel layout and how it was verified. The default writer stays at schema 0.3, so profiles that need neither keep their bytes and still validate. New test vectors are under `vectors/schema-0.4/`.
- **Reported geometry.** A record of what macOS reports for a display, in one mode on one OS build, as a data product separate from a profile. `notched report` writes one, `notched compare` compares a profile's bounds with a record, edge by edge, and the MCP server gains the `get_reported_geometry` tool. A record never raises a profile's status. A record's `mode` names the framebuffer size `framebufferWidth` and `framebufferHeight`, as `identify --json` does, and the text output of `identify`, `report` and `compare` calls the rectangle macOS reports the reported rectangle.
- **Model catalogue and `coverage`.** A catalogue of Mac models with sourced panel sizes, bundled with the profiles. `notched coverage` shows which models have profiles and records, counting distinct OS builds and modes.
- **NotchFit.** Fits a hole, a circle or a stadium, and sets the two sides of a notch apart. Mode and sides switch from the keys.
- **Interior-contour design tools.** `HoleModel` (circle and stadium), free rectangles that ring an interior cut-out on four sides, and fits of the two shapes to a contour. `ClearanceSide` gains `.above`.
- **Subpixel-layout cap.** An observer session on a panel whose subpixel layout no photo verified exports no higher than `seed`, and says why. `notched reduce --panel` reads the panel description that carries the layout.
- **Notched Measure.** Hole plans, hole seeds in the Seed picker, a panel description in the Report tab, and a full-screen view of the camera target.
- **`notched target`.** Draws the camera target a session expects.
- **`notched export --format coverage-png`.** Writes a profile's coverage as a deterministic greyscale PNG.
- **`notched release-assets`.** Writes the files a release of the published profiles carries (JSON, SVG outline, coverage PNG, and a digests file per profile, with a `SHA256SUMS`) and checks a written set with `--check`.
- **CI and release workflows.** `ci.yml` lints, tests, and compares the release files built on Linux and macOS. `release.yml` runs on a tag and attaches one archive and `SHA256SUMS` to a draft release. The archive is named for its platform (`notched-0.4.0-macos-arm64.tar.gz`) and holds `notched` and `notched-mcp`, neither notarised; the quarantine step is in [`docs/install.md`](docs/install.md#release-archive).
- **Contribution kit.** `CONTRIBUTING.md`, `SECURITY.md`, issue forms for bugs, profiles, and records, and a pull request template.
- **Documentation.** The documentation was revised for this release. The README has a quick start from install to a check of the Mac's own notch, with the output of the 0.4.0 programs. [`docs/checking.md`](docs/checking.md) is new: the signing certificate, display conditions, the NotchFit and NotchHalo checks and what each misfit means, and the cases of no profile and no notch. It replaces `docs/demo.md`. Every doc opens with its reader. The commands that write or print something and need no signing certificate, app, Mac with a matching profile, or session evidence were run against the 0.4.0 programs. Not run: the commands that need those, the output of a Mac17,2, the read-only lines (`security find-identity`, `git diff`, docker, `claude mcp add`), and the release archive lines, which ran only on a simulated archive. `scripts/docs-images.sh` regenerates the pictures under `docs/images/`, and the NotchFit and NotchHalo pictures are simulated.

### Changed

Each change below alters what an existing caller sees.

- **MCP arguments.** An argument of the wrong type, and a `null` argument, is a usage error naming the argument. `geometry: null` no longer means the geometry is absent.
- **Panel pixels.** A display or geometry given in `panel-px` is refused.
- **`--display`.** A `--display` option that a command ignores is a usage error and exits 2.
- **Row-mask names.** The environment variable that names a row-mask file is now `NOTCHED_ROW_MASK`, and the earlier variable is no longer read. Only the tests read it. `RowMask.decodeJSON` and `RowMask.encodeJSON` replace the two earlier functions, and Notched Measure's stored key for the row-mask file is renamed: a path saved under the old key is not carried over. No aliases remain.
- **`ClearanceSide`.** The public enum gains `.above`, so an exhaustive `switch` outside the module needs the new case.
- **Reported-profile fallback.** `Notch` no longer builds a profile from the rectangle macOS reports. Without a measured profile or an allowed seed, `Notch.source` is `reportedGeometry`, `profile` is nil, and `status` is `reported`.
- **Hole profiles in `Notch`.** `Notch` ignores a profile whose cut-out is not a notch, from any source: a measured or extra hole profile no longer gives the outline.
- **Observer profiles.** A profile above `seed` made by an observer method needs a photo-verified `rgb-stripe` or `bgr-stripe` layout. Locally stored measured observer profiles without one stop validating (`observer-layout-unverified`) and drop out of lookups. No published profile is affected.
- **Status markers.** `validated` needs an `instrumentVerification` of `artefact` (`validated-needs-artefact`). A camera profile is `corroborated` only from two camera sessions on different dates or from both camera methods (`corroborated-camera-independence`). Locally stored profiles that passed in 0.3.0 can stop validating and drop out of lookups.
- **Observer reduction.** Re-reducing an observer log gives wider vertex bounds and a new digest. When the reducing library's version differs from the log's tool version, the profile also lists a measurement for each observer method under the library's version.
- **Camera reduction.** A camera vertex's bound uses Student's t for the degrees of freedom of the photos, so re-reducing existing photos gives wider bounds and a new digest.
- **Observer log format.** A format 2 observer log without a subpixel layout is refused. Format 1 logs are still read as evenly lit.
- **Palette PNGs.** A palette PNG with no colour chunks is reported as untagged (`assumedSRGB` true, where it was false).
- **Profile ids.** A profile reduced with a panel description includes the panel block in the evidence its id is derived from, so the id differs from the one without a panel.
- **Coverage raster.** The raster of `export --format coverage` and `coverage-png`, and the MCP `get_coverage` result, uses the coverage a profile lists in place of the contour's exact area, and its derivation gains `measuredPixels`. Output for such a profile differs from 0.3.0. No published profile lists coverage.
- **Raster modes.** `--mode` for `coverage` and `coverage-png` is limited to 16384 px a side, and larger is a usage error.
- **`--offset`.** Refused with the raster formats (`coverage`, `coverage-png`, `rows`).
- **Picture alpha.** `validate-shape --image` reads a picture with straight alpha, so colour under a low alpha is kept and a trace can differ from 0.3.0.
- **`referenceClearance`.** A camera session's `photometry.referenceClearance` that is present and not a number is a usage error. 0.3.0 used 3.
- **Write errors.** A failed `--out` write reports `cannot write PATH` with the path as given, without the system's reason.

### Known limits

- **Hole fit precision.** A circle fitted to a measured hole lands 0.25 to 0.32 px from the true centre in simulated sessions. A stadium lands up to 0.072 px.
- **Corner widening.** Observer vertex bounds on corners and shoulders are widened by a factor of 5, the smallest factor at which at least 95% of corner vertices held the true outline in seeded sessions, and not derived from a model.
- **Hardware.** Hole measurement and the camera target on a panel have not been checked on real hardware.
- **Catalogue sources.** Every catalogue source has an address, and the schema requires it. Four sources whose pages did not state the values cited for them were removed, with the values they alone supported. The `hole` kind of the four PROLED models rests on one review, and the panel of the two 16-inch PROLED models on one review. Four sources have no quote.
- **Hole displays that report no notch.** NotchFit, the Measure probe and `Notch` need a display on which macOS reports a notch, so a hole display that reports none cannot be fitted, measured or given an outline by `Notch.builtIn()`. Whether macOS reports one on the catalogued hole displays has not been checked.
- **No display.** The `display` error of `notched report` and `get_reported_geometry` on a Mac with no active built-in display is not checked on such a Mac.
- **Workflows.** `ci.yml` and `release.yml` have run on GitHub, and `release.yml` published 0.4.0.
