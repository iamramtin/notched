# notched

Monorepo for two macOS projects, each kept self-contained in its own directory so it can be split into a separate repository.

| Directory | Project | Licence |
|---|---|---|
| `atlas/` | NotchAtlas: measured display cut-out geometry, measurement tools, and geometry libraries | Apache-2.0 (code), CC0-1.0 (data) |
| `capture/` | Notched: a menu bar screenshot and recording app with a command-line client, built on NotchAtlas | Apache-2.0 |

`capture/` depends on `atlas/` by path, and only on its `NotchAtlasCore` and `NotchAtlasMac` libraries; `atlas/` never depends on `capture/`.

## Continuous integration

Workflows in `.github/workflows/` run per project, filtered by path.
