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
