# The notched command line

`notched` asks the running Notched app for screenshots and recordings over the app's Unix socket, and prints what was written. The app does the capturing, so the command line needs no Screen Recording permission of its own.

The signed app bundle carries it at `Notched.app/Contents/Helpers/notched`, signed with the app's identity. Link it onto `PATH`, from `capture/apps/Notched`:

```sh
mkdir -p ~/.local/bin
ln -sf "$PWD/build/Notched.app/Contents/Helpers/notched" ~/.local/bin/notched
```

A `notched` built with `swift build` alone is signed ad hoc, so the app asks before it may capture (see Grants below).

## Commands

```sh
notched capture full
notched capture region --rect 0,0,800,600       # points from the display's top left
notched capture region --preset top-half
notched capture region                          # choose on the overlay
notched capture window --window 4242            # a window id
notched capture window                          # choose on the overlay
notched record start [full|region] [--rect … | --preset …] [--fps 30] [--codec hevc] [--limit 60]
notched record stop
notched status
notched config get [key]
notched config set key value
notched last
```

A window id is the window's CGWindowID. These list the windows on screen with their ids and owners:

```sh
swift -e 'import CoreGraphics
for w in CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]] where w["kCGWindowLayer"] as? Int == 0 { print(w["kCGWindowNumber"]!, w["kCGWindowOwnerName"]!) }'
```

Every command takes `--json`. Captures and recordings take these settings for the one request, as the command-line layer above the config file and the environment:

| Option | Setting |
| --- | --- |
| `--display main\|pointer\|ID` | `capture.display` |
| `--delay S` | `capture.delay`, or `recording.delay` for `record start` |
| `--folder PATH` | `output.folder`; `~` and relative paths are resolved where the command runs |
| `--template T` | `output.template` |
| `--[no-]clipboard`, `--[no-]save`, `--[no-]open` | `output.clipboard`, `output.save`, `output.open` |
| `--[no-]cursor` | `capture.cursor`, or `recording.cursor` for `record start` |
| `--set key=value` | any setting, repeatable |

A capture prints each file it wrote, one per line: `name.png`, then `name.notch.png` when there is a notch copy. When the display's profile would not give a copy, the reason goes to standard error. `record start` returns once recording, printing `recording to PATH`; `record stop` prints the file.

## Exit status

| Status | Meaning |
| --- | --- |
| 0 | Done |
| 1 | The app reported a failure, such as a permission refused, a busy app, or `last` with nothing captured yet |
| 2 | Usage: an unknown command or option, or a value out of range, checked before the app is asked |
| 3 | The app is not running: nothing is listening on the socket |

With `--json`, a failure, a usage error included, also prints `{"ok":false,"error":CODE,"message":TEXT}`, where `CODE` is `unreachable` or one of `permission`, `display`, `profile`, `capture`, `encoder`, `file`, `timeout`, and `usage`.

## Results

`capture`, `record stop`, and `last` return the capture's record:

```json
{"clipboard":true,"display":1,"height":1964,"kind":"screenshot","notch":{"applied":false,"mode":"3024x1964","reason":"the display's profile is seed; the notch is filled in only from a profile measured or better","refusal":"not-authoritative"},"notchPath":null,"ok":true,"path":"/Users/alex/Desktop/Notched-2026-11-04_11-20-31.png","rect":[0,0,3024,1964],"scale":2,"width":3024}
```

A recording's record has `"kind":"recording"`, with `seconds`, `frames`, `bytes`, `codec`, `fps`, and `scaled` in place of `scale`. Its notch copy is written after Stop, so `record stop` returns at once with `notchPath` naming where the copy will be and `notch.written` false; `last` shows `notch.written` true once the file is complete. If the copy fails, `last` shows `notchPath` null and the refusal `failed` with the reason; the plain recording stands either way. When the recording ended before Stop (the system's recording indicator was used, or the display went away), `interrupted` gives the error code and message, and the file holds what was written until then; otherwise it is null. `notch.applied` is true for a notch copy, which then names the profile, its digest and status, and the drawing operation; the copy's own file carries the same record (a PNG's description, an MP4's description metadata). Otherwise `refusal` is one of `off`, `no-profile`, `not-authoritative`, `other-display`, `unsealed`, `outside`, `scaled` (a recording scaled down to fit the codec), or `failed` (a recording's copy couldn't be written), with a `reason`.

`status` returns `version`, `permission`, `busy`, `recording` (`seconds` and `path`, or null), `displays` (each with `id`, `key`, `main`, `builtIn`, `mode`, and `profile` status), `shortcuts` (each with `keys`, `label`, `tap`, `hold`, and `problem`), and `warnings`: the settings file's problems, the shortcuts', and, once macOS has refused a banner while `feedback.banner` is on, that notifications are off for Notched.

## The socket

The app listens on `~/Library/Application Support/Notched/notched.sock` (`NOTCHED_SOCKET` overrides it, for the app and the command line alike). The folder is 0700 and the socket 0600, and the app closes any connection from another user before reading from it. Each line is a JSON-RPC 2.0 message in canonical compact JSON:

```json
{"id":1,"jsonrpc":"2.0","method":"capture","params":{"rect":[0,0,800,600],"settings":{"output.folder":"/tmp"},"target":"region"}}
```

| Method | Params |
| --- | --- |
| `capture` | `target` (`full`, `region`, or `window`); for a region, `rect` `[x, y, width, height]` in points or `preset`, or neither for the overlay; for a window, `window` (an id) or nothing for the overlay; `settings`, an object of dotted keys to values as text |
| `record.start` | as `capture`, with `target` `full` or `region` |
| `record.stop`, `status`, `last` | none |
| `config.get` | `key`, or none for every setting |
| `config.set` | `key` and `value`, the value as text, checked as the config file's would be |

Bad requests get JSON-RPC's own errors (`-32700` parse, `-32600` invalid request, `-32601` method not found, `-32602` invalid params, naming the field). The app's failures are `-32000`, with the error code in `data.error`. A request without an id is carried out without a reply.

## Grants

The app identifies each client by its code signature, through the connection's audit token:

- **Signed with the app's own certificate.** Allowed everything, except the `notched` and `notched-mcp` in the app bundle: each acts for whoever runs it, a script or an agent with shell access, so each is asked about once like any other client. Their grants are keyed to the certificate, so they outlast rebuilds.
- **Any other signed or ad hoc client.** May read `status`, `last`, and settings. The first time it asks to capture, record, or change a setting, the app asks: Allow, Allow Once, or Deny. No button answers Return, so a keystroke meant for something else can't grant; Esc denies. A request that arrives while a capture is under way is refused before anything is asked. Allow and Deny are kept in the config file's `[grants]` table and listed in Settings, where they can be revoked.
- **No valid signature.** Denied.

A grant's key is the signing identifier with the leaf certificate's SHA-256, or the code directory hash for an ad hoc signature, shortened to 16 hex digits. An ad hoc client changes its hash with every build, so each build asks again. Every capture a client asks for shows a pill naming it.
