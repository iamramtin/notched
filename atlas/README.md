# NotchAtlas

Measured, versioned geometry for display cut-outs (the notch on recent MacBook displays): a profile format, measurement and reduction tools, a geometry library, and a design-geometry library.

Status: early development. No measured profiles are published yet.

## Modules

| Module | Platforms | Purpose |
|---|---|---|
| `NotchAtlasCore` | macOS, Linux | Profiles, canonical serialisation, transforms, derived geometry |
| `NotchAtlasDesign` | macOS, Linux | Offsets, clearance, rings, unions, morphs, fits |
| `NotchAtlasMac` | macOS | Display identification |
| `NotchAtlasSwiftUI` | macOS | SwiftUI adapters |
| `NotchAtlasAppKit` | macOS | `CGPath` and `CAShapeLayer` adapters |
| `notchatlas` | macOS, Linux | Command-line tool |

Reading geometry never requires Screen Recording or microphone permission.

## Build

Requires Swift 6.0 or later.

```sh
swift build
swift test
```

On Linux, the package contains only the portable modules and the command-line tool.

## Licences

- Code: Apache-2.0 (`LICENSE`).
- Profiles and test vectors: CC0-1.0 (`LICENSE-DATA`).
