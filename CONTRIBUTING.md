# Contributing

Notched is a Swift package, with Notched Measure as a package of its own in `apps/Measure`. It builds with Swift 6.0 or later (Xcode 16 or its Command Line Tools on macOS); the portable modules and the command line also build on Linux. The samples in `Examples` are a package of their own too. Format with `swift format format -i -r Sources Tests Examples`; `swift format lint --strict -r Sources Tests apps Examples` must print nothing.

## Tests

Continuous integration runs the test suite in release builds on Linux and macOS. Release builds run the synthetic measurement tests about 100 times faster than debug builds. To run it locally, on macOS (the first three lines) and in the `swift:6.0` container (the last):

```sh
swift test -c release
swift test --package-path Examples -c release
(cd apps/Measure && swift build -c release)
docker run --rm -v "$PWD":/src:ro swift:6.0 bash -c 'cp -r /src /tmp/a && cd /tmp/a && rm -rf .build && swift test -c release'
```

Every test passes on both. The `Examples` tests run `mask-png` on a generated image and render NotchHalo's view offscreen; with `NOTCHED_SNAPSHOTS=DIR` set they save those images in `DIR` to look at. The README and design guide's Swift programs are type-checked against the built modules, and every command in `docs/recipes.md` is run and its output compared with the page. Four tests are skipped unless `NOTCHED_SHOT_MASK` is set (see the hardware checks). The typed-space tests run `swiftc -typecheck` against the modules the build just made, so they need `swiftc` on the path.

## Signing Notched Measure

`apps/Measure/scripts/build-app.sh` signs the app with a stable identity and the Hardened Runtime. It never signs ad hoc: an ad-hoc signature changes with every build, and macOS keys its per-app settings to the signature. The app needs no permissions: it draws on the screen and reads display facts, and never captures the screen.

Use an Apple Development certificate if there is one. Otherwise create a self-signed one:

1. Open Keychain Access, then Keychain Access > Certificate Assistant > Create a Certificate.
2. Name it (for example `Notched Development`), choose Identity Type "Self-Signed Root" and Certificate Type "Code Signing", and create it.
3. Check that it is listed:

   ```sh
   security find-identity -v -p codesigning
   ```

Then build and open the app:

```sh
cd apps/Measure
NOTCHED_SIGN_IDENTITY="Notched Development" sh scripts/build-app.sh
open "build/Notched Measure.app"
```

The script refuses to run without `NOTCHED_SIGN_IDENTITY`.

## Checks on hardware

The checks below need a Mac with a notch.

### Command line and reduction

| Check | Command | Expected |
| --- | --- | --- |
| Display identification needs no permission | Revoke Screen Recording for the terminal, then `notched identify --json` | Exit 0; the built-in display with `modelIdentifier`, the native panel size, `"native": true` at the default mode, and a `reportedNotch` with `y` 0 |
| Identification in a scaled mode | Choose another size in System Settings > Displays, then `notched identify --json` | The same `key`; `mode` shows the new framebuffer size and `"native": false` |
| External display | Connect one, then `notched identify` | A second entry with `modelIdentifier` `external` and no `reportedNotch` |
| 16-bit TIFF from a camera | Convert a RAW photo to 16-bit TIFF, reduce a session with it | The photo is read, or refused with a `file` error naming the problem |
| JPEG refused | List a camera JPEG in a session's `photos`, then `notched reduce` | Exit 1, error `file`, message naming tone curves |
| Shot mask checks | `NOTCHED_SHOT_MASK=<path to a Shot mask file> swift test -c release --filter savedM` | The four mask tests run and pass on the Mac the mask was made for |

### Measure app

Build it signed (see Signing Notched Measure), then on the built-in display at its default size:

| Check | How | Expected |
| --- | --- | --- |
| The app needs no permission | Open it with Screen Recording revoked | The Display section shows the model, panel, mode, reported notch, and colour profile, with no prompt |
| A scaled mode is refused | Choose another size in System Settings > Displays | The Display section explains why; Run probe and Start a session are disabled |
| Probe | Run probe; read the explanation, press →; find the practice dot, press →; answer each question | The asked pixel blinks at the notch, at the top of the screen, with a steady amber line beside it, away from the notch; a seed is saved; the Measure tab names it |
| Probe not finished | Press Return before the last question | Nothing is saved; the screen says Return saves once the last question is answered |
| Probe refused | Answer N to every question, then Return at the end | The finished screen and the message say only 0 of N edges were placed; no seed is saved; `<display>.probe.json` holds the answers |
| Seed checked | Import a Shot mask with one row's edge moved 10 px | Refused, naming the row and side |
| Session introduction | Start a session | A short start screen, then "Close one eye", then the ring, one screen each, Return to go on; before the first picture of each kind, a card describes it and its keys |
| Reflection alignment works on this display | At the ring, close one eye and find its reflection | The open eye's reflection can be placed inside the ring; Return starts the block |
| The question during trials | During any trial; then press a key that does not answer it | One line near the bottom edge asks this trial's question and names its keys; the wrong key brightens it and names the right keys |
| Rendered edges move smoothly in 1/16 px steps | During vernier trials, watch the lower edge across several trials | It appears at many positions, with no visible jumps of a whole pixel or more between neighbouring trials |
| Grey matching trials | During matching trials | Two small dots on an even grey background; nothing else lit |
| Pause and resume | P during a trial, then Return | The answers so far are kept; "Close one eye" and the ring return before trials resume |
| Live estimate | Finish a block | The contour, interval bars, and the reported rectangle appear; Continue starts the next block's alignment |
| Report and export | Finish the session | The report shows status, width, centre, segment bounds, calibration, and checks; Export profile writes a profile that `notched validate` accepts |
| Session length and comfort | A full session, V0 trials included | About 90 minutes in eight blocks; blocks short enough to keep attention; note anything uncomfortable |
| Stripe layout | Photograph a white area of the panel through a macro lens or a magnifier, or ask the manufacturer | Vertical stripes, red, green, blue from left to right, each lit over most of its width; record any difference, since sessions assume this layout (UNVERIFIED) |
| Subpixel cuts light single colours | During a calibration trial, look at the virtual housing's edge through a magnifier | Across the stripes, whole stripes are dark on the housing's side and fully lit on the other; no stripe is dimmed |

### Design geometry

| Check | How | Expected |
| --- | --- | --- |
| Preview of a seed | Save a seed with the Measure app's probe, then `notched design "<seed file>" --offsets=-4,4,8,16,32 --ring 2,6 --disc X,Y,10 --fit --svg preview.svg`, with X the notch's centre and Y a few px below it | Offsets follow the outline; the two methods agree within 0.05 px; the status line says seed, not authoritative |
| Adapters on screen | Draw a `DesignShape` in a SwiftUI view and a `CAShapeLayer(path:)` in an AppKit view over the notch's frame | Both shapes line up with the preview; the AppKit one is not upside down |

### Agents

| Check | How | Expected |
| --- | --- | --- |
| The MCP server needs no permission | Revoke Screen Recording for the terminal and the agent, then call `list_displays` | The built-in display with its reported notch, and no prompt |
| Claude Code | Add the server as `docs/agents.md` shows, then ask for the built-in display's profile and an export at 4 px | The agent lists the six tools, calls `get_profile` and `export_path`, and reports the status with each result |
| Codex | Add the server to `~/.codex/config.toml` as `docs/agents.md` shows, then ask the same | As for Claude Code |

UNVERIFIED: any reduction of real photographs or of a real observer's judgements. The synthetic tests check the algorithms against their own forward models only.
