# Notched

The real outline of a MacBook's notch, in pixels, with a stated error. macOS reports only a rectangle. Notched publishes measured outlines as data, plus a Swift library, a command line, and an MCP server to use them.

> **Status: 0.4.** One outline is published: a hand fit (a *seed*) of the MacBook Pro 14-inch (M5) panel, 3024 × 1964. Other Macs fall back to the rectangle macOS reports, and every result says which of the two it is. [Coverage by model](docs/coverage.md).

## Quick start

```sh
git clone https://github.com/iamramtin/notched && cd notched
swift build -c release
.build/release/notched identify
```

`identify` lists each display, the notch macOS reports, and any published profile for it. Requires macOS 13 and Swift 6.0 (Xcode 16 or its Command Line Tools). [Install](docs/install.md) puts `notched` on the `PATH` or uses the release archive.

## In a Swift app

```swift
// Package.swift
.package(url: "https://github.com/iamramtin/notched", from: "0.4.0")
// target dependency
.product(name: "NotchedMac", package: "notched")
```

```swift
import NotchedMac

if let notch = Notch.builtIn(allowSeed: true) {
  print(notch.status)                    // measured, seed, or reported
  let frame = notch.screenRect(padding: 64)  // AppKit points, for a window over the notch
}
```

`nil` means no built-in display with a notch is active. [Swift guide](docs/swift.md).

Notched needs no Screen Recording permission and makes no network requests.

## Docs

| Page | Covers |
|---|---|
| [Install](docs/install.md) | Release archive, `PATH`, removal |
| [Command line](docs/cli.md) | One recipe per command |
| [MCP server](docs/mcp.md) | Tools, and the entry for an MCP client |
| [Swift](docs/swift.md) | Products, `Notch`, screenshots |
| [Check a Mac](docs/check-a-mac.md) | Compare this Mac's notch with its profile |
| [Contribute a profile](docs/contributing-profiles.md) | Measure a panel and send the result |
| [Definition](docs/definition.md) | Schema, status ladder, error terms |

## Licence

Code: Apache-2.0. Profile data: CC0-1.0. [Security policy](SECURITY.md).
