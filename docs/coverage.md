# Model coverage

Which catalogued Mac models have profiles and records. The committed copy of this file is the output of `notched coverage --markdown --records records` run at the repository root; regenerate it instead of editing it.

Catalogue digest: `sha256:e58428153247b640b8d12094d7b7c23b5f7fd6cf0ff65f8c105e99cc16220c26`. Profiles read: 1. Records read: 0.

| Model | Identifier | Panel (catalogue) | Expected kind | Records | OS builds | Modes | Best profile | Scope | Profile kind | Sources |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| MacBook Air 13-inch M1 (2020) | `MacBookAir10,1` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [2] |
| MacBook Air 13-inch M2 | `Mac14,2` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [2] |
| MacBook Air 13-inch M3 | `Mac15,12` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [2] |
| MacBook Air 13-inch M4 | `Mac16,12` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [2] |
| MacBook Air 13-inch M5 | `Mac17,3` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [2] |
| MacBook Air 15-inch M2 | `Mac14,15` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [2] |
| MacBook Air 15-inch M3 | `Mac15,13` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [2] |
| MacBook Air 15-inch M4 | `Mac16,13` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [2] |
| MacBook Air 15-inch M5 | `Mac17,4` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [2] |
| MacBook Pro 14-inch M4 | `Mac16,1` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [3] |
| MacBook Pro 14-inch M5 (mini-LED) | `Mac17,2` | 3024 × 1964 | not sourced | 0 | 0 | 0 | `Mac17,2-3024x1964-hand-fit-2026-11-07` (seed) | device | notch | identifier [3]; panel [7], [8] |
| MacBook Pro 14-inch M5 Pro or M5 Max (mini-LED) | `Mac17,7` | 3024 × 1964 | not sourced | 0 | 0 | 0 | none | - | - | identifier [3]; panel [7], [8] |
| MacBook Pro 14-inch M5 Pro or M5 Max (mini-LED) | `Mac17,9` | 3024 × 1964 | not sourced | 0 | 0 | 0 | none | - | - | identifier [3]; panel [7], [8] |
| MacBook Pro 16-inch M5 Pro or M5 Max (mini-LED) | `Mac17,6` | 3456 × 2234 | not sourced | 0 | 0 | 0 | none | - | - | identifier [3]; panel [7], [8] |
| MacBook Pro 16-inch M5 Pro or M5 Max (mini-LED) | `Mac17,8` | 3456 × 2234 | not sourced | 0 | 0 | 0 | none | - | - | identifier [3]; panel [7], [8] |
| MacBook Pro 14-inch M6 | `Mac18,1` | not sourced | not sourced | 0 | 0 | 0 | none | - | - | identifier [3] |
| MacBook Pro 14-inch PROLED, M5 Pro or M5 Max | `Mac17,11` | 3024 × 1986 | hole | 0 | 0 | 0 | none | - | - | identifier [3]; panel [1], [7], [8]; kind [5], [9], [10] |
| MacBook Pro 14-inch PROLED, M5 Pro or M5 Max | `Mac17,13` | 3024 × 1986 | hole | 0 | 0 | 0 | none | - | - | identifier [3]; panel [1], [7], [8]; kind [5], [9], [10] |
| MacBook Pro 16-inch PROLED, M5 Pro or M5 Max | `Mac17,10` | 3472 × 2266 | hole | 0 | 0 | 0 | none | - | - | identifier [3]; panel [1], [4]; kind [5], [9], [10] |
| MacBook Pro 16-inch PROLED, M5 Pro or M5 Max | `Mac17,12` | 3472 × 2266 | hole | 0 | 0 | 0 | none | - | - | identifier [3]; panel [1], [4]; kind [5], [9], [10] |
| MacBook Neo (A18 Pro) | `Mac17,5` | not sourced | none | 0 | 0 | 0 | none | - | - | identifier [6]; kind [6] |

Panel (catalogue) and Expected kind are documentary: they come from the cited sources, are absent where no source gives them (`not sourced`), and decide nothing about geometry. Expected kind `none` is a source stating that the display has no cut-out.

Records, OS builds, and Modes count distinct record ids, distinct OS builds, and distinct modes among the records read for the model. A record holds no device identity, so devices are never counted. Best profile is the most trusted profile for the model with its status; Scope and Profile kind are that profile's own, and `-` means no profile. Profile kind is read from the profile, never from Expected kind.

## Not matching the catalogue

None.

## Sources

1. Apple, PROLED XDR technical specifications. Cited for: PROLED panel sizes and resolutions. Dated about 14 November 2026. Read 2026-11-25.
2. Apple Support, Identify your MacBook Air model (102869). Cited for: model identifiers, MacBook Air. Dated September 2026. Read 2026-11-25.
3. Apple Support, Identify your MacBook Pro model (108052). Cited for: model identifiers, MacBook Pro. Dated early November 2026. Read 2026-11-25.
4. AppleInsider, Review. Cited for: 16-inch PROLED 3472 x 2266. Dated 16 November 2026. Read 2026-11-25.
5. heise, Review. Cited for: the cutout is a small hole; the island is drawn. Dated 6 November 2026. Read 2026-11-25.
6. iFixit, MacBook Neo device page. Cited for: Neo has no notch, Mac17,5. Dated 2026. Read 2026-11-25.
7. MacRumors, Mini-LED vs OLED guide. Cited for: mini-LED and PROLED models sold side by side; resolutions compared. Dated late October 2026. Read 2026-11-25.
8. Macworld, Touchscreen MacBook Pro guide. Cited for: mini-LED and PROLED models sold side by side; resolutions compared. Dated 11 November 2026. Read 2026-11-25.
9. Six Colors, Review. Cited for: the cutout is a small hole; the island is drawn. Dated 6 November 2026. Read 2026-11-25.
10. Tom's Hardware, Review. Cited for: the cutout is a small hole; the island is drawn. Dated 6 November 2026. Read 2026-11-25.
