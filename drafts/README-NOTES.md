# D3 notes (not for the repos)

These README drafts were written in a cloud container with no Swift toolchain, so **no command below was run**. "In source" means the command or flag exists on `main` (Notched `052dc74`, Mimeo `c03306c`). "Proposed" means it does not exist yet.

| File | Command | State | Evidence |
|---|---|---|---|
| notched today | `git clone … && cd notched` | unverified | public repo |
| notched today | `swift build -c release` | unverified | current README Install; CI green on `052dc74` |
| notched today | `.build/release/notched identify` | unverified | `Identify` subcommand, `NotchedCommand.swift:24` |
| notched today | Swift snippet: `Notch.builtIn(allowSeed:)`, `status`, `screenRect(padding:)` | unverified | current README lines 296–303 use the same calls |
| notched target | `brew install iamramtin/tap/notched` | **proposed** | no tap exists |
| notched target | `notched doctor` | **proposed** (N2) | not in the subcommand list |
| notched target | `notched export --format svg` with no profile argument | **proposed** | today `export` requires a profile file (`NotchedCommand.swift:507`) |
| notched target | `import Notched`, `ScreenShape` | **proposed** (D6) | no umbrella product |
| mimeo today | `swift run -c release mimeo compare docs/examples/card-moved.png docs/examples/card.png --out /tmp/mimeo-demo` | unverified | files in `docs/examples/`; README line 227 uses the same form |
| mimeo today | `open /tmp/mimeo-demo/report.html` | unverified | README line 237: `report.html` is written into `--out` |
| mimeo target | `brew install iamramtin/tap/mimeo` | **proposed** | no tap, no cask |
| mimeo target | `mimeo compare new.png reference.png` writing `./mimeo-out/compare/` | **proposed** (#52 fix) | today's default output is beside the input and works once |
| mimeo target | exit status 5 | **proposed** (#55 item 5) | today exit 4 covers both cases |
| mimeo target | `mimeo doctor`; `MimeoTesting`; `expectSnapshot`; `options.notch` | **proposed** (M3, D6) | none of these exist |

## Word counts (body, headings included, code excluded)

Measured with the script in D9 §3: all four are under 400 words, and each quick start has 3 commands.

## Public-text rules applied

- No first- or second-person pronouns. No "agent", "AI" or "audit". Tosh is not named. Mimeo names Notched only as its outline source.
- Notched states its data status in the first screen (one seed).
- Mimeo makes no "notch-accurate" claim. The draft's earlier line "Nothing leaves the Mac" is reworded to name MCP previews.
- Links point at the proposed doc layout (brief 2.11). Pages that do not exist yet: Notched `docs/install.md`, `cli.md`, `mcp.md`, `swift.md`, `check-a-mac.md`; Mimeo `docs/install.md`, `quickstart-*.md`, `capture.md`, `reference/cli.md`, `explain/metrics.md`. D4 drafts the install pages and quick starts.
- The today variant for Mimeo works only once the repo is visible. Until then the clone needs access.

## Before and after

| | Notched | Mimeo |
|---|---|---|
| README words | 3,602 → under 400 | 3,686 → under 400 |
| Commands to first output | 9 (install) + more → 3 | about 6 → 3 |
| Swift entry | line 278 → second section | none → second section (target) |
