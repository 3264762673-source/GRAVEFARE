# Spanwatch • Final local delivery

[Open The Last Light](spanwatch.html) to play the film, select a scene
or replay an English line. The eight stills open at their exact film
positions. Use the step buttons to inspect hand motion or compare
the light on the armour one frame at a time. The same page links to
the Mac and Web archives and the two comparison viewers. Keep the
page in this checkout so its relative paths can reach the existing
delivery.

The [launch instructions](06-acceptance.md) include language selection
and the local signing limits. The [mobile review](15-mobile-review.md)
covers all eleven requested comparisons and the remaining differences.
No game, save or package files changed during this last inspection.

## What arrived

| Check | Result |
| --- | --- |
| [Delivery manifest](delivery.sha256) | All 70 paths matched. The installed app folder contained 21 files, the local World export 35, the stills folder eight and the remaining archives, metadata, movie and comparison page six. |
| Mac | All 21 ZIP entries matched the installed bytes and permissions. Both copies of the native pack matched the [checksum in the build record](07-build.md). Strict local signature verification passed. The app uses an ad hoc signature. |
| Web | The 42 archive members included 20 compressed chunks. Reconstructing their gzip stream in order produced exactly 195,291,468 bytes with the expected Web pack digest. |
| Movie | The final MP4 decoded through frame 7,508 with no timestamp gaps. All 18 chapter ranges were contiguous. All 30 embedded English subtitles matched the capture text and timing. The two decoded channels contained 12,014,592 samples each at 48 kHz, for 250.304 seconds against 250.300 seconds of video. |
| Stills | All eight archive entries matched their individual PNGs and every pixel matched a fresh sequential decode of the corresponding movie frame. |
| Source and evidence | Both the checkout and private source snapshot matched the 9,307 original input records. Six prior evidence lists contained 6,887 entries. Eight paths occurred twice with matching digests. |

## Offline viewer checks

Chrome 159.0.8154.59 opened the [local index](spanwatch.html) without
network access. The controls fit all twelve test viewports from
320 × 670 to 1366 × 850. The test jumped to each of the 18 scenes and
30 dialogue cues. It exercised four speeds, mute, full screen, keyboard
navigation, frame stepping and both orientations. Chrome's decoded
frame callback then confirmed 96 frame selections across 844 × 390,
390 × 844 and 1366 × 850, including the frame before and after each
original still.

In a separate uninterrupted 844 × 390 playback the browser counted
7,509 frames and reported zero dropped frames. It made no seeks or
rate changes. All 18 scene headings and 30 dialogue rows became active
at the matching point in the film. This measures video playback in
headless desktop Chrome. Browser audio output was muted for the test.
Game performance and speaker clarity require separate measurements.

Following the two comparison links from the index opened all
[16 image pairs](../../../export/Spanwatch-Before-After.html) and
[10 detail pairs](field-review.html) at three viewport sizes.
The first automation attempt stopped at the detail page because
the page blocked dynamic evaluation in the test's wait helper.
The revised reader polled image readiness directly. It left the page
policy intact and completed all 78 comparisons.

## The first visible response

The [timing table](input-timing.tsv) separates the first action event,
the first change in the right hand bone and the subsequent post-draw
callback. These are the original 192 rounds from the [sustained
Belfry runs](10-sustained.md). Each round supplied seven scripted
presses to the same [observer](../../../tests/seven/impact_ride.gd).
We recomputed all 85,922 frame intervals and 1,344 action traces from
the raw records. The following times are in milliseconds.

| Preset | Press to event, median | Event to pose, median | Pose to draw, median | Press to draw, median | Press to draw, P95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Low | 0.856 | 2.847 | 9.248 | 13.211 | 15.280 |
| Medium | 0.536 | 1.695 | 9.290 | 11.520 | 14.663 |

The total uses each press and its actual post-draw time. Component
medians need not add up to the median total. The interval following
the pose change accounted for over half of every sampled trace.
It includes the remaining engine work before the callback. It does
not isolate GPU time or measure physical input and display latency.

The first melee press in each round had a P95 of 18.812 ms on Low
and 16.430 ms on Medium. For the final melee press those figures
were 14.015 and 13.666 ms. The first engages a group and the last
occurs later in the encounter. This comparison cannot separate the
cost of a first use from the different scene load. Whole-frame P95
remains above target on both tiers.

## What remains open

The [paired lamp crops](08-web.md#paired-browser-views) show a clear
reduction in Belfry and little change in the bright end of the left
Foundry lamp. Both [sets of finger poses](13-sightlines.md#separating-paint-from-room-light)
gained shadow detail against the earlier room calculation. The
[geometry inventory](geometry.tsv) has 26 revised meshes, nine new
ones and eight unchanged references. The cab operator remains less
detailed than Seven. An [older steering test](turn-test.md) still
misses its fixed-distance threshold on the wide layout.

The playable delivery is local. The viewer checks use desktop Chrome.
There is no Android or iOS binary, physical handset acceptance or hosted
service test. The [mono conversion warning](08-web.md#matching-english-speech-in-the-web-mix)
needs speaker testing. The separate local Storage fixture passed with
an ASCII temporary path and failed with a CJK path. The service rejected
the report with HTTP 401. No ticket was filed.

## Local record

This final verification used `tmp/seven/day24/axle/closeout.151Tven3`.
The exact lists are in `pre.json` and the corresponding SHA-256 files in
`tmp/seven/day24/axle/inputs.7xxdpelx/verify.7tfimL`. See `archives.json`
and `movie.json` for the byte and time checks. The viewer observations
are in `test1.log`, `linear.json`, `shown.json` and `viewer-results.json`.
The first rejected viewer attempt is retained in `compare.log`.
`verify_numbers.py` reads the two original timing records, verifies
their hashes and regenerates the action table in the temporary directory.
