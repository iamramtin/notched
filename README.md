# notched

Two macOS projects about the notch on recent MacBook displays: NotchAtlas measures its real outline, and Notched uses that outline to show captures as the panel shows them.

macOS reports the notch only as a rectangle, and screen capture never sees it, so a screenshot shows content the panel itself hides. NotchAtlas replaces the rectangle with a measured outline that carries a stated error and a status saying how far to trust it. Notched keeps every capture as taken and, when a measured outline exists, writes a copy beside it with the notch filled in.

| Directory | Project | Licence |
|---|---|---|
| [`atlas/`](atlas/README.md) | NotchAtlas: the profile format, measurement and reduction tools, NotchAtlas Measure, geometry libraries, a command line, and an MCP server | Apache-2.0 (code), CC0-1.0 (data) |
| [`capture/`](capture/README.md) | Notched: a menu bar screenshot and recording app, with a command line and an MCP server | Apache-2.0 |

No measured profiles are published yet. NotchAtlas Measure makes one on the Mac being measured, in a session of about 90 minutes, with no camera ([`atlas/docs/measuring.md`](atlas/docs/measuring.md)), and [`atlas/docs/contributing-profiles.md`](atlas/docs/contributing-profiles.md) covers submitting it.

Both projects are distributed as source only and build with Swift 6.0 or later (Xcode 16 or its Command Line Tools on macOS). Notched and NotchAtlas Measure need macOS 15, the NotchAtlas libraries and command line need macOS 13, and the portable modules and command line also build on Linux. Each project is self-contained so it can be split into a separate repository: `capture/` depends on `atlas/` by path, and only on its `NotchAtlasCore` and `NotchAtlasMac` libraries, and `atlas/` never depends on `capture/`.

## Where profiles live

| Place | Holds |
|---|---|
| `atlas/profiles/` | Published profiles, `measured` or better |
| `~/Library/Application Support/NotchAtlas Measure` | Measure's seeds and session trial logs |
| `~/Library/Application Support/Notched/profiles` | The profiles Notched uses; the most trusted one for a display wins |
| `--profiles DIR` | Any folder `notchatlas identify` and `notchatlas-mcp` should search |

## Continuous integration

Workflows in `.github/workflows/` run per project, filtered by path: the portable modules on Linux in a `swift:6.0` container, and everything on macOS.
