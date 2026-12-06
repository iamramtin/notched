# D4 notes (not for the repos)

These pages are written for the release that **ships them**: Notched 0.4.1 and Mimeo 0.3.0. They depend on the following, none of which exists on `main` yet:

| Page | Depends on | Roadmap row (D2) |
|---|---|---|
| notched `install.md` | `scripts/install.sh` (N1); `install.sh` inside the release archive | 11 |
| notched `swift.md` | only the existing API. `swift-screenshots.md` and `swift-products.md` are new split-outs of the current README | 6 |
| mimeo `install.md` | `scripts/install.sh` with `--app` and a signing-identity prompt (M1); `mimeo doctor` (M3) | 25 |
| mimeo `quickstart-tests.md` | `MimeoTesting` (0.4.0). The page carries a "planned" banner until then | 38 |
| mimeo `quickstart-ci.md` | `./mimeo.toml` as the default suite; `./mimeo-out/`; exit 5; `--format github`; `mimeo approve`; `--quiet` | 17, 19, 24, 40 |
| mimeo `quickstart-mcp.md` | `--allow` required (#55 item 6); the welcome window's Copy button includes `--allow` | 19 |

- No command here was run, because there is no Swift toolchain in this environment. All are listed in D9.
- Each page fits on one screen (171 to 211 words), with the happy path only and the details behind links or folds.
- The MCP page uses a generic `mcpServers` entry and names no client product.
