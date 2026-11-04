# notched-bench

`notched-bench` records the built-in display several ways for the same length of time and reports what each costs, so the way recordings get the notch drawn in can be chosen from measurements on real hardware.

| Way | What it does |
| --- | --- |
| 0 | ScreenCaptureKit's recording output, with no notch: the baseline |
| 1 | Stream frames drawn into in place on the CPU with the screenshot rule, then written with AVAssetWriter |
| 2 | Stream frames composited by Core Image into new buffers, then written with AVAssetWriter |
| 3 | Way 0's file read back, drawn into frame by frame, and written again, after recording stops |
| 4 | Way 0's plain file written while each frame is also copied, drawn into on the CPU, and written with AVAssetWriter, keeping the raw recording |

## Running it

The terminal needs Screen Recording, and the built-in display must be at its default size. While it runs, a window covers the built-in display and changes every frame, so every frame carries new content. Don't use the Mac until it finishes: about (seconds + 1) × 4 seconds for the live ways, then way 3 without the window. Other work on the Mac, such as a build, skews the figures; run it idle.

```sh
cd capture
swift run -c release notched-bench --seconds 20
swift run -c release notched-bench --seconds 20 --json > bench.json
```

| Option | Default | Meaning |
| --- | --- | --- |
| `--seconds N` | 10 | How long each way records, 2 to 600 |
| `--fps N` | 60 | Frames per second asked for |
| `--ways 0,1,2,3,4` | all | Which ways to run; way 3 needs way 0 and adds it |
| `--profile FILE` | none | A measured (or better) profile for the built-in display |
| `--vectors DIR` | `../atlas/vectors` | Where the synthetic outline is read from when there's no `--profile` |
| `--keep` | off | Keep the recordings and print their folder |
| `--json` | off | Print the report as JSON |

Without `--profile`, the outline is NotchAtlas's synthetic test vector, treated as measured in memory only. It fits a 3024×1964 panel, so other panels need `--profile`. The geometry only decides which pixels are drawn, so it doesn't change what is measured.

## What it reports

For each way:

- **Frames.** Delivered with new content against the number asked for, gaps longer than 1.5 frame intervals, frames whose drawing took longer than one interval, frames the writer refused, and frames in the file.
- **Per frame.** The time drawing and handing each frame to the writer took, as the median, the 95th percentile, and the maximum.
- **Cost.** CPU and GPU time and energy for this process (`TASK_POWER_INFO_V2`, its times converted from Mach ticks), and the whole machine's CPU use over the run. Work done by system services, such as the encoder's, appears only in the machine figure.
- **File.** Size and bit rate; way 4 counts both of its files.
- **Exactness.** Every 30th frame, the drawn pixels are compared with the screenshot rule applied to a copy taken before drawing: differing bytes, the largest difference, and bytes changed in the 16 rows below the notch, which should stay at 0. Rows are compared by their pixels, so buffers with different row strides compare alike.
- **In the file.** The brightest channel at the fully covered pixel nearest the notch's middle, in the file's middle frame, where 0 is black. Compression can leave it a few levels above 0.

Way 3's time is spent after recording stops, so it has no real-time figures; the others run in real time.
