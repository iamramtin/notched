# Verdict: Notched against its 1.0 target

For maintainers and the owner. Audit of `main` at `b88fe16` (0.5.0 unreleased, latest tag 0.4.0) against the four rules in [the target](../product/README.md#rules-carried-over-from-mimeo), done for [#88](https://github.com/iamramtin/notched/issues/88). Each rule is `holds` or `differs`; a `differs` names its open issue.

| Rule | Verdict | Issue |
| --- | --- | --- |
| 1. Stands alone, cut-out optional | differs (the mechanism holds; no catalogued model states `none`, and an unstated no-cut-out Mac exits 4) | issue filed after this PR; number to be added here |
| 2. Four ways in, one name | differs | [#83](https://github.com/iamramtin/notched/issues/83) |
| 3. Local only | holds | - |
| 4. Measured, never guessed | holds for every outline; differs for two results that carry no label | issue filed after this PR; number to be added here |

## Rule 1: stands alone, cut-out optional

**The mechanism holds.** A Mac with no cut-out gets `cutout: none`, exit 0, and `safeAreaTop` 0 when the catalogue states the model has none.

Run on a reported-geometry record of this Mac (MacBook Pro 14-inch M5, `Mac17,2`) edited to report no notch (insets 0, no auxiliary areas, digest recomputed), and a copy of the published catalogue with `expectedCutout` `none` (source `apple-support-108052`) added to `Mac17,2`. Both files pass `notched validate`.

```sh
.build/debug/notched doctor --record /tmp/n88/nocut.json --catalogue /tmp/n88/cat-none.json --json
# exit 0
{"cutout":{"kind":"none","sources":["apple-support-108052"],"trust":"measured"},"goodFor":"No cut-out: the top edge is plain, the safe area under it is 0, and nothing needs measuring.","model":"Mac17,2","next":"Nothing: place content from the top edge, with no special case.","ok":true,...,"reportedRectangle":null,"safeAreaTop":0.000}
```

With no statement in the catalogue, the same record is `{"kind":"none","sources":[],"trust":"systemReported"}`, `safeAreaTop` 0, exit 0 here because the model has a published profile; a no-notch display with no profile exits 4.

Swift, `swift test -c release --filter 'noReportedNotchIsNoCutout|aModelTheCatalogueStatesHasNoCutout|noStatementKeepsNoCutout|NoCutoutAnswerTests'`: 6 tests pass. They cover `ScreenShape` and `Operations.doctor`: `none` with `measured` and exit 0 when stated, `systemReported` when not, and a reported cut-out never overruled by the catalogue.

**Differs on data and on exit status.** The published catalogue has no model with `expectedCutout` `none`, and no published profile is of kind `none`. A real Mac with no cut-out, such as the MacBook Air (M1, 2020), gets `none` with `sources: []` and trust `systemReported`, not `measured` with its source as rule 1 states. `docs/coverage.md` shows the Air row as `not sourced`. The fix is data: a cited source for each catalogued model without a cut-out. A no-cut-out Mac with no profile and no catalogue statement is also answered as a failure: `Operations.doctor` exits 4 and says "Make a profile" (`Sources/NotchedTools/Doctor.swift`, `exitStatus` and `next`), where rule 1 says it is never a failure. The issue to be filed names both. No open issue covers it ([#15](https://github.com/iamramtin/notched/issues/15) is about exit-status docs only).

## Rule 2: four ways in, one name

**Differs on `main`, tracked by [#83](https://github.com/iamramtin/notched/issues/83).** `main` has no test that the Swift call, the command, and the MCP tool give the same JSON, and no table of the operations. The names differ across the surfaces: Swift `Operations.displays`, `describe`, `path`, `coverage`, `reportedGeometry`; commands `identify`, `show`, `export`, `report`; MCP tools `list_displays`, `get_profile`, `export_path`, `get_coverage`, `get_reported_geometry`. `transform` and `validate-shape` / `validate_shape` match in name apart from the idiom.

The test lives on the unmerged branch `origin/feat/api-one-name-83` (PR [#114](https://github.com/iamramtin/notched/pull/114), in review), not merged here and not run here. `Tests/notchedTests/SurfaceParityTests.swift` there compares the Swift, command, and tool documents for `describe`/`show`/`get_profile`, `coverage`, `path`, `transform`, `validateShape`, `displays`, and `reportedGeometry`, and `docs/agents.md` there tabulates the operations. On that branch the rule is decided as one JSON shape and one idiomatic name per surface, with no aliases. Rule 2 stays `differs` until #83 merges; its wording ("the same name") then needs the owner's decision against that table.

## Rule 3: local only

**Holds.**

- Network blocked: `sandbox-exec -p '(version 1)(allow default)(deny network*)' swift test -c release --disable-sandbox` exits 0, 936 tests in 150 suites passed (`--disable-sandbox` is needed because SwiftPM's own manifest sandbox cannot nest). The profile blocks network: `curl https://example.com` under it exits 6, `Could not resolve host`.
- No network API in `Sources`, `apps`, or `Examples`: a search for `URLSession`, `URLRequest`, `NWConnection`, `import Network`, and `CFNetwork` finds nothing.
- No Screen Recording: no `ScreenCaptureKit`, `CGWindowListCreateImage`, `CGDisplayCreateImage`, or `CGPreflightScreenCaptureAccess` in `Sources` or `apps`; the one hit, in `Sources/NotchedCore/Geometry/Spaces.swift`, is a comment.
- One edge: `notched report --contribute` hands a pre-filled form address to `/usr/bin/open`, which opens a browser on request; `--no-open` prints it instead. Notched makes no request.

## Rule 4: measured, never guessed

**Holds for every outline.** Each result that carries an outline or a figure derived from one states `status` (the ladder) and `authoritative`, or `cutout.trust`. Run on `vectors/profile-synthetic-seed.json` and on this Mac:

| Surface | Result | Label |
| --- | --- | --- |
| CLI, MCP | `identify`, `list_displays` | `cutout.trust` (`seed` here) and each profile's `status` |
| CLI | `doctor` | `cutout.trust`, `profile.status` |
| CLI, MCP | `show`, `get_profile` | `status`, `authoritative`, `error` |
| CLI, MCP | `export` (coverage, path), `get_coverage`, `export_path` | `status`, `authoritative`, `derivation`; path adds `maxDeviation` |
| CLI | `design` | `status`, `authoritative` |
| CLI, MCP | `validate-shape`, `validate_shape` | `status`, `authoritative`, `maxDeviation` |
| CLI | `models` | each model's best profile `status` |
| Swift | `ScreenShape` | `trust` on every value (`systemReported`, `seed`, `measured(errorPixels:)`), non-optional |

**Differs: not labelled.** The target's done-when asks for a trust label on every result, so these two are recorded as differs; the rule's own wording ("every outline") would exempt them, and the owner may decide that instead. `report` and `get_reported_geometry` return a record of what macOS reports, with no `trust` field; the text says "what macOS says, never the real outline". `transform` returns converted points with no `status`. Neither is an outline, but a client that reads every result for a label finds none on these two.
