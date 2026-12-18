# Spanwatch • 16 December build review

This review covers the local two-chapter build from `84fd3c32` and the
working assets captured with it. The source revision by itself cannot
identify an export. Match the SHA-256 values below before comparing a movie,
a client test or a regression against this build.

| File | Bytes | SHA-256 |
| --- | ---: | --- |
| Web client PCK | 195,291,468 | `644d99c73470144460c2ad35176abdeec6144114bc72c9463212212b26cb0750` |
| Apple Silicon PCK | 170,523,164 | `b18302e3ad496cd1f989b62db7f8f926c0022d1a513bde2f700f7f72cf8e8c8c` |
| Server PCK | 154,524,980 | `db07689d0acdd254b9abbd69307fbeeab764073f0021c941c911f93f1c34ace9` |
| Web ZIP | 172,421,914 | `7925c99d8af4c085b5a7c2c4c0a8f3515ea129ecfae34d6ca0c2c375eb2d9b58` |
| Apple Silicon ZIP | 174,540,750 | `e6f21b70463b9538cf47212bb20d6c6a6b0de12a72fe365ced9b92167d5834a4` |
| English MP4 | 355,969,559 | `842f2a2585bde8e6025ee1ffec055cc5245ce2fb4fb209cac49c7b3ee38dbfdd` |

## What the packages contain

The stock release builder ran under an isolated home on Apple M2, macOS
26.5.2, Godot 4.7.2. All 9,307 inputs matched before and after export.
The builder checked a clean server startup, 4,072 server entries, the
normal release channel and platform settings on all three packs. Its client
startup checks passed from source and both exported clients, with no server
scripts loaded. A separate ENet run using the exported server passed the
16 membership and isolation checks. The local app uses a debug runtime and
an ad hoc signature. It passed strict code signature verification and a
240-frame launch. It has no notarization.

The archive reader reconstructed the Web pack from its compressed chunks
and compared the native ZIP and unpacked app to the same native PCK.
Both matched. The [cutout test](../../../tests/seven/cutout.py) checked
90 CSS configurations against the HTML shipped inside the ZIP. This test
covers the page rectangle only. The [browser run](qa-mobile.md#repeat-on-a-release)
exercises the actual game separately.

## Film and sound

The film follows the exported **Apple Silicon PCK** from the quay to the
last carriage. It ran under Godot Movie Maker with the mobile HUD, scripted
touch input, an isolated profile and the [external play driver](../../../tests/induction/field_greyline_pack.gd).
The driver checked 155 resources, responses from four enemy families,
both chapter victories and the return to the menu. All six profile snapshots
agreed across restart. There were 536 checks on the run and four on restart.

The continuous 1280 × 720 take ran at a fixed 30 fps. The cut starts at
the menu and ends at the second results screen. It retains 7,509 frames
(250.30 seconds) from the 7,768 recorded, with no internal cuts or change
of speed. All 18 chapter marks agree with the earlier film. Positions
and poses can still vary between marks. The largest mean channel error
on the 18 sampled frames after H.264 encoding was 3.36 on an 8-bit scale.

The game mix was attenuated by 1.8 dB for encoding. The decoded stereo
track measured −17.2 LUFS integrated and −3.9 dB true peak. Its duration
differed from the video by 4 ms. All 30 subtitle cues and all 30 spoken
takes on this upper-first route passed. The lowest correlation to an
[English source take](../../../tests/seven/master_track.py) was 0.8204.
The largest absolute timing difference was 62.88 ms. The other valve order
uses two different lines, covered by the [separate campaign checks](../../../tests/seven/day_routes.md#installed-cab-and-operator).

| Time | What to inspect | Frame at 30 fps, zero based |
| --- | --- | ---: |
| 00:00.70 | Quay, wet paving and armour | 21 |
| 00:08.40 | Driver, gauge faces and Seven's raised hand | 252 |
| 00:22.70 | First contact in the service gallery | 681 |
| 01:56.50 | Belfry sightline through the lit arches | 3,495 |
| 02:07.17 | Close contact against dark masonry | 3,815 |
| 02:39.00 | Helmet, valve wheel and Foundry steam | 4,770 |
| 03:12.23 | Local flash, reflected furnace and target | 5,767 |
| 04:05.00 | Window light on the return journey | 7,350 |

All eight stills came from the decoded movie at native size. A second
sequential decode matched every pixel. The ZIP test matched all eight
individual PNG digests. The separate before-and-after page contains
development captures for the specific changes identified by each label.

## Do the lighting and model changes survive export?

Both client PCKs ran separately on the same native Compatibility renderer.
Each passed 336 lighting checks in Low and 223 cab checks in Medium.
The [exposure reader](../../../tests/seven/day_exposure.md#reading-the-frames)
compares fixed camera poses with the same tier, clock and actor mask.
Each number below comes from the mounted packs. Bright means a display
luma value above 234.6 out of 255, dark means below 12. The last column
isolates the added reflection on the shadow side from the change in lamp
power. Each row uses the range of pixels between 3 and 32 after dimming.

| Story beat | Bright pixels, previous → current | Dark pixels, previous → current | Shadow-side lift in codes |
| --- | ---: | ---: | ---: |
| Flood | 304 → 70 | 6,169 → 5,093 | +6.26 |
| Rising | 409 → 144 | 6,126 → 4,091 | +6.21 |
| Escape | 158 → 156 | 14,495 → 6,879 | +9.34 |
| Dark | 63 → 22 | 8,022 → 4,753 | +9.17 |
| Here | 853 → 258 | 368 → 837 | +4.95 |
| Ticket | 607 → 204 | 3,007 → 2,229 | +6.31 |

The bright reunion shot **Here** is the exception for dark-pixel coverage.
The reflection recovers some local detail but the quieter lamps deepen
other shadows in that shot. In all six empty-set comparisons the measured
background error was zero. The [cab framing probe](../../../tests/seven/day_cab.md)
found zero overlap from Seven across the driver's face disk at the measured
close poses in four landscape sizes. The driver behind the glass still has
simpler geometry and shading than Seven.

The mounted Web and native runs agreed byte for byte on 121 of 122 PNGs.
In the remaining restored Escape frame 58 pixels differed by at most nine
channel values. Comparisons against the working project gave a different
result. Of 122 images per pack, 46 matched the working project byte for
byte. The largest whole-frame mean absolute channel difference was 0.66421
for lighting and 0.27478 for framing. The largest individual channel
difference was 154. The pose, highlight and spill checks passed independently
of file equality. These captures cannot establish the performance of a Web
browser or a physical phone.

## Impact, control labels and dialogue

Each mounted pack passed 486 checks for impact and quality changes and
1,687 for English presentation. The [quiet sweep](../../../tests/seven/contacts.gd)
registered six separate events and one burst with zero camera displacement
in degrees. The [contact ownership check](../../../tests/seven/day_strike.md)
uses controlled presentation events so the target can return to the pool.
Soft and plate gains were 0.178 and 0.306 on both maps. A recycled actor
retained zero. The [lamp checks](../../../tests/seven/day_lamp.md) measured
zero emission variation in the hand and in flight with flashes off.

The [English check](../../../tests/seven/english_gate.gd) covered all 32 lines
and read the labels on the actual controls, including the touch dials.
It uses a supplied score to reach the results page. The separate recorded
route reached the page through gameplay.

## Changing quality during a mission

The [quality test](../../../tests/seven/day_quality.gd) starts each run with
a fresh profile set to Low. It selects Medium from the pause menu, returns
to play, triggers a scan, changes quality twice with the effect still
active, and triggers a second scan after recharge. All four runs passed
41 checks each. Each showed the thin and deep cloud materials during the
covered opening. The table gives elapsed intervals between draws at
844 × 390 with a 60 Hz cap, in milliseconds. Each row is one run.

| Client mounted in Godot | Chapter | First menu redraw | First scan | Second scan |
| --- | --- | ---: | ---: | ---: |
| Web | Belfry | 126.071 | 17.373 | 17.055 |
| Web | Foundry | 137.036 | 17.582 | 17.700 |
| Mac | Belfry | 132.724 | 18.821 | 17.492 |
| Mac | Foundry | 138.695 | 16.900 | 15.582 |

The first redraw after changing quality still stalls while paused. The
scan itself first appeared within 19 ms of the preceding draw in these
runs. These intervals leave the longer campaign frame times and title
loads in the [route measurements](../../../tests/seven/day_routes.md#installed-cab-and-operator)
as separate concerns.

## Repeat on another build

From the prepared checkout, set `RELEASE` to the World output folder and
`ARTIFACTS` to the folder containing the unpacked app and both ZIP files.
Choose a new tag for every invocation. Run only one renderer at a time.

```bash
tag="framing-$(date +%Y%m%d-%H%M%S)"
.venv/bin/python -B tools/field/greyline_pack_check.py "$tag" \
    --release "$RELEASE" --artifacts "$ARTIFACTS" --godot "$GODOT_BIN" \
    --client both --lang en --cases closeups
```

Inspect `tmp/answer/packQA/$tag/report.json`, then `pixels.log` and
`frames.json` in each client's `grade_check` and `day_cab` folders.
Run the [route matrix](../../../tests/seven/day_routes.md) without screen
capture for frame pacing. The [work log](24h.md) records the remaining
pacing limits, local build paths and the separate packaged input checks.
