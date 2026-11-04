# Notched

Notched is a menu bar app for screenshots and screen recordings on macOS, with a command-line client. On a Mac with a notch, it can also write a copy of each capture with the notch filled in as the panel shows it, using a measured outline from NotchAtlas.

Screen capture never sees the notch: a screenshot shows content the camera housing hides on the panel itself. Notched keeps the raw capture, and adds the filled-in copy only when the display's NotchAtlas profile is measured or better. Otherwise it says why it did not.

Capture is not available yet: the package holds the app shell, its signing, and the command-line client's frame.

## Quick start

Requires macOS 15 and Swift 6.0 or later. The package depends on `../atlas` by path.

```sh
cd capture
swift build
swift test -c release
```

To build the signed app, see `docs/signing.md`.

## Modules

| Module | Platforms | Purpose |
| --- | --- | --- |
| `NotchedCore` | macOS, Linux | Decisions that need no screen |
| `NotchedCapture` | macOS | Capture with ScreenCaptureKit |
| `notched` | macOS, Linux | The command-line client |

`apps/Notched` is the menu bar app, a package of its own.

## More

- `docs/signing.md`: the stable signing identity the app needs.
- `docs/manual-checklist.md`: checks on hardware.

Code is under Apache-2.0 (`LICENSE`).
