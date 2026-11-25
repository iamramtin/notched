# Agents

Coding agents and other programs can use Notched in two ways: the `notched` command line with `--json`, or `notched-mcp`, a Model Context Protocol server over standard input and output. Both give the same JSON, byte for byte, because both call the same operations. Neither captures the screen, so neither needs Screen Recording permission.

The command line is the vendor-neutral path: any tool that can run a program and read JSON can use it, with no protocol support. The MCP server is for clients that speak MCP.

Every result that comes from a profile carries its `status` and `authoritative` flag. Only `measured` or better may be presented as the real outline; a `seed` stays a seed through every operation.

## Command line

| MCP tool | Command | Result |
| --- | --- | --- |
| `list_displays` | `notched identify --json [--profiles DIR]` | The active displays and their matching profiles, published or in the directories, most trusted first (macOS only) |
| `get_profile` | `notched show PROFILE --json` | A profile's key, status, error figures, shape, and methods |
| `get_coverage` | `notched export PROFILE --format coverage [--mode WxH]` | Each framebuffer pixel's covered fraction for a display mode |
| `export_path` | `notched export PROFILE --format svg\|svg-path\|points [--offset=PX] --json` | The outline, optionally offset, with its derivation record |
| `transform` | `notched transform --from SPACE --to SPACE (--display ID \| --geometry G) --json X,Y...` | Points moved between panel-px, framebuffer-px, display-pt, and global-pt |
| `validate_shape` | `notched validate-shape PROFILE (--path D \| --shape FILE) [--tolerance PX] --json` | How far a drawn shape departs from the outline |

Failures print `{"ok": false, "error": CODE, "message": TEXT}`, with CODE one of `permission`, `display`, `profile`, `file`, `timeout`, or `usage`. Exit status: 0 ok, 1 failed, 2 usage. `validate-shape` also exits 1 when the shape is outside the tolerance.

```sh
notched transform --from panel-px --to global-pt --geometry 3024x1964,3024x1964,1512x982 --json 1328,0 1696,64
```

```json
{"from":"panel-px","geometry":{"framebufferHeight":1964,"framebufferWidth":3024,"originX":0.000,"originY":0.000,"panelHeight":1964,"panelWidth":3024,"pointHeight":982.000,"pointWidth":1512.000},"ok":true,"points":[[664.000,982.000],[848.000,950.000]],"to":"global-pt"}
```

## MCP server

Build it with the package (`swift build -c release`); the binary is `.build/release/notched-mcp`.

```sh
notched-mcp [--profiles DIR]...
```

`--profiles` names directories of profile files, such as Mimeo's `~/Library/Application Support/Mimeo/profiles`, searched with the profiles published with Notched. Tools take a `profile` argument, either a file path or a profile id among those; without one they use the built-in display's most trusted profile among them. With no profile for the display yet, pass `profile` as the path to `vectors/profile-synthetic-seed.json` to try the tools.

To check the server answers:

```sh
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | notched-mcp
```

The server speaks MCP protocol versions 2025-11-25, 2025-06-18, 2025-03-26, and 2024-11-05, agreeing on the client's version when it is one of these and the newest otherwise. It answers `initialize`, `ping`, `tools/list`, and `tools/call`. A tool's result is its JSON document as text content, and also as structured content from 2025-06-18 on. A failure is a tool error (`isError: true`) whose content is the failure JSON above. Messages are one per line; diagnostics go to standard error. Before 0.3.0 the server reported version 0.0.0.

| Tool | Arguments |
| --- | --- |
| `list_displays` | none |
| `get_profile` | `profile` |
| `get_coverage` | `profile`, `display_mode` (such as `3024x1964`; the panel's own size when omitted) |
| `export_path` | `profile`, `format` (`svg`, `svg-path`, or `points`), `offset` (px; 0 when omitted) |
| `transform` | `points` (`[x, y]` pairs), `from`, `to`, and `display` (an id from `list_displays`) or `geometry` |
| `validate_shape` | `profile`, `svg_or_path`, `tolerance` (px; 0.5 when omitted), `space` (panel-px when omitted), and `display` or `geometry` for a shape outside panel pixels |

A `geometry` object has `panelWidth`, `panelHeight`, `framebufferWidth`, `framebufferHeight` (pixels), `pointWidth`, `pointHeight` (points), and optionally `originX`, `originY`, the display's bottom-left corner in AppKit global points.

`validate_shape` reads SVG path data, or an SVG document's first `<path>`, with every path command including arcs, flattened to within 0.01 px. It clips the shape and the outline to the panel, then reports the largest distance between them, the largest per segment of the outline, and whether that is within the tolerance:

```
within: largest distance 0.498 px from synthetic-seed (tolerance 0.600)
  bottom 0.038 px
  corner-left 0.498 px
  corner-right 0.498 px
  side-left 0.000 px
  side-right 0.000 px
note: the profile's status is seed: this compares against an outline that is not authoritative
```

## Client configuration

Replace the paths with absolute paths on the machine.

Claude Code, from a terminal:

```sh
claude mcp add notched -- /path/to/notched/.build/release/notched-mcp --profiles /path/to/profiles
```

Or in a project's `.mcp.json`:

```json
{
  "mcpServers": {
    "notched": {
      "command": "/path/to/notched/.build/release/notched-mcp",
      "args": ["--profiles", "/path/to/profiles"]
    }
  }
}
```

Codex, in `~/.codex/config.toml`:

```toml
[mcp_servers.notched]
command = "/path/to/notched/.build/release/notched-mcp"
args = ["--profiles", "/path/to/profiles"]
```
