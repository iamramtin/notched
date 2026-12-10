# Records

For anyone who submits or reads a record of what macOS reports about a display. A record is what macOS reported about one display, in one mode, on one OS build: reported geometry, never the real outline. It follows [`schema/reported-geometry.schema.json`](../schema/reported-geometry.schema.json) and is released under CC0-1.0 (see `../LICENSE-DATA`). The fields, the digest rule, and the checks are in [`docs/definition.md`](../docs/definition.md#reported-geometry).

No record is published here yet; [`docs/contributing-profiles.md`](../docs/contributing-profiles.md#report-a-display) shows how to submit one. The synthetic records in [`vectors/reported-geometry-1/`](../vectors/reported-geometry-1) describe no real display.

## Making a record

```sh
notched report --out record.json
```

`notched report` reads the built-in display in its current mode and never changes the mode. A second record of the same panel in another mode comes from switching the mode in System Settings and running it again; the two share one panel key and differ in `id` and `digest`.

```sh
notched validate record.json
```

## What a record never holds

A record holds no serial number, host name, user name, home or other path, machine identifier, or date. Every string field in the schema has a fixed pattern or value, so a field of free text cannot be added without changing the schema.

## Visual checks

A visual-check record is what one person saw when a profile's outline was drawn over the display, per segment: fits, does not fit, or not checked. It follows [`schema/visual-check.schema.json`](../schema/visual-check.schema.json), is named `<profile-id>.<date>.<handle>.check.json`, and is kept in `Application Support/Notched/checks`. It names the profile by id and digest and never changes the profile or its status. The fields and rules are in [`docs/definition.md`](../docs/definition.md#visual-check); the synthetic records in [`vectors/visual-check-1/`](../vectors/visual-check-1) describe no real display.

## How a record links to a profile

By the panel key: the model identifier, the panel size in pixels, and the display vendor and product. `notched compare PROFILE --record record.json` sets the profile's bounding box against the record's cut-out rectangle per edge, and refuses a profile and a record of different panels. A record never raises a profile's status.
