# Design rules

The house rules NotchFit and Notched Measure follow, numbered so a review cites one ("R3"). Values live in `tokens.json`; `scripts/gen-tokens.py` writes them into each app as `Tokens.generated.swift`. A colour, radius, or type size in an app is a token, never a literal: a test fails a colour literal outside the generated file and a token no app uses.

Change a token: edit `tokens.json`, run `scripts/gen-tokens.py`, commit both.

| # | Rule |
|---|---|
| R1 | No full black in the interface. Surfaces are `card`, text is `paper`. Exempt: `stage` (the measurement stage and a screen preview, where black is the thing shown) and `shadow`. |
| R2 | No card in a card. A card holds rows, chips, and keycaps; a surface inside it is a fill (`controlFill`, `chipFill`), never a second card with its own border. |
| R3 | Chips are centred: label centred in its capsule, capsules centred as a row. |
| R4 | Keycaps are uniform: one radius (`keycap`), one size (`label`), one fill (`controlFill`), whatever the key. |
| R5 | A state colour always sits beside its word. Colour alone never says done, current, failed, or saved. |
| R6 | A selected row has a thin accent rule (`gold`), not a filled block. |
| R7 | One accent: `gold`. `ring` is for dots, `tagText` for text on a `noticeFill`. |
| R8 | One card radius (`card`, 22); controls and notices share `control` (10). |
| R9 | Type sizes come from `sizes`; a new size is a new token with a use. |
