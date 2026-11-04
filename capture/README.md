# Notched

Notched is a menu bar app for screenshots and screen recordings on macOS, with a command-line client. On a Mac with a notch, it can also write a copy of each capture with the notch filled in as the panel shows it, using a measured outline from NotchAtlas.

Screen capture never sees the notch: a screenshot shows content the camera housing hides on the panel itself. Notched keeps the raw capture, and adds the filled-in copy only when the display's NotchAtlas profile is measured or better. Otherwise it says why it did not.

Screenshots work from the menu: the full display, a region or a window chosen on an overlay, the preset region after a delay, and the last capture again. Recording, shortcuts, and the command-line client are not available yet.

## Quick start

Requires macOS 15 and Swift 6.0 or later. The package depends on `../atlas` by path.

```sh
cd capture
swift build
swift test -c release
```

To build the signed app, see `docs/signing.md`. Put NotchAtlas profiles in `~/Library/Application Support/Notched/profiles`; the menu shows whether the built-in display's profile is used.

## The notch copy

Each screenshot is written as captured, as `name.png`. When `notch.copy` is on and the display's profile is measured or better, `name.notch.png` beside it has black drawn over each pixel in proportion to how much of it the cut-out covers, from the profile's coverage for the display mode. The copy's PNG Description holds a JSON record: the profile's id, digest, status, and error figures, the coverage raster's derivation, the drawing operation, and the display mode. Otherwise there is no copy, and the result says why (no profile, a profile below measured, another display, or a capture that misses the notch).

## Modules

| Module | Platforms | Purpose |
| --- | --- | --- |
| `NotchedCore` | macOS, Linux | Decisions that need no screen: regions, recording sizes, file names, shortcuts, settings, the notch copy, and the app's protocol |
| `NotchedCapture` | macOS | Stills with ScreenCaptureKit, the notch copy, files, and the clipboard |
| `notched` | macOS, Linux | The command-line client |

`apps/Notched` is the menu bar app, a package of its own.

## More

- `docs/configuration.md`: settings, their precedence, shortcuts, and the mapping from Shot.
- `docs/signing.md`: the stable signing identity the app needs.
- `docs/manual-checklist.md`: checks on hardware.

Code is under Apache-2.0 (`LICENSE`).
