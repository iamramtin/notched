# Configuration

Mimeo's settings live in `~/.config/mimeo/config.toml`. Every setting has a default, so the file need hold only the keys that differ. The default file lists every key with a comment on what it does.

## Precedence

From lowest to highest:

1. The built-in defaults.
2. The config file.
3. The file's section for the display being captured.
4. `MIMEO_*` environment variables.
5. Command-line flags.

A value that is the wrong type or out of range is skipped with a warning naming the key, the layer, and the value kept, and the layer below it stands. A key that is not a setting is ignored with a warning.

## Keys

| Key | Type | Default | Meaning |
| --- | --- | --- | --- |
| `capture.delay` | seconds, 0 to 60 | 0 | Wait before an immediate capture |
| `capture.delayed` | seconds, 0 to 60 | 3 | Wait before a delayed capture, or one chosen with ⌥ held |
| `capture.cursor` | boolean | false | Include the pointer in screenshots |
| `capture.display` | string | `"main"` | `"main"`, `"pointer"` (the display under it), or a display id in quotes |
| `capture.preset` | string | `"full"` | The preset region: `full`, `top-half`, `bottom-half`, `left-half`, `right-half`, or `top-quarter` |
| `output.clipboard` | boolean | true | Put each capture on the clipboard: a screenshot's image, or a recording's file |
| `output.save` | boolean | true | Write each capture to a file; when false, a recording is written to the temporary folder instead |
| `output.folder` | string | `""` | The folder; empty means the folder macOS saves screenshots to |
| `output.template` | string | `"Screenshot {date} at {time}"` | A screenshot's file name, with fields `{date}`, `{time}`, `{kind}`, `{display}`, and `{region}` |
| `output.open` | boolean | false | Open each file after saving it |
| `recording.fps` | integer, 1 to 120 | 60 | Frames per second |
| `recording.codec` | string | `"h264"` | `h264` or `hevc` |
| `recording.template` | string | `"Screen Recording {date} at {time}"` | A recording's file name, with the same fields as `output.template` |
| `recording.cursor` | boolean | true | Include the pointer in recordings |
| `recording.delay` | seconds, 0 to 60 | 0 | Wait before a recording starts |
| `recording.limit` | seconds, 0 to 3600 | 0 | Stop a recording after this long; 0 for no limit |
| `recording.audio.enabled` | boolean | false | Reserved: audio is not recorded yet |
| `recording.audio.device` | string | `""` | Reserved |
| `notch.copy` | boolean | true | Also write `name.notch.png` (a screenshot) or `name.notch.mp4` (a recording, after Stop) with the notch filled in, when the display's profile is measured or better |
| `feedback.sound` | boolean | true | Sounds on capture and failure |
| `feedback.hud` | boolean | true | Countdown and result pills |
| `feedback.outline` | boolean | true | Outline the region being captured |
| `feedback.banner` | boolean | false | A notification after each capture; clicking it shows the file in Finder. macOS asks once whether Mimeo may notify, the first time one is wanted, as a notification with Options > Allow. When macOS refuses, a pill says so once, and the menu's problems and `status`'s `warnings` list it, with a button to System Settings > Notifications, until a banner gets through |
| `hotkeys.hold` | milliseconds, 150 to 2000 | 400 | How long a shortcut must be held to count as held |

Numbers may be written with or without a decimal point. A boolean is `true` or `false`; `1` is a number, not true.

File names follow macOS's own by default, such as `Screenshot 2026-11-01 at 15.45.09.png`: `{date}` is `2026-11-01` and `{time}` is `15.45.09`, in local time whatever the language and calendar. A name already taken gets ` (2)`, ` (3)`, and so on, as macOS numbers it, and the notch copy shares its name. The default names contain spaces, so quote them in a shell.

## Shortcuts

Each `[[hotkeys.binding]]` table is one shortcut: `keys`, and a `tap` action, a `hold` action, or both. With both, a press shorter than `hotkeys.hold` runs the tap action when the keys are released; held longer, it runs the hold action. With only a tap action, it runs on press. While a recording runs, pressing any shortcut whose tap or hold action is `record` stops it at once, so a tap stops a recording that a hold started.

Keys are modifiers and one key joined by `+`: `cmd` (`command`), `shift`, `opt` (`option`, `alt`), `ctrl` (`control`), and `hyper` (all four, as Caps Lock set up as Hyper sends), then a letter, a digit, `f1` to `f12`, `space`, `return`, or `tab`. At least one modifier is required. Keys are positions on the keyboard, so a shortcut stays on the same key whatever the layout.

```toml
[[hotkeys.binding]]
keys = "ctrl+opt+s"
tap = "region"
hold = "record"
```

Actions: `full` (the whole display), `region` (draw one), `window` (choose one), `screenshot` (the preset region, after `capture.delayed`), `record` (record the preset region, or stop the running recording), `repeat` (the last capture again), and `notch` (turn `notch.copy` on or off).

Defaults:

| Keys | Tap | Hold |
| --- | --- | --- |
| ⌃⇧⌘3 | full | |
| ⌃⇧⌘4 | region | |
| ⌃⇧⌘W | window | |
| ⌃⇧⌘5 | record | |
| ⌃⇧⌘R | repeat | |
| ⌃⇧⌘N | notch | |
| Hyper+R | screenshot | record |

macOS reserves some of these defaults for its own screenshots: ⌃⇧⌘3 and ⌃⇧⌘4 as macOS ships, and any other that is enabled under System Settings > Keyboard > Keyboard Shortcuts > Screenshots (⌃⇧⌘5 can be one). Mimeo reads the live table, and macOS gets a shortcut first while it is on there. Mimeo reports every shortcut that macOS also uses, or that another app has registered: in a pill when the shortcuts are loaded, under the menu's problems, in Settings, and in `mimeo status`. A binding list in the file replaces the defaults entirely. Shortcuts are reloaded when the menu opens or a setting changes through the app.

## Grants

The `[grants]` table records which clients of the app's socket may capture, record, or change settings, one line per client, `"allow"` or `"deny"`. The app writes it when a client asks for the first time and lists it in Settings, where a grant can be revoked. See `cli.md`.

```toml
[grants]
"com.iamramtin.mimeo.mcp@cert:3f2a9c0d1e4b5a67" = "allow"
"my-tool@cdhash:0b1c2d3e4f5a6b7c" = "deny"
```

## Per display

A `[display."…"]` section applies to captures of one display, holding any `capture`, `recording`, or `notch` key except `capture.display`. Sections are matched from the most general to the most specific, each overriding the one before:

1. `builtin`: the built-in display.
2. The display's key: its model and panel size, such as `"Mac17,2-3024x1964"`.
3. The display's id (its `CGDirectDisplayID`), in quotes.

```toml
[display.builtin.recording]
fps = 30

[display."Mac17,2-3024x1964".capture]
preset = "top-half"
```

## Environment

Each key has a variable: `MIMEO_` and the key's parts in capitals joined by `_`, such as `MIMEO_RECORDING_FPS=30` or `MIMEO_OUTPUT_FOLDER=~/Shots`. Values are read as TOML values; a string may be written without quotes.

The variables are read from the app's environment when it starts, not from the command line's: `MIMEO_OUTPUT_FOLDER=~/Shots mimeo capture full` changes nothing. For one command, use `--set key=value` or the command's own option (`--folder ~/Shots`).

## The file's syntax

The file is TOML 1.0, of which Mimeo reads tables, arrays of tables, inline tables, dotted keys, strings on one line (`"…"` with escapes, `'…'` literal), integers, floats, booleans, and arrays. It refuses multi-line strings and dates with the line and column, as it does any malformed line. Changing a setting replaces the value where it is written, keeping comments and layout.

## Coming from Shot

Shot is the shell screenshot tool Mimeo replaces. On first launch, Mimeo imports Shot's settings (`~/.config/shot/config.json`) and its remembered region and notch choice, mapped as follows:

| Shot | Mimeo |
| --- | --- |
| `screenshot.delay` | `capture.delayed` (Shot's screenshots always waited) |
| `screenshot.save`, `screenshot.clipboard`, `screenshot.cursor` | `output.save`, `output.clipboard`, `capture.cursor` |
| `recording.delay`, `recording.folder`, `recording.cursor`, `recording.fps` | `recording.delay`, `output.folder`, `recording.cursor`, `recording.fps` |
| `display`, `sound`, `hud`, `outline`, `banner` | `capture.display`, `feedback.*` |
| `hotkeys.holdMs` | `hotkeys.hold` |
| the remembered region | `capture.preset` |
| notch off | `notch.copy = false` |

Shot settings with no counterpart are reported by the import, not copied: `recording.duration` (Mimeo records until stopped, or until `recording.limit`), `recording.clipboard` (one `output.clipboard` serves both), `notify`, and `hotkeys.bindings` (the defaults include Hyper+R as Shot set it up). An invalid Shot value keeps the Mimeo default, with a note.
