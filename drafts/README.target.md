# Notched

The real outline of a MacBook's notch, in pixels, with a stated error. macOS reports only a rectangle. Notched publishes measured outlines as data, plus a Swift library, a command line, and an MCP server to use them.

> **Status: 0.5.** Published outlines: [coverage by model](docs/coverage.md). A Mac with no published outline falls back to the rectangle macOS reports, and every result says which it is.

## Quick start

```sh
brew install iamramtin/tap/notched
notched doctor
notched export --format svg > notch.svg
```

`doctor` names this Mac, its profile, how far to trust it, and the next step. `export` with no profile argument uses the built-in display's best profile.

## In a Swift app

```swift
// Package.swift
.package(url: "https://github.com/iamramtin/notched", from: "0.5.0")
// target dependency
.product(name: "Notched", package: "notched")
```

```swift
import Notched

let shape = ScreenShape(for: screen)
view.layer?.mask = shape.notchLayer(outset: 6)   // points, never nil
print(shape.trust)                               // systemReported, seed, or measured
```

On a Mac without a notch the path is empty. `ScreenShape.changes` reports display and mode changes. [Swift guide](docs/swift.md).

Notched needs no Screen Recording permission and makes no network requests.

## Docs

| Page | Covers |
|---|---|
| [Install](docs/install.md) | Homebrew, archive, source, removal |
| [Command line](docs/cli.md) | One recipe per command |
| [MCP server](docs/mcp.md) | Tools, and the entry for an MCP client |
| [Swift](docs/swift.md) | `ScreenShape`, screenshots, advanced products |
| [Check a Mac](docs/check-a-mac.md) | Compare this Mac's notch with its profile |
| [Contribute a profile](docs/contributing-profiles.md) | `notched report --contribute`, measuring |
| [Definition](docs/definition.md) | Schema, status ladder, error terms |

## Licence

Code: Apache-2.0. Profile data: CC0-1.0. [Security policy](SECURITY.md).
