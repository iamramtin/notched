# Manual checklist

Continuous integration runs the test suite in release builds on Linux and macOS, and builds the app on macOS. The checks below need a Mac.

## Test suite

```sh
cd capture
swift test -c release
```

Expected: every test passes.

## App

Build it signed (see `signing.md`), then:

| Check | How | Expected |
| --- | --- | --- |
| Menu bar only | Open `build/Notched.app` | A camera icon in the menu bar, no Dock icon, no window, and no permission prompt |
| Version and quit | Click the icon | The menu shows "Notched 0.0.0"; Quit Notched ends the app |
| Stable signature | Run `codesign -dv build/Notched.app` after two builds | The same identity and `flags=0x10000(runtime)` both times |
