# Command line and MCP server

For scripts, MCP clients, and other programs that read a notch's outline, status, or derived geometry as JSON. They can use Notched in two ways: the `notched` command line with `--json`, or `notched-mcp`, a Model Context Protocol server over standard input and output. Both give the same JSON values for a result, because both call the same operations. A `--json` result and the matching tool's text are the same bytes, with one exception: `notched export --format coverage` prints indented JSON, with or without `--json`, and `get_coverage` returns compact JSON on one line. For an error, the `error` code is the same and the `message` names the command line option (`--ink`) or the MCP argument (`ink`). Neither captures the screen, so neither needs Screen Recording permission.

The command line is the vendor-neutral path: any tool that can run a program and read JSON can use it, with no protocol support. The MCP server is for clients that speak MCP.

Every result that comes from a profile carries its `status` and `authoritative` flag. Only `measured` or better may be presented as the real outline; a `seed` stays a seed through every operation.

## Operations

Each surface names an operation in its own idiom, and the table is the mapping: Swift `camelCase` (`Operations.*` in `NotchedTools`), a command line verb, and an MCP `snake_case` tool; no surface is renamed or aliased to match another. The JSON shape is the same on every surface that has the operation, and `SurfaceParityTests` runs the Swift call, the command, and the tool on `vectors/profile-synthetic-seed.json` and compares the three documents' values.

| Swift call | Command | MCP tool | JSON shape | Surfaces |
| --- | --- | --- | --- | --- |
| `Operations.displays(profileDirectories:)` | `identify --json` | `list_displays` | `{"displays", "ok"}`, one entry per display with its `cutout` and matching profiles | All three; macOS only |
| `Operations.describe(_:)` | `show --json` | `get_profile` | `{"ok", "id", "digest", "scope", ...}`: key, status, error figures, shape, methods, `cutout`, `panel` | All three |
| `Operations.coverage(_:mode:)` | `export --format coverage [--mode WxH]` | `get_coverage` | `{"ok", "bounds", "values", "resolution", "native"}` with the derivation and status; indented on the command line, compact on the tool, same values | All three |
| `Operations.path(_:format:offset:)` | `export --format svg\|svg-path\|points [--offset=PX] --json` | `export_path` | `{"ok", "format", "offset", "data", "maxDeviation"}` with the derivation and status | All three |
| `Operations.transform(_:from:to:geometry:)` | `transform --json` | `transform` | `{"ok", "from", "to", "geometry", "points"}` | All three |
| `Operations.validateShape(_:shape:tolerance:space:geometry:)`, and the `image:` and `imageFile:` forms | `validate-shape --json` | `validate_shape` | `{"ok", "within", "maxDeviation", "segments", "tolerance", ...}` with the profile's status; a picture adds `traced` | All three; `--image` and `image` need macOS |
| `Operations.reportedGeometry()` | `report --json` | `get_reported_geometry` | `{"ok", "record"}` | All three; macOS only |
| `Operations.svgDocument(_:)` | `export PROFILE --format svg` (no `--json`, no `--offset`) | none | An SVG document with the derivation record in its metadata | Swift and command line: a file for a disk or a pipe, not a JSON document for a client to read; `export_path` gives the outline as JSON |
| `Operations.coveragePNG(_:mode:)` | `export --format coverage-png` | none | Greyscale PNG bytes; `--json` gives `{"ok", "derivation", "bytes", "sha256", ...}` | Swift and command line: a binary file for a pipe or a disk, not a document for a client to read |
| `Operations.rows(_:)` | `export --format rows` | none | `{"ok", "rows", ...}`, one span per panel row, with the derivation and status | Swift and command line: the row list is for checking a measurement by hand |
| `ReleaseAssets.build(_:)` and `check(_:)` (in `NotchedTools`) | `release-assets` | none | Files in a folder; `--json` gives a summary | Swift and command line: writes files, a release step that no client runs |
| `Operations.modelCoverage(...)` | `models` (earlier name `coverage`) | none | `{"ok", "models", "uncatalogued", ...}` | Swift and command line: documentary, for maintainers; no client decides on it |
| `Operations.compare(_:record:)` | `compare` | none | Per-edge figures of a profile against a record | Swift and command line: a check of a record, with no verdict to hand a client |
| `validateProfile(bytes:)` (in `NotchedCore`) | `validate` | none | `{"files", "ok"}` | Swift and command line: a contributor's check of files |
| `Operations.doctor(...)` | `doctor` | none | `{"cutout", "goodFor", "model", "next", "ok", "os", "panel", "profile", "reportedRectangle", "safeAreaTop"}` | Swift and command line: guidance for a person at a terminal |
| `NotchContour` and the `NotchedDesign` functions | `design` | none | The segments, offsets, ring, union, clearance, and fits | Swift and command line: design work, not a lookup; `export_path` gives the outline |
| `reduceObserverLogs(_:panel:)` and `reduceSession(_:startProfile:load:)` (in `NotchedCore`) | `reduce` | none | A profile file, and a summary | Swift and command line: it reads evidence files and writes a profile, a measurement step |
| `targetLayout(...)` and the frame drawing (in `NotchedCore`) | `target` | none | PNG files | Swift and command line: draws pictures for a camera session |
| `serveMCP(profileDirectories:)` | `mcp` | the server itself | none | Starts the MCP server |

The command line also has `report --out FILE`, which writes the record's file, and the hidden `coverage`, the earlier name of `models`.

## Command line

| MCP tool | Command | Result |
| --- | --- | --- |
| `list_displays` | `notched identify --json [--profiles DIR]` | The active displays and their matching profiles, published or in the directories, most trusted first (macOS only) |
| `get_profile` | `notched show PROFILE --json` | A profile's key, status, error figures, shape, methods, and the `cutout` and `panel` it states |
| `get_coverage` | `notched export PROFILE --format coverage [--mode WxH]` | Each framebuffer pixel's covered fraction for a display mode |
| `export_path` | `notched export PROFILE --format svg\|svg-path\|points [--offset=PX] --json` | The outline, optionally offset, with its derivation record |
| `transform` | `notched transform --from SPACE --to SPACE (--display ID \| --geometry G) --json X,Y...` | Points moved between panel-px, framebuffer-px, display-pt, and global-pt |
| `get_reported_geometry` | `notched report --json` | What macOS reports about the built-in display in its current mode, as a sealed record: reported geometry, never the real outline (macOS only) |
| `validate_shape` | `notched validate-shape PROFILE (--path D \| --shape FILE \| --image FILE --ink HEX) [--ink-tolerance N] [--region X,Y,W,H] [--tolerance PX] [--space SPACE (--geometry G \| --display ID)] --json` | How far a drawn shape, or a picture of one, departs from the outline |
| none | `notched export PROFILE --format coverage-png` | The coverage raster as a greyscale PNG, bytes on standard output |
| none | `notched release-assets (--out DIR \| --check DIR) [--profiles DIR] [--json]` | The files of a release of the published profiles written to `DIR`, or a written set checked byte for byte |
| none | `notched models --json [--catalogue FILE] [--profiles DIR]... [--records DIR]...` | The catalogued Mac models with expected kind, records held, and best profile; documentary, never geometry |

`models` has no tool: nothing on the MCP server needs the table. It prints which catalogued Mac models have profiles and records, from the CLI only. `--json` prints `{"ok", "catalogue", "inputs", "models", "uncatalogued", "note"}`: for each of the 21 models in the catalogue, its identifier, name, catalogue `panel` and `expectedCutout` (each `null` when no cited source gives it), the `records` held (`records`, `osBuilds`, `modes`: distinct record ids, OS builds, and modes, never devices), and the best `profile` (`id`, `digest`, `status`, `authoritative`, `scope`, `kind`, `count`; `null` for none); `uncatalogued` lists profiles and records that match no row, with a `reason`. [Coverage](definition.md#coverage) defines every field, what `inputs` and `count` count, and the Markdown form. The expected kind and the panel are documentary and decide nothing about geometry. The catalogue is the published one unless `--catalogue` names a file; `--profiles` adds to the published profiles; no record is published, so `--records` names the folders to read; repeat `--profiles` or `--records` for more than one folder. Exactly one of `--json` and `--markdown` is needed, and `--markdown` prints [`docs/coverage.md`](coverage.md). The published catalogue and profiles ship in `Notched_NotchedProfiles.bundle`, which an installed `notched` finds beside the executable; without it `models` exits 1 with `file` unless `--catalogue` is given. Exit 1 with `file` for an unreadable or invalid catalogue, record, or folder, and with `profile` for an invalid profile; an invalid `.json` file in a folder is an error, never skipped. Exit 2 with `usage` for neither or both formats, and for an argument: the command takes no profile, and the message names `notched export PROFILE --format coverage`, which is the covered fraction of pixels (`get_coverage`). With `--json`, an error is the failure JSON of [Result shapes](#result-shapes), not the document above. With `--markdown`, or with neither flag, it is `notched: ` and the message on standard error, and standard output is empty; a message from the argument parser, such as an unknown option, is followed by its usage lines, as for the other commands.

`export --format coverage-png` and `release-assets` have no tool either: they write picture and release files from the CLI only. [Release assets](definition.md#release-assets) defines the set. One other command has no tool: `notched compare PROFILE [--record FILE] [--profiles DIR] [--json]` prints the profile's bounding box against the record's cut-out rectangle per edge, as figures: it has no tolerance and no verdict, and exits 0 whatever the difference. Without `--record` it reads the built-in display.

`notched report [--json] [--out FILE]` prints the record of the built-in display, the one `get_reported_geometry` returns. `--out` writes the record's file; standard output then holds the usual summary, and never names the file or holds a path. It reports only what macOS reports: `report` exits 1 with `display` off macOS, when no built-in display is active, and when macOS flags no native mode or shows no screen for it, instead of filling in a panel size, insets, or scale. `get_reported_geometry` gives the same `display` tool error. `report` exits 1 with `file` when `--out` cannot be written. `notched validate` also accepts record files and model catalogues. `compare` looks a profile up by file path, then by id among the published profiles and the `--profiles` folder; when neither matches, the failure is a `profile` error, `no profile file or id NAME among the published profiles` (with ` or in DIR` added when `--profiles` names a folder), with `DIR` the `--profiles` folder, or `no directories` when none was given. MCP tools give the same text for their `profile` argument, with the server's `--profiles` folders joined by `, `. `compare` exits 1 with `file` for an unreadable or invalid record, 1 with `profile` for a profile with no contour, 1 with `display` for a record that reports no cut-out and, without `--record`, for every `display` failure `report` has, and 2 with `usage` for a record and a profile of different panels, naming both keys. A different panel means a different key: model identifier, panel size, display vendor, or display product. A profile of model `Test2,1` against a record of `Test1,1` at the same 3024 × 1964 size exits 2 with `profile synthetic-hole is for model Test2,1, panel 3024×1964, vendor 1552, product 41228; record reported-Test1,1-3024x1964-0A0-3024x1964-1512x982-60hz is for model Test1,1, panel 3024×1964, vendor 1552, product 41227`.

### Profile id or file path

`compare`, `show`, `export`, `design`, and `validate-shape` take a profile id or a file path, and the argument is optional: without one, the command uses the built-in display's most trusted profile (macOS; elsewhere a `display` error, exit 1). A file path wins over an id. Unless `--json`, a profile the command chose or found by id is named on standard error as `profile: ID  DIGEST  status STATUS`; standard output is unchanged. `--profiles DIR` adds a folder to search for ids. `validate` takes files only.

| Command | Takes |
| --- | --- |
| `compare`, `show`, `export`, `design`, `validate-shape` | A profile file path, or the id of a published profile or one in `--profiles DIR`; none means the built-in display's best profile |
| `validate` | One or more files: profiles, reported-geometry records, or model catalogues |
| `reduce`, `target` | Evidence files (`reduce`) or a camera session file (`target`) |
| `identify`, `models`, `release-assets` | No profile argument. `--profiles DIR` names folders of profile files besides the published ones |
| `report`, `transform` | No profile argument |

A published profile is a file too, in `Sources/NotchedProfiles/Profiles/`, so `notched show Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json` reads the profile that `notched compare Mac17,2-3024x1964-hand-fit-2026-11-07` names by id. MCP tools take either form in their `profile` argument ([MCP server](#mcp-server)).

### Result shapes

`report --json` and `get_reported_geometry` return `{"ok": true, "record": {...}}`. The record is under `record`, not at the root, and validates against [`schema/reported-geometry.schema.json`](../schema/reported-geometry.schema.json); the envelope does not. The file `report --out` writes is the record alone.

`compare --json` returns:

```json
{"difference":{"bottom":0.000,"height":0.000,"left":0.000,"right":0.000,"top":0.000,"width":0.000},"note":"...","ok":true,"profile":{"authoritative":false,"bounds":{"height":64.000,"width":368.000,"x":1328.000,"y":0.000},"digest":"sha256:...","id":"synthetic-seed","status":"seed"},"record":{"cutoutRectangle":{"height":64.000,"width":368.000,"x":1328.000,"y":0.000},"digest":"sha256:...","id":"reported-Test1,1-3024x1964-0A0-3024x1964-1512x982-60hz","mode":{"backingScale":2.000,"framebufferHeight":1964,"framebufferWidth":3024,"native":true,"pointHeight":982.000,"pointWidth":1512.000,"refreshRate":60.000},"os":{"build":"0A0","version":"0.0"}}}
```

`difference` is the profile's edge minus the record's, in panel pixels; `refreshRate` is null when macOS reports none.

`validate --json` returns `{"files": [...], "ok": BOOL}` with one entry per file, in the order given, and exits 1 when any file is invalid. Every entry has `file` (the path as given), `ok`, and `problems` (strings such as `/: is missing "schema"`, empty when valid). A file whose `schema` is `reported-geometry/1` is a record: its entry also has `schema` and, when the record could be read, `id`. A file whose `schema` is `model-catalogue/1` is a catalogue: its entry also has `schema`. Any other file is a profile: its entry also has `status` and `authoritative`, when the profile could be read. A run over both kinds gives both kinds of entry. A file that is read but is not JSON is an invalid entry, not a failure: its `problems` holds `invalid JSON at byte N: REASON`, with N counted from 0 (for the text `notjson`, `invalid JSON at byte 1: expected null`, because text that starts with `n` is read as `null`; for `xyz`, `invalid JSON at byte 0: unexpected character`). A file that cannot be read is not an entry: the command stops with `{"ok": false, "error": "file", "message": "cannot read PATH"}` and exit 1.

`export --format coverage` and `--format rows` always print indented JSON, and `--json` changes neither. Each carries `authoritative`, `derivation`, `ok`, and `status`. `coverage` also has:

- `bounds`: `{"x", "y", "width", "height"}`, the box in framebuffer pixels that holds the covered pixels. Every pixel outside it is 0.
- `values`: the covered fraction of each pixel in `bounds`, row by row from the top left, as `width` × `height` numbers with three decimals.
- `resolution`: `0.001`, the step of `values`.
- `native`: `true` when the mode is the panel's own size.

`rows` has `rows` instead: one `{"row", "left", "right", "rowCoverage"}` object per row, `row` counted from 0 at the panel's top, `left` and `right` the span's edges in panel pixels, and `rowCoverage` the fraction of the row's height covered. The synthetic seed gives 64 rows. `export --format coverage-png --json` prints `authoritative`, `bytes` (the PNG's size in bytes), `derivation`, `ok`, `sha256`, and `status`.

Paths: `validate --json` entries carry `file` as given, and the text form of `validate` prints each path as given. An error message that names a file gives the path as the caller wrote it, except in `reduce`: for a camera session file, the start profile and the photos it names are read from the session file's directory, resolved against the working directory. An error about the start profile shows that absolute path; an error about a photo names its file name on macOS and shows the absolute path elsewhere. The output of a successful `report`, `compare`, or MCP call holds no path gathered from the Mac.

Failures print `{"ok": false, "error": CODE, "message": TEXT}`, with CODE one of `display`, `profile`, `file`, or `usage`. Exit status: 0 ok, 1 failed, 2 usage. `doctor` adds 4: the report is printed and no profile matches a display that has a cut-out; a model the catalogue states has no cut-out (`cutout` `none`, trust `measured`) exits 0, as `identify` and `list_displays` report its `cutout` too. Without `--json`, a failure of any command is `notched: ` and the message on standard error, with nothing on standard output, and the same exit status: for example `notched: cannot read /nonexist.json` (exit 1) from `show`, `design`, `target`, `compare`, and the others, or `notched: cannot write /nonexistdir/r.json` (exit 1) from `export --out` and `report --out`. A command line the parser refuses, such as an unknown subcommand, exits 2 and prints the parser's text on standard error, after `notched: `. With `--json` anywhere on the command line, the parser's text is the `usage` failure's `message`, but the parser reads `--json` too, and the text is about the first thing it cannot parse. `notched bogus` prints `notched: Error: Unexpected argument 'bogus'`; `notched bogus --json` and `notched --json bogus` print `{"ok":false,"error":"usage","message":"Error: Unknown option '--json'\nUsage: notched <subcommand>\n  See 'notched --help' for more information."}` and do not name `bogus`. Inside a subcommand the message names the subcommand's own problem, such as `Error: Unknown option '--nope'` with a suggestion of the nearest option when one is close, and the subcommand's usage line. `notched` with no subcommand prints the help and exits 0, and `notched help SUBCOMMAND` prints that subcommand's help. `validate-shape` also exits 1 when the shape is outside the tolerance, but that is a result, not a failure: the JSON has `ok: true` and `within: false`. Exit 1 with `ok: false` is a `file` or `profile` failure. A client branches on `ok`, then `error`, then `within`. `--image` needs macOS: elsewhere it exits 2 with `reading a picture needs macOS (ImageIO)`.

A point with a negative coordinate needs `--` before the points, as in `notched transform --from panel-px --to display-pt --geometry 3024x1964,3024x1964,1512x982 -- -5,10`; without it `-5,10` is read as an option and the command exits 2. With `--geometry` and `--display` both given, `--geometry` is used and the display id is not looked up.

```sh
notched transform --from panel-px --to global-pt --geometry 3024x1964,3024x1964,1512x982 --json 1328,0 1696,64
```

```json
{"from":"panel-px","geometry":{"framebufferHeight":1964,"framebufferWidth":3024,"originX":0.000,"originY":0.000,"panelHeight":1964,"panelWidth":3024,"pointHeight":982.000,"pointWidth":1512.000},"ok":true,"points":[[664.000,982.000],[848.000,950.000]],"to":"global-pt"}
```

## MCP server

Take `notched-mcp` from a release archive (macOS on Apple silicon; [Releasing](../CONTRIBUTING.md#releasing)), or build it with the package (`swift build -c release`), which writes `.build/release/notched-mcp`. `notched mcp` runs the same server. An unknown argument prints `notched-mcp: unknown argument --nope` on standard error and exits 2; `--help` prints `usage: notched-mcp [--profiles DIR]...` and a line about the server, and exits 0.

```sh
notched-mcp [--profiles DIR]...
```

`--profiles` names directories of profile files, searched with the profiles published with Notched. Tools take a `profile` argument, either a file path or a profile id among those; without one they use the built-in display's most trusted profile among them. With no profile for the display yet, pass `profile` as the path to `vectors/profile-synthetic-seed.json` to try the tools.

To check the server answers:

```sh
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | notched-mcp
```

The server speaks MCP protocol versions 2025-11-25, 2025-06-18, 2025-03-26, and 2024-11-05, agreeing on the client's version when it is one of these and the newest otherwise. It answers `initialize`, `ping`, `tools/list`, and `tools/call`. A tool's result is its JSON document as text content, and also as structured content from 2025-06-18 on. A failure of a tool is a tool error (`isError: true`) whose content is the failure JSON above. A request that is not a valid call is a JSON-RPC error instead, with no `isError` result: `-32601` for an unknown method (`Method not found: NAME`), `-32600` for a message that is not a request (`Invalid Request`) or an empty batch (`Invalid Request: empty batch`), `-32602` for an unknown tool (`Unknown tool: NAME`) or parameters that are not a call (`Invalid params: no tool name`, `Invalid params: arguments must be an object`), and `-32700` for a line that is not JSON (`Parse error`, with `id` null). A message without `"jsonrpc":"2.0"` is `Invalid Request`, with its `id` echoed. A non-empty batch, a JSON array, is answered with an array of the answers, and an element that is not a request gets its own `Invalid Request`. A message without an `id` is a notification and gets no reply, whatever its method (`notifications/initialized`, `ping`, or an unknown name). Messages are one per line; diagnostics go to standard error. Before 0.3.0 the server reported version 0.0.0.

A `validate_shape` result with the shape outside the tolerance is not a failure: `isError` is `false`, `ok` is `true`, and `within` is `false`. An argument of the wrong JSON type, null included, is a usage error naming it and the type expected (`offset must be a number`; the types are `string`, `number`, `integer`, `boolean`, `array`, and `object`), checked before anything else, so on Linux it comes before the macOS message for `image`. An integer is a number, and a whole decimal such as `2.0` is an integer. An absent argument takes its default; unknown arguments are ignored.

A profile whose cut-out kind is `none` is refused in schema 0.4 and earlier: a file path fails every tool that takes a profile with error `profile` and the problem `cutout-none-refused`, and an id does not match any profile. In schema 0.5 it is valid, has no contour, and every tool that needs geometry fails with error `profile`.

| Tool | Arguments |
| --- | --- |
| `list_displays` | none |
| `get_reported_geometry` | none |
| `get_profile` | `profile` |
| `get_coverage` | `profile`, `display_mode` (such as `3024x1964`, at most 16384 px a side; the panel's own size when omitted) |
| `export_path` | `profile`, `format` (`svg`, `svg-path`, or `points`), `offset` (px; 0 when omitted) |
| `transform` | `points` (`[x, y]` pairs), `from`, `to`, and `display` (an id from `list_displays`) or `geometry` |
| `validate_shape` | `profile`; exactly one of `svg_or_path` or `image` (a picture's path, with `ink`, and optionally `ink_tolerance` and `region`, the last as `[x, y, width, height]`, whole numbers); `tolerance` (px; 0.5 when omitted), `space` (panel-px when omitted), and `display` or `geometry`, only with a space other than panel-px |

`tools/list` marks `format` required for `export_path`, and `points`, `from`, and `to` required for `transform`; no other tool has a required argument. A missing `format` is the usage error `format must be svg, svg-path, or points`, and a missing `from` is `from must be one of panel-px, framebuffer-px, display-pt, global-pt`, with `to` in its place for a missing `to`. A missing `points` is no points: the result has `"points": []`. A `transform` call with neither `display` nor `geometry` is the usage error `give a display id or a geometry`. With both, `geometry` is used and `display` is not looked up, so an id with no active display is not an error, as `--geometry` over `--display` on the command line.

A `geometry` object has `panelWidth`, `panelHeight`, `framebufferWidth`, `framebufferHeight` (pixels), `pointWidth`, `pointHeight` (points), and optionally `originX`, `originY`, the display's bottom-left corner in AppKit global points.

`validate_shape` reads SVG path data, or an SVG document's first `<path>`, with every path command including arcs, flattened to within 0.01 px. It clips the shape and the outline to the panel, then reports the largest distance between them, the largest per segment of the outline, and whether that is within the tolerance:

```
within: largest distance 0.498 px from synthetic-seed (tolerance 0.600)
  bottom 0.038 px
  corner-left 0.498 px
  corner-right 0.498 px
  side-left 0.000 px
  side-right 0.000 px
note: the profile's status is seed: this compares against an outline that is not authoritative
```

### A picture of the shape

`image` (`--image` on the command line) is a picture of the shape, such as a screenshot, and `ink` (`--ink`) the shape's colour as `RRGGBB`, in sRGB; a leading `#` is optional, case is ignored, and the result prints it in lower case. Reading a picture needs ImageIO, so it works on macOS only: on Linux `--image` and the `image` argument fail with a usage error, `reading a picture needs macOS (ImageIO)`, and every other part of `validate-shape` works. `ink`, `ink_tolerance` and `region` go with `image` only: with `svg_or_path` (`--path` or `--shape`) any of them is a usage error. `--ink-tolerance` is 16 when omitted, as `--help` says, and is accepted only with `--image`. A command line parse error, such as `--ink-tolerance abc`, is a usage error whose `message` carries the usage text. A negative value is written `--ink-tolerance=VALUE`, as in `--ink-tolerance=-5`; with a space, `-5` is read as another option. A relative path, for `image` or `--image`, resolves against the working directory of the process (for MCP, the server's), and a file error names only the file's base name. An `ink_tolerance` that is not a number is a usage error, as on the command line and as any argument of the wrong type is for the server. The arguments are checked before the file is opened, and the picture's size against `space` before it is decoded, so a bad `ink`, `ink_tolerance`, `tolerance` or `space` is a usage error (exit status 2) even when the file does not exist. A shape or picture in a space that needs a geometry, with neither `display` nor `geometry` given, gets the same usage error from the command line and the server. `display` or `geometry` with panel-px, which needs neither, is a usage error too (`display and geometry are for a space other than panel-px; leave them out for panel-px`), not ignored.

- **Colour.** The picture is converted to sRGB before anything is compared, so `ink` always means sRGB. A picture that declares no colour space is taken as sRGB. Colours outside sRGB's gamut are clipped. The result's `traced` says which colour space the file declared (`sourceColorSpace`: its name, its profile's name, or `untagged`), that it went through the sRGB conversion (`convertedToSRGB`, always `true`), and whether sRGB was assumed because the file declared nothing (`assumedSRGB`). Untagged is detected for a PNG, by its colour chunks (a palette PNG is judged by the same chunks, and its colour space is its palette's), and for a container with no profile, such as TIFF; a greyscale picture that declares nothing is untagged too, its levels read as sRGB grey. ImageIO gives a JPEG with no profile the sRGB profile, so such a JPEG is reported as sRGB, `assumedSRGB` is `false`, and the values are the same.
- **Which pixels.** Pixel (i, j) is the square [i, i+1) × [j, j+1) of `space`, with the picture's top-left at the space's origin: a full capture, or a strip anchored at the top. `space` is panel-px or framebuffer-px; the second needs `geometry` or `display`, and the picture may not be larger than the space. `region` (`--region X,Y,W,H`, picture pixels) limits what is traced; use it when something else of the same colour is on screen.
- **What is traced.** The outline of the largest connected area of ink; `traced.blobs` counts the areas found. `ink_tolerance` (`--ink-tolerance`, 16) is how far in 8-bit RGB units a colour may be from the ink and still count. The distance is Euclidean in 8-bit sRGB; the tolerance is 0 to 442, and fractions are allowed (`16.5`). Antialiased edges are placed to a fraction of a pixel by where their colour falls between the ink and the background, the most frequent other colour in the region. A solid background gives the best result. [`definition.md`](definition.md) has the rules.
- **Region.** `region` (`--region X,Y,W,H`; over MCP `[x, y, width, height]`) is whole pixels, with X and Y zero or more, W and H above zero, and no value above 1048576 (2^20); a larger value is a usage error, as is a region that leaves the picture.
- **Result.** The same document as for path data, with `traced`: `vertices`, `region` (`{x, y, width, height}`), `blobs`, `ink`, `inkTolerance`, `background`, `sourceColorSpace`, `convertedToSRGB`, and `assumedSRGB`. `sourceColorSpace` is the CoreGraphics constant name, such as `kCGColorSpaceDisplayP3`, or `untagged`. Numbers print with three decimals, except whole numbers such as the region's and `vertices`; `note` appears only for a seed profile. The keys to read are `within`, `maxDeviation`, `segments` (the largest distance per segment of the outline), and `traced.region`; [`recipes.md`](recipes.md) shows a real output.
- **No ink.** A picture with no pixel within the tolerance of the ink is a usage error (exit 2) that names the region and the nearest colour, such as `no pixel within 16 of 000000 in region 0,0,3024,80; nearest is 202020 at 32`. A check that must fail when nothing was drawn should treat any non-zero exit as failure.
- **No background.** Two more usage errors come from the background: `the whole region is within 441 of 000000: no background to compare` (every pixel counts as ink, so there is nothing to blend with), and `ink 000000 and background 808080 are closer than twice the tolerance 200` (ink and background are too close for a blend to be told from either).
- **Transparent background.** A picture whose background is transparent (more than half of the traced region fully transparent, or no opaque colour other than the ink) is a usage error (exit 2): `the background is transparent; flatten the picture onto a solid colour first`. Transparency is not read as coverage. Flatten the picture onto a solid colour that differs from the ink, then pass it again.

## Client configuration

Replace the paths with absolute paths on the machine.

Claude Code, from a terminal:

```sh
claude mcp add notched -- /path/to/notched/.build/release/notched-mcp --profiles /path/to/profiles
```

Or in a project's `.mcp.json`:

```json
{
  "mcpServers": {
    "notched": {
      "command": "/path/to/notched/.build/release/notched-mcp",
      "args": ["--profiles", "/path/to/profiles"]
    }
  }
}
```

Codex, in `~/.codex/config.toml`:

```toml
[mcp_servers.notched]
command = "/path/to/notched/.build/release/notched-mcp"
args = ["--profiles", "/path/to/profiles"]
```
