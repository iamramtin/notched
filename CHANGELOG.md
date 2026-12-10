# Changelog

All notable changes to Notched are listed here, newest first. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/). Releases before 0.4.0 are listed by their tags.

Notched is 0.x: a minor release may break callers, and each break is listed under Changed. The supported surface is the command line and MCP contracts (arguments, `--json` documents, and exit statuses) and, from 0.5.0, `ScreenShape`; the other library types carry no promise.

## Unreleased (0.5.0)

### Added

- **`ScreenShape` and the `Notched` product.** One product and one call: a screen's cut-out in points with `trust` on every value, never nil for a real screen. `ScreenShape(for:)`, `builtIn`, and `changes` on macOS; `model(_:mode:)`, outlines, and coverage on Linux too. See `docs/screen-shape.md`.

- **Schema 0.5: `corners`.** A profile may state the panel's four outer corners, each `{"measured": false}` or an open outline with its method, status, and error. A measured corner without a method is refused as `corner-method-missing`, and one whose outline leaves its corner of the panel, or does not end on the two panel edges there, as `corner-outline-bounds` (0.5 px tolerance); a hand-fit corner stays a seed (`corner-status-exceeds-method`). Schema 0.2, 0.3, and 0.4 profiles stay valid and keep their digests; the default schema for a new profile stays 0.3. `PanelCorners`, `PanelCorner`, and `Profile.corners` in `NotchedCore`; vectors in `vectors/schema-0.5/`.

- **Visual-check record.** `visual-check-1` (`schema/visual-check.schema.json`): what one person saw when a profile's outline was drawn over the display, per segment (fits, does not fit, not checked, with a gap, hidden, doubled, or step misfit; a hole's ring is `cutout-ring`), with its own digest. `doubled` means two separate lines with a dark row between them: a brightness split across two neighbouring rows at a fractional edge is a fit. A record never changes a profile. A `glow` record is not for judging and is refused if it marks a segment (`glow-not-for-judging`); a segment listed twice is refused (`segment-duplicate`), and against its profile a segment the profile cannot have (`segment-not-in-profile`: the ring for a notch, a notch's shoulders, sides and bottom for a hole or none). A record file is never replaced: a name in use takes `.2`, `.3` before `.check.json`. `VisualCheck`, `validateVisualCheck`, and `VisualCheckFolder` in `NotchedCore`; vectors in `vectors/visual-check-1/`.

- **Edge line.** `NotchFitCore` renders the one-pixel line a visual check draws on the last visible pixels of the display (`edgeLine`): the panel, less its corners and the cut-out, minus the same eroded by 1 px, by exact area, with the outline's named segments, corners the profile does not measure flagged, a `glow` style that is not for judging (`edgeLineGlow`), a refusal naming a scaled mode (`edgeLineModeProblem`), and a header of profile id, status and digest. Vectors in `vectors/edge-line-1`. See [`docs/definition.md`](docs/definition.md#edge-line).

- **`notched check`.** Opens NotchFit's edge check on the built-in display: it finds `NotchFit.app` (beside the program, in `/Applications`, in `~/Applications`, or in `apps/NotchFit/build`), runs `open -n -a NotchFit.app --args --check` (a new copy, so a running NotchFit still gets the options), and passes `--profile`, `--profiles`, `--checks`, and `--style` through. `notched validate` reads the record it saves (`--profiles DIR` also holds it to its profile, found by id and digest, then id; no profile of its id is `profile-not-found`). Without the app it exits 1 and prints the build command; a style other than `crisp` or `glow` is a usage error. Listed under Everyday in `notched --help`. See [`docs/check-a-profile.md`](docs/check-a-profile.md).

- **NotchFit edge check.** `NotchFit.app --check` draws the chosen profile (most trusted for the built-in display among the published ones, the seeds folder and `--profiles`, or `--profile`) as the crisp one-pixel line over the whole screen, white on black at native pixels, with its id, status and digest on screen, dashed and named unmeasured corners, and a glow style labelled not for judging. A scaled mode, and a display with no profile, show a card instead. At the end each segment is marked fits, does not fit (with a gap, hidden, doubled or step misfit) or skipped, and a visual-check record is saved in `Application Support/Notched/checks` (or `--checks`). A record never changes a profile, and a glow check saves none. A seed's corners (or a hole file's, with no seed) are kept when a fit starts from it, `.hole.json` and `.previous.json` seed files are not drawn on a notch display, and an unreadable OS build refuses a crisp check (read from `kern.osversion`; a glow check saves nothing and needs none). Logic in `NotchFitCore` (`CheckOptions`, `chooseCheckProfile`, `checkSegments`, `CheckMarking`, `edgeCheckPicture`, `saveCheckRecord`); not run on a real display.

- **NotchFit corner stage.** A Panel stage, after Shoulders (or Size, for a hole) and before Review, sets each of the panel's four outer corners as a circular arc against the bezel, or skips it. A fit with a corner set is saved as a schema 0.5 seed with `corners` (method `hand-fit`, status `seed`, outline spaced at most 0.2 px, skipped corners `{"measured": false}`); a fit with none is saved as before, byte for byte. `PanelCornerFit` in `NotchFitCore`. Not checked on a real display.

- **Documentation.** A DocC catalog for `Notched`, and `.spi.yml` so the Swift Package Index builds it. [`docs/checking.md`](docs/checking.md) has Corner stage and Edge check sections, the README quick start and [`docs/install.md`](docs/install.md) end with `notched check` (which needs NotchFit built first), and `docs/images/` has the check pictures (`check-fit`, `check-gap`, `check-hidden`, `check-doubled`, `check-step`) and NotchFit's Panel card, rendered offscreen by `scripts/docs-images.sh`.

### Deprecated

- **`Notch`.** Use `ScreenShape`; `Notch` is removed at 1.0.

### Changed

Each change below alters what an existing caller sees.
- **NotchFit stages.** The stage strip is Box, Corners, Shoulders, Panel, Review (and Detail from Review), and a hole's is Place, Size, Panel, Review: Return reaches Review after four more presses than before. The Panel stage is the new one.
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
