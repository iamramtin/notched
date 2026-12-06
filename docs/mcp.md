# MCP server

For anyone connecting an MCP client to Notched's geometry. The server is `notched mcp`, or the separate program `notched-mcp`; both are the same server over standard input and output. [`agents.md`](agents.md#mcp-server) has the protocol details, argument types, and errors.

## Start and check

```sh
notched mcp [--profiles DIR]...
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | notched mcp
```

The second line prints one JSON-RPC answer listing the tools, starting `{"id":1,"jsonrpc":"2.0","result":{"tools":[`. `--profiles` adds folders of profile files to the published ones. A tool's `profile` argument is a file path or a profile id; without one, the built-in display's most trusted profile is used. To try the tools on a Mac with no profile, pass `vectors/profile-synthetic-seed.json`.

## Tools

| Tool | Arguments |
|---|---|
| `list_displays` | none |
| `get_reported_geometry` | none |
| `get_profile` | `profile` |
| `get_coverage` | `profile`, `display_mode` (such as `3024x1964`; the panel's own size when omitted) |
| `export_path` | `profile`, `format` (`svg`, `svg-path`, or `points`), `offset` (px) |
| `transform` | `points`, `from`, `to`, and `display` or `geometry` |
| `validate_shape` | `profile`, and `svg_or_path` or `image` with `ink`; `tolerance` (px, 0.5) |

A shape outside the tolerance is a result, not an error: `within` is `false`.

## Client entry

Replace the path with the absolute path on the machine:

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

[`agents.md`](agents.md#client-configuration) has the same entry for clients configured from a terminal or a TOML file.
