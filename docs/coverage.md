# Model coverage

Which catalogued Mac models have profiles and records. The committed copy of this file is the output of `notched coverage --markdown --records records` run at the repository root; regenerate it instead of editing it.

Catalogue digest: `sha256:1434f4b18283d1aab1aa93450daa7ea819d7994f71baa5fca3990d54d747bf60`. Profiles read: 1. Records read: 0.

| Model | Identifier | Panel (catalogue) | Expected kind | Records | OS builds | Modes | Best profile | Scope | Profile kind | Sources |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| MacBook Air (M1, 2020) | `MacBookAir10,1` | 2560 × 1600 | not sourced | 0 | 0 | 0 | none | - | - | identifier [2]; panel [6] |
| MacBook Air 13-inch M2 | `Mac14,2` | 2560 × 1664 | not sourced | 0 | 0 | 0 | none | - | - | identifier [2]; panel [5] |
| MacBook Air 13-inch M3 | `Mac15,12` | 2560 × 1664 | not sourced | 0 | 0 | 0 | none | - | - | identifier [2]; panel [7] |
| MacBook Air 13-inch M4 | `Mac16,12` | 2560 × 1664 | not sourced | 0 | 0 | 0 | none | - | - | identifier [2]; panel [10] |
| MacBook Air 13-inch M5 | `Mac17,3` | 2560 × 1664 | not sourced | 0 | 0 | 0 | none | - | - | identifier [2]; panel [12] |
| MacBook Air 15-inch M2 | `Mac14,15` | 2880 × 1864 | not sourced | 0 | 0 | 0 | none | - | - | identifier [2]; panel [4] |
| MacBook Air 15-inch M3 | `Mac15,13` | 2880 × 1864 | not sourced | 0 | 0 | 0 | none | - | - | identifier [2]; panel [8] |
| MacBook Air 15-inch M4 | `Mac16,13` | 2880 × 1864 | not sourced | 0 | 0 | 0 | none | - | - | identifier [2]; panel [11] |
| MacBook Air 15-inch M5 | `Mac17,4` | 2880 × 1864 | not sourced | 0 | 0 | 0 | none | - | - | identifier [2]; panel [13] |
| MacBook Pro 14-inch M4 | `Mac16,1` | 3024 × 1964 | not sourced | 0 | 0 | 0 | none | - | - | identifier [3]; panel [9] |
| MacBook Pro 14-inch M5 (mini-LED) | `Mac17,2` | 3024 × 1964 | not sourced | 0 | 0 | 0 | `Mac17,2-3024x1964-hand-fit-2026-11-07` (seed) | device | notch | identifier [3]; panel [19], [20] |
| MacBook Pro 14-inch M5 Pro or M5 Max (mini-LED) | `Mac17,7` | 3024 × 1964 | not sourced | 0 | 0 | 0 | none | - | - | identifier [3]; panel [19], [20] |
| MacBook Pro 14-inch M5 Pro or M5 Max (mini-LED) | `Mac17,9` | 3024 × 1964 | not sourced | 0 | 0 | 0 | none | - | - | identifier [3]; panel [19], [20] |
| MacBook Pro 16-inch M5 Pro or M5 Max (mini-LED) | `Mac17,6` | 3456 × 2234 | not sourced | 0 | 0 | 0 | none | - | - | identifier [3]; panel [19], [20] |
| MacBook Pro 16-inch M5 Pro or M5 Max (mini-LED) | `Mac17,8` | 3456 × 2234 | not sourced | 0 | 0 | 0 | none | - | - | identifier [3]; panel [19], [20] |
| MacBook Pro 14-inch M6 | `Mac18,1` | 3024 × 1964 | not sourced | 0 | 0 | 0 | none | - | - | identifier [3]; panel [15] |
| MacBook Pro 14-inch PROLED, M5 Pro or M5 Max | `Mac17,11` | 3024 × 1986 | hole | 0 | 0 | 0 | none | - | - | identifier [3]; panel [1], [19], [20]; kind [17], [21], [22] |
| MacBook Pro 14-inch PROLED, M5 Pro or M5 Max | `Mac17,13` | 3024 × 1986 | hole | 0 | 0 | 0 | none | - | - | identifier [3]; panel [1], [19], [20]; kind [17], [21], [22] |
| MacBook Pro 16-inch PROLED, M5 Pro or M5 Max | `Mac17,10` | 3472 × 2266 | hole | 0 | 0 | 0 | none | - | - | identifier [3]; panel [1], [16]; kind [17], [21], [22] |
| MacBook Pro 16-inch PROLED, M5 Pro or M5 Max | `Mac17,12` | 3472 × 2266 | hole | 0 | 0 | 0 | none | - | - | identifier [3]; panel [1], [16]; kind [17], [21], [22] |
| MacBook Neo (A18 Pro) | `Mac17,5` | 2408 × 1506 | none | 0 | 0 | 0 | none | - | - | identifier [18]; panel [14]; kind [18] |

Panel (catalogue) and Expected kind are documentary: they come from the cited sources, are absent where no source gives them (`not sourced`), and decide nothing about geometry. Expected kind `none` is a source stating that the display has no cut-out.

Records, OS builds, and Modes count distinct record ids, distinct OS builds, and distinct modes among the records read for the model. A record holds no device identity, so devices are never counted. Best profile is the most trusted profile for the model with its status; Scope and Profile kind are that profile's own, and `-` means no profile. Profile kind is read from the profile, never from Expected kind.

## Not matching the catalogue

None.

## Sources

1. Apple, PROLED XDR technical specifications. Cited for: PROLED panel sizes and resolutions. Dated about 14 November 2026. Read 2026-11-25.
2. Apple Support, Identify your MacBook Air model (102869). Cited for: model identifiers, MacBook Air. Dated September 2026. Read 2026-11-25.
3. Apple Support, Identify your MacBook Pro model (108052). Cited for: model identifiers, MacBook Pro. Dated early November 2026. Read 2026-11-25.
4. Apple Support, MacBook Air (15-inch, M2, 2023) technical specifications (111346). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/111346>. Quote: “2880-by-1864 native resolution at 224 pixels per inch”.
5. Apple Support, MacBook Air (M2, 2022) technical specifications (111867). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/111867>. Quote: “2560-by-1664 native resolution at 224 pixels per inch with support for 1 billion colors”.
6. Apple Support, MacBook Air (M1, 2020) technical specifications (111883). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/111883>. Quote: “2560-by-1600 native resolution at 227 pixels per inch with support for millions of colors”.
7. Apple Support, MacBook Air (13-inch, M3, 2024) technical specifications (118551). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/118551>. Quote: “2560-by-1664 native resolution at 224 pixels per inch”.
8. Apple Support, MacBook Air (15-inch, M3, 2024) technical specifications (118552). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/118552>. Quote: “2880-by-1864 native resolution at 224 pixels per inch”.
9. Apple Support, MacBook Pro (14-inch, M4, 2024) technical specifications (121552). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/121552>. Quote: “3024-by-1964 native resolution at 254 pixels per inch”.
10. Apple Support, MacBook Air (13-inch, M4, 2025) technical specifications (122209). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/122209>. Quote: “2560-by-1664 native resolution at 224 pixels per inch”.
11. Apple Support, MacBook Air (15-inch, M4, 2025) technical specifications (122210). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/122210>. Quote: “2880-by-1864 native resolution at 224 pixels per inch”.
12. Apple Support, MacBook Air (13-inch, M5) technical specifications (126320). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/126320>. Quote: “2560-by-1664 native resolution at 224 pixels per inch”.
13. Apple Support, MacBook Air (15-inch, M5) technical specifications (126321). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/126321>. Quote: “2880-by-1864 native resolution at 224 pixels per inch”.
14. Apple Support, MacBook Neo technical specifications (126322). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/126322>. Quote: “2408-by-1506 native resolution at 219 pixels per inch”.
15. Apple Support, MacBook Pro (14-inch, M6) technical specifications (148300). Cited for: panel native resolution. Dated not recorded. Read 2026-11-28. <https://support.apple.com/en-us/148300>. Quote: “3024-by-1964 native resolution at 254 pixels per inch”.
16. AppleInsider, Review. Cited for: 16-inch PROLED 3472 x 2266. Dated 16 November 2026. Read 2026-11-25.
17. heise, Review. Cited for: the cutout is a small hole; the island is drawn. Dated 6 November 2026. Read 2026-11-25.
18. iFixit, MacBook Neo device page. Cited for: Neo has no notch, Mac17,5. Dated 2026. Read 2026-11-25.
19. MacRumors, Mini-LED vs OLED guide. Cited for: mini-LED and PROLED models sold side by side; resolutions compared. Dated late October 2026. Read 2026-11-25.
20. Macworld, Touchscreen MacBook Pro guide. Cited for: mini-LED and PROLED models sold side by side; resolutions compared. Dated 11 November 2026. Read 2026-11-25.
21. Six Colors, Review. Cited for: the cutout is a small hole; the island is drawn. Dated 6 November 2026. Read 2026-11-25.
22. Tom's Hardware, Review. Cited for: the cutout is a small hole; the island is drawn. Dated 6 November 2026. Read 2026-11-25.
