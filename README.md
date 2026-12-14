<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/notched-dark.svg">
    <img src="docs/brand/notched.svg" width="112" alt="Notched icon: a display's notch traced by its measured outline">
  </picture>
</p>

# Notched

The geometry source for the top edge of a Mac's display: whether the display has a cut-out (a notch, a hole, or none), the cut-out's outline in pixels, and the panel's rounded corners. macOS reports only a rectangle and no corners. Each answer states its error and how far it can be trusted (`systemReported`, `seed`, or `measured`). Notched publishes outlines as data, plus a Swift library, a command line, and an MCP server to use them.

> **Status: 0.4.0 is the latest tag; main is 0.5.0 in progress.** One outline is published: a hand fit (a *seed*) of the MacBook Pro 14-inch (M5) panel, 3024 × 1964. No published profile states panel corners yet, and no catalogued model is stated to have no cut-out. Schema 0.5 (panel corners, `none` profiles), `ScreenShape`, and holes on the top edge or inside the panel are built and tested on synthetic vectors. Other Macs fall back to the rectangle macOS reports, and every result says which it is. [Coverage by model](docs/coverage.md).

## Quick start

```sh
git clone https://github.com/iamramtin/notched && cd notched
swift build -c release
.build/release/notched doctor
```

`doctor` names this Mac, its profile, what that profile is good for, and the next step; it exits 4 when no profile matches, and 0 for a model the catalogue states has no cut-out. Requires macOS 13 and Swift 6.0 (Xcode 16 or its Command Line Tools). [Install](docs/install.md) puts `notched` on the `PATH` or uses the release archive.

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
| [Contribute a profile](docs/contributing-profiles.md) | Measure a panel and send the result |
| [Definition](docs/definition.md) | Schema, status ladder, error terms |
| [Target and verdict](docs/product/README.md) | Where Notched is going, and the audit against it |

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

## Licence

Code: Apache-2.0 ([`LICENSE`](LICENSE)). Profiles, records, the model catalogue, and test vectors: CC0-1.0 ([`LICENSE-DATA`](LICENSE-DATA)). The catalogue quotes short passages of Apple Support pages for citation; quoted text stays Apple's.
