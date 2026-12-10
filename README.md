<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/notched-dark.svg">
    <img src="docs/brand/notched.svg" width="112" alt="Notched icon: a display's notch traced by its measured outline">
  </picture>
</p>

# Notched

The real outline of a MacBook's notch, in pixels, with a stated error. macOS reports only a rectangle. Notched publishes measured outlines as data, plus a Swift library, a command line, and an MCP server to use them.

> **Status: 0.4.** One outline is published: a hand fit (a *seed*) of the MacBook Pro 14-inch (M5) panel, 3024 × 1964. Other Macs fall back to the rectangle macOS reports, and every result says which of the two it is. [Coverage by model](docs/coverage.md).

## Quick start

```sh
git clone https://github.com/iamramtin/notched && cd notched
swift build -c release
.build/release/notched doctor
# the edge check, once NotchFit is built (see below)
.build/release/notched check
```

`doctor` names this Mac, its profile, what that profile is good for, and the next step; it exits 4 when no profile matches. `check` ends the quick start: it opens NotchFit's edge check, which draws the profile's outline as a one-pixel line over the whole screen for a person to judge ([Check a profile](docs/check-a-profile.md)). It needs NotchFit built first, which a fresh clone does not have: without it `check` exits 1 and prints the build command. [Build NotchFit](docs/checking.md#build-notchfit) signs the app with a code-signing identity, named by `NOTCHED_SIGN_IDENTITY`, and the page says how to make one. Requires macOS 13 and Swift 6.0 (Xcode 16 or its Command Line Tools). [Install](docs/install.md) puts `notched` on the `PATH` or uses the release archive.

## In a Swift app

```swift
// Package.swift: ScreenShape ships in 0.5.0; until it is tagged, use branch: "main"
.package(url: "https://github.com/iamramtin/notched", from: "0.5.0")
// target dependency
.product(name: "Notched", package: "notched")
```

```swift
import AppKit
import Notched

@MainActor func maskNotch(_ view: NSView) {
  let shape = ScreenShape(for: view.window?.screen ?? NSScreen.main!)  // points, never nil
  view.layer?.mask = shape.cutoutLayer(outset: 6)
  print(shape.trust)  // systemReported, seed, or measured
}
```

On a screen without a notch the path is empty. `ScreenShape.changes` reports display and mode changes. [Swift guide](docs/swift.md).

Notched needs no Screen Recording permission and makes no network requests.

## Docs

| Page | Covers |
|---|---|
| [Install](docs/install.md) | Source, release archive, `PATH`, removal |
| [Command line](docs/cli.md) | One recipe per command |
| [MCP server](docs/mcp.md) | Tools, and the entry for an MCP client |
| [Swift](docs/swift.md) | `ScreenShape`, screenshots, the other products |
| [Check a Mac](docs/check-a-mac.md) | This Mac's notch, its profile, and making one |
| [Check a profile](docs/check-a-profile.md) | The edge check: a profile's outline over the real screen |
| [Contribute a profile](docs/contributing-profiles.md) | Measure a panel and send the result |
| [Definition](docs/definition.md) | Schema, status ladder, error terms |

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

## Licence

Code: Apache-2.0 ([`LICENSE`](LICENSE)). Profiles, records, the model catalogue, and test vectors: CC0-1.0 ([`LICENSE-DATA`](LICENSE-DATA)). The catalogue quotes short passages of Apple Support pages for citation; quoted text stays Apple's.
