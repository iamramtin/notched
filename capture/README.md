# Mimeo

Mimeo is a menu bar app for screenshots and screen recordings on macOS, with a command-line client. On a Mac with a notch, it can also write a copy of each capture with the notch filled in as the panel shows it, using a measured outline from NotchAtlas.

Screen capture never sees the notch: a screenshot shows content the camera housing hides on the panel itself. Mimeo keeps the raw capture, and adds the filled-in copy only when the display's NotchAtlas profile is measured or better ([status](../atlas/docs/definition.md#status)). Otherwise it says why it did not.

Captures start from the menu, from global shortcuts (tap and hold, so one shortcut can take a screenshot when tapped and record when held), or from the `mimeo` command line: screenshots of the full display, a region or a window chosen on an overlay or given exactly, or the preset region after a delay; recordings of the full display or a region; and the last capture again.

## Quick start

Requires macOS 15 and Xcode 16 or later, or its Command Line Tools (Swift 6.0). Mimeo is distributed as source only: there's no notarised download, so the app is built and signed locally. Run these from the repository root.

1. Make a code-signing identity, once, as [`docs/signing.md`](docs/signing.md) shows. A self-signed certificate named `Mimeo Development` is enough.
2. Build the app and open it. It runs in the menu bar, with no Dock icon.

   ```sh
   cd capture/apps/Mimeo
   MIMEO_SIGN_IDENTITY="Mimeo Development" sh scripts/build-app.sh
   open build/Mimeo.app
   ```

3. Link the command line onto `PATH` (this assumes `~/.local/bin` is on it):

   ```sh
   mkdir -p ~/.local/bin
   ln -sf "$PWD/build/Mimeo.app/Contents/Helpers/mimeo" ~/.local/bin/mimeo
   ```

4. Take a screenshot of the top half of the display:

   ```sh
   mimeo capture region --preset top-half
   ```

   ```
   /Users/alex/Desktop/Mimeo-2026-11-04_11-20-31.png
   mimeo: no notch copy: no NotchAtlas profile for this display
   ```

   The first capture asks twice. Mimeo asks "Allow mimeo to use Mimeo?"; choose Allow, which it remembers. Then macOS asks for Screen Recording: turn Mimeo on in System Settings > Privacy & Security > Screen Recording, and run the command again.

Open at Login needs the app in `/Applications`. To keep it there, copy `build/Mimeo.app` to `/Applications` and link `/Applications/Mimeo.app/Contents/Helpers/mimeo` instead.

No measured profiles are published yet, so until a Mac has one, every capture on it is written plain and says why it has no notch copy, as above. NotchAtlas Measure makes one on the Mac being measured, in a session of about 90 minutes ([`../atlas/docs/measuring.md`](../atlas/docs/measuring.md)). Put it in `~/Library/Application Support/Mimeo/profiles` (the menu's Open Profiles Folder opens it); `mimeo status` then shows the profile's status, and the menu shows whether it is used.

## Common tasks

```sh
mimeo capture full                                    # the whole display
mimeo capture region                                  # draw a region on the overlay
mimeo capture window                                  # choose a window on the overlay
mimeo record start region --preset top-half --limit 10
mimeo record stop
mimeo last --json                                     # the last result, with any notch copy's path
mimeo config set output.folder ~/Shots
mimeo status                                          # permission, displays, profiles, and problems
```

Every command, its options, and its JSON are in [`docs/cli.md`](docs/cli.md); settings and shortcuts are in [`docs/configuration.md`](docs/configuration.md).

## The notch copy

Each screenshot is written as captured, as `name.png`. When `notch.copy` is on and the display's profile is measured or better, `name.notch.png` beside it has black drawn over each pixel in proportion to how much of it the cut-out covers, from the profile's coverage for the display mode. The copy's PNG Description holds a JSON record: the profile's id, digest, status, and error figures, the coverage raster's derivation, the drawing operation, and the display mode. Otherwise there is no copy, and the result says why (no profile, a profile below measured, another display, or a capture that misses the notch).

## Recordings

Recordings are H.264 (or HEVC, with `recording.codec`) in MP4, through ScreenCaptureKit's recording output. A region is recorded on whole points with even dimensions, trimming the last point on an odd side when the display's scale is odd, and a region larger than the codec's level allows (4096×2304 for H.264) is scaled down with its aspect ratio kept. The time shows in the menu bar while one runs; Stop Recording, or `recording.limit`, ends it. Mimeo's own windows, including the outline around a recorded region, are left out.

A recording gets its notch copy after it stops, under the same rule as a screenshot: `name.notch.mp4` is drawn from the plain `name.mp4`, frame by frame, and appears after Stop, in a time proportional to the recording's length that `mimeo-bench` measures (`docs/bench.md`). The plain file is never changed, and recording itself pays nothing for the copy. A recording scaled down to fit the codec gets no copy, since its pixels are no longer the panel's.

`mimeo-bench` measures ways of drawing the notch into recordings on a given Mac; see `docs/bench.md`.

## Modules

| Module | Platforms | Purpose |
| --- | --- | --- |
| `MimeoCore` | macOS, Linux | Decisions that need no screen: regions, recording sizes, file names, shortcuts, settings, the notch copy, and the app's protocol |
| `MimeoCapture` | macOS | Stills and recordings with ScreenCaptureKit, the notch copy, files, and the clipboard |
| `mimeo` | macOS, Linux | The command-line client, over the app's Unix socket |
| `mimeo-mcp` | macOS, Linux | The capture MCP server, over the app's Unix socket |
| `mimeo-bench` | macOS | Measures ways of recording with the notch drawn in; not shipped |

`apps/Mimeo` is the menu bar app, a package of its own.

## More

- [`docs/configuration.md`](docs/configuration.md): settings, their precedence, shortcuts, grants, and the mapping from Shot.
- [`docs/cli.md`](docs/cli.md): the command line, its exit status and results, the socket's protocol, and grants.
- [`docs/agents.md`](docs/agents.md): the command line and `mimeo-mcp` for agents, with Claude Code and Codex configuration.
- [`docs/signing.md`](docs/signing.md): the stable signing identity the app needs.
- [`docs/manual-checklist.md`](docs/manual-checklist.md): checks on hardware.
- [`docs/bench.md`](docs/bench.md): measuring recordings with the notch drawn in.

Tests: `swift test -c release` in `capture/`; the recording tests need Screen Recording for the terminal and skip without it.

Code is under Apache-2.0 (`LICENSE`).
