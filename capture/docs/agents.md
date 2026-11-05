# Agents

Coding agents and other programs can take screenshots and recordings through the running Notched app in two ways: the `notched` command line with `--json`, or `notched-mcp`, a Model Context Protocol server over standard input and output. Both send the same requests over the app's socket and return the same JSON. Neither needs Screen Recording permission; the app does the capturing.

The command line is the vendor-neutral path: any tool that can run a program and read JSON can use it, with no protocol support. The MCP server is for clients that speak MCP.

The person stays in charge. The first time a client asks to capture, record, or change a setting, the app asks Allow, Allow Once, or Deny, and keeps the answer in the config file's `[grants]` table, where Settings can revoke it. Every capture a client asks for shows a pill naming it. Neither the command line nor the MCP server holds permission of its own: even signed like the app, each needs a grant, because each acts for whoever runs it. See `cli.md` for how clients are identified.

## Command line

| MCP tool | Command | Result |
| --- | --- | --- |
| `capture` | `notched capture full\|region\|window [--rect X,Y,W,H \| --preset NAME \| --window ID] [--set key=value]... --json` | The files written and the notch copy's record |
| `record_start` | `notched record start [full\|region] [--rect … \| --preset …] --json` | The recording's path, once recording |
| `record_stop` | `notched record stop --json` | The recording's file and record, and where its notch copy will be (written after Stop) |
| `last_result` | `notched last --json` | The last capture's or recording's record |

Failures print `{"ok":false,"error":CODE,"message":TEXT}`, with CODE `unreachable` (the app is not running) or one of `permission`, `display`, `profile`, `capture`, `encoder`, `file`, `timeout`, and `usage`. Exit status: 0 ok, 1 failed, 2 usage, 3 the app is not running. `cli.md` lists every option and the records' fields.

```sh
notched capture region --preset top-half --no-clipboard --json
```

```json
{"clipboard":false,"display":1,"height":982,"kind":"screenshot","notch":{"applied":false,"mode":"3024x1964","reason":"no NotchAtlas profile for this display","refusal":"no-profile"},"notchPath":null,"ok":true,"path":"/Users/alex/Desktop/Notched-2026-11-04_11-20-31.png","rect":[0,0,3024,982],"scale":2,"width":3024}
```

## MCP server

The signed app bundle carries it at `Notched.app/Contents/Helpers/notched-mcp`, signed as `com.iamramtin.notched.mcp`, so its grant is kept across rebuilds. A copy built with `swift build` is signed ad hoc and needs granting again after every build.

The server speaks MCP protocol versions 2025-11-25, 2025-06-18, 2025-03-26, and 2024-11-05, agreeing on the client's version when it is one of these and the newest otherwise. It answers `initialize`, `ping`, `tools/list`, and `tools/call`. A tool's result is the command line's JSON as text content, and also as structured content from 2025-06-18 on; a failure is a tool error (`isError: true`) whose content is the failure JSON above. Arguments are checked before the app is asked, so a bad one is named without a round trip. Messages are one per line; diagnostics go to standard error.

| Tool | Arguments |
| --- | --- |
| `capture` | `target` (`full`, `region`, or `window`; `full` when omitted); for a region, `rect` `[x, y, width, height]` in the display's points from its top left, or `preset`, or neither for the person to choose on the overlay; for a window, `window` (an id), or nothing for the overlay; `settings`, an object of dotted keys to values as text |
| `record_start` | as `capture`, with `target` `full` or `region` |
| `record_stop` | none |
| `last_result` | none |

A capture that waits for the person (the overlay, or a delay) keeps the tool call open until it finishes, for up to 10 minutes.

## Client configuration

Replace the path with the app's location on the machine.

Claude Code, from a terminal:

```sh
claude mcp add notched -- /Applications/Notched.app/Contents/Helpers/notched-mcp
```

Or in a project's `.mcp.json`:

```json
{
  "mcpServers": {
    "notched": {
      "command": "/Applications/Notched.app/Contents/Helpers/notched-mcp"
    }
  }
}
```

Codex, in `~/.codex/config.toml`:

```toml
[mcp_servers.notched]
command = "/Applications/Notched.app/Contents/Helpers/notched-mcp"
```
