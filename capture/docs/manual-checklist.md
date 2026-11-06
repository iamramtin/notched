# Manual checklist

Continuous integration runs the test suite in release builds on Linux and macOS, and builds the app on macOS. The checks below need a Mac.

## Test suite

```sh
cd capture
swift test -c release
```

Expected: every test passes. The capture smoke tests run only where the terminal running them has Screen Recording; they capture the main display's top quarter, and the built-in display's with a notch copy from an in-memory measured profile when its panel is 3024×1964.

## App

Build it signed (see `signing.md`), then:

| Check | How | Expected |
| --- | --- | --- |
| Menu bar only | Open `build/Notched.app` | A camera icon in the menu bar, no Dock icon, no window, and no permission prompt |
| Version and quit | Click the icon | The menu shows "Notched 0.0.0"; Quit Notched ends the app |
| Stable signature | Run `codesign -dv build/Notched.app` after two builds | The same identity and `flags=0x10000(runtime)` both times |
| First launch | Start with no `~/.config/notched/config.toml` | The file is created; with Shot's settings present, they are imported and a pill lists what had no counterpart |
| Permission at first capture | Revoke Screen Recording for Notched, then choose Capture Full Screen | An explanation, and Open System Settings goes to the Screen Recording pane; nothing was asked at launch |
| Grant noticed | Allow Notched in System Settings, then click the menu bar icon | The warning icon is gone and a capture works without relaunching (UNVERIFIED: macOS may still need a relaunch) |
| Full screen | Capture Full Screen | A pill with the size and file name; `Notched-<date>_<time>.png` in the folder, at the display's full pixel size |
| Region | Capture Region…, drag, nudge with the arrows and ⇧, then Return | The live label shows pixels and points; the file is the region on whole points; Esc instead cancels with nothing written |
| Window | Capture Window…, or Space on the region overlay | The window under the pointer is highlighted; a click captures it without its shadow |
| Delayed | Hold ⌥ while pressing Return or clicking; or Delayed Screenshot | An outline and "Screenshot in 3, 2, 1"; neither appears in the file |
| Repeat | Repeat Last Capture after any capture | The same target again, with a new file name |
| Notch copy with a seed | With a seed profile in the profiles folder | Only `name.png`; the pill says the profile is seed and not used until measured |
| Notch copy with a measured profile | With a measured profile for the display | `name.notch.png` beside `name.png`; `mdls -name kMDItemDescription name.notch.png` or an image inspector shows the record; the clipboard holds the copy |
| Notch Copy menu item | Turn it off and on | `notch.copy` changes in the config file, its comment kept |
| Record full screen | Record Full Screen, wait a few seconds, then Stop Recording | The menu bar shows "● 0:00" counting up; a pill with the size, time, and `Notched-<date>_<time>.mp4`; the file plays at the display's pixel size |
| Record a region | Record Region…, drag, Return | Space does nothing on this overlay; the outline stays around the region while recording and is not in the file; an odd width at scale 1 loses its last pixel |
| Recording delay | Set `recording.delay = 3`, then Record Full Screen | "Recording in 3, 2, 1" and "● 3, 2, 1" in the menu bar before the time starts |
| Recording limit | Set `recording.limit = 5`, then record | Stops by itself after 5 s |
| Recording on the clipboard | After a recording with `output.clipboard` on | Pasting in Finder or a chat app gives the MP4 file |
| HEVC | Set `recording.codec = "hevc"`, then record | `mdls -name kMDItemCodecs` lists HEVC |
| Recording with a measured profile | Record a few seconds with a measured profile for the display, then Stop | The pill says "Notch copy: writing name.notch.mp4…", then "Notch copy: name.notch.mp4"; the copy plays with the notch black and the plain file is unchanged |
| Shortcut problems | Launch with the default shortcuts and the macOS screenshot shortcuts on | A pill lists each default macOS reserves (⌃⇧⌘3 and ⌃⇧⌘4 as macOS ships, plus any other enabled under System Settings > Keyboard > Keyboard Shortcuts > Screenshots) as also used by macOS; the menu's problems and Settings say the same |
| Tap and hold | With Hyper set up, tap Hyper+R, then hold it past `hotkeys.hold` | A tap takes the delayed preset screenshot; a hold starts recording the preset region; a later tap stops it |
| Other shortcuts | ⌃⇧⌘W, ⌃⇧⌘R, ⌃⇧⌘N | Window overlay, repeat, and the notch copy toggled |
| Command line | `Notched.app/Contents/Helpers/notched status`, then `capture full`, `capture region --preset top-half`, `record start`, `record stop`, `last --json` | The first capture asks "Allow notched to use Notched?"; after Allow, paths printed, exit 0, and a pill names `notched` for each capture; a rebuild asks nothing new |
| Command line, app quit | `notched status` with the app quit | Exit 3 and the hint to open the app |
| Grant | Run an ad hoc `notched` (`swift build`, then `.build/debug/notched capture full`) | Allow, Allow Once, Deny; Allow adds a line to `[grants]` and Settings lists it; Revoke removes it and the next capture asks again |
| Settings | Settings… (⌘,) | Open at Login, the folder and template (saved to the config file), shortcuts with their problems, and grants |
| Socket | `ls -l ~/Library/Application\ Support/Notched/` | `notched.sock` is `srw-------` and the folder `drwx------` |
| Banner | Set `feedback.banner = true`, then capture | macOS asks once whether Notched may notify; a notification names the file; clicking it shows the file in Finder |
| MCP server | `claude mcp add notched -- <app>/Contents/Helpers/notched-mcp`, then ask for a screenshot of the top half | The app asks once about `notched-mcp`; after Allow, the capture's pill reads "For notched-mcp" and the tool returns the record; `last_result` returns it again |
| MCP grant survives a rebuild | Rebuild the app with the same identity, then capture through the MCP server again | No prompt |
