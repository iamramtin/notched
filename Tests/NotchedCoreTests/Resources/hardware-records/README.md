# Hardware records

Records here were written by `notched report` on real hardware, to test that a real record decodes, validates, and encodes to the same bytes. They are test fixtures, not published records: published records live in [`records/`](../../../../records), and the coverage table is made with `--records records`, so a fixture here is never counted.

Each file holds no serial number, host name, user name, path, or machine identifier (the record schema has no field for any of them). A fixture is a record of one display in one mode on one OS build, and shows what that build reported then.

| File | Model | Panel | OS build | Mode |
| --- | --- | --- | --- | --- |
| `reported-Mac15,13-2880x1864-25F84-2880x1864-1440x932-60hz.json` | `Mac15,13` | 2880 x 1864 | `25F84` | 2880 x 1864 px, 1440 x 932 pt, 60 Hz |
