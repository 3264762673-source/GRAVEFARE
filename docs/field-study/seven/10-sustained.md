# Spanwatch • Sustained combat in the Mac package

This rehearsal repeats the same combat in Belfry with a real clock,
without movie recording or image capture. It uses the [exported Apple
Silicon pack](07-build.md), a fresh profile, seed 54 and an external
touch driver. It holds the mission in place while it resets the
encounter. See the [campaign tests](../../../tests/seven/day_routes.md)
for both complete levels, the [short comparisons](09-installed.md#drawing-combat-without-recording-a-movie)
for the first-use delays and the [browser review](08-web.md) for Web.

## Conditions

Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility, OpenGL 4.1 on
Metal 90.5. The output is 844 × 390 pixels with a 1558 × 720 logical
viewport. Low requests 0.75 scale for 3D, about 633 × 293, with MSAA
off. Medium requests full scale with 2× MSAA. These are viewport
settings. The internal texture dimensions were not queried. Glow,
camera response and full flash strength are on. VSync is off and
the audio driver is Dummy.

Frame times measure intervals between successive post-draw signals.
We include the first round, exclude resets and keep long frames.
The first and last 120 seconds are windows on the elapsed timeline.
Node and static memory figures compare ten complete rounds near each
end after the first. Resident memory and thermal pressure come from
the host every twelve seconds, including other activity on the Mac.
Thermal pressure is a category. The GPU timer returned no useful data.

Each of the seven attack measurements per round starts at a scripted
press and ends at the post-draw callback after the arm pose changes.
They exclude physical touch sensing, display scanout and speaker
latency. All timing tables use milliseconds. The P95 and P99 columns
use the nearest rank. No handset results are available.

## Low, 30 fps cap

[`day24SustainLow`](pacing-low.tsv) completed 96 rounds in 1,032.72 s,
including 953.674 s of active draws. All 1,736 engine checks
passed. The run recorded 28,704 draws for as many updates
and all 672 attack traces. The window could draw at every round end
and was out of focus at each check. Maximum turn drift after release
was zero. The driver counted 192 swings, 480 melee contacts,
96 lamp activations and 96 armour breaks.

| Sample | Count | Median | P95 | P99 | Peak |
| --- | ---: | ---: | ---: | ---: | ---: |
| All draw intervals | 28,608 | 33.408 | 35.683 | 37.724 | 47.713 |
| First 120 s | 3,326 | 33.401 | 35.765 | 39.412 | 47.610 |
| Last 120 s | 3,326 | 33.408 | 35.642 | 37.697 | 45.115 |
| Rounds 2–11 | 2,980 | 33.408 | 35.733 | 39.305 | 47.610 |
| Rounds 87–96 | 2,980 | 33.405 | 35.613 | 37.708 | 45.115 |
| Attack to post-draw | 672 | 13.211 | 15.280 | 18.616 | 20.908 |
| First melee press to post-draw | 96 | 14.261 | 18.812 | 20.908 | 20.908 |
| Last melee press to post-draw | 96 | 12.983 | 14.015 | 14.970 | 14.970 |

P95 was 2.350 ms above the 33.333 ms budget.
Intervals over two target periods numbered 0. The largest
interval was in round 45 at sample 54, offset 0 from
`approach`. A nearby event identifies timing only. This trace
cannot attribute the peak to a specific effect.

During the [six-enemy arrival](../../../tests/seven/impact_ride.gd)
the interval P95 was 39.788 ms. Of 13 intervals longer than
45 ms across the run, 11 coincided with the start of the wave.
The fixture requests all six enemies on one tick.

The median draw count was 758, with 237,915 median primitives.
First and last two-minute median resident memory values were
1113.7 and 1114.1 MiB. Median engine static memory in
rounds 2–11 and 87–96 was 267.73 and 268.01 MiB,
respectively. Median node counts were 4,720 and 4,720. Median
orphan counts were 63 and 63. The host pressure
samples recorded 86 nominal.

The next table takes the largest of three intervals beginning at
each cue. The first measurement is for round one. The others
summarize rounds 2–96. The break and pulse can share a frame.

| Cue | First | Later median | Later P95 | Later peak |
| --- | ---: | ---: | ---: | ---: |
| First burst | 36.79 | 35.72 | 37.76 | 42.71 |
| Melee | 43.80 | 35.63 | 39.00 | 41.18 |
| Relay preview | 41.16 | 34.73 | 36.34 | 38.03 |
| First swap | 41.31 | 35.55 | 37.04 | 37.71 |
| Armour break | 38.73 | 35.81 | 37.40 | 40.38 |
| Pulse | 38.73 | 35.81 | 37.40 | 40.38 |
| Heavy swap | 33.69 | 35.73 | 37.56 | 40.19 |

## Medium, 60 fps cap

[`day24SustainMedium`](pacing-medium.tsv) completed 96 rounds in 1,032.77 s,
including 955.182 s of active draws. All 1,736 engine checks
passed. The run recorded 57,410 draws for as many updates
and all 672 attack traces. The window could draw at every round end
and was out of focus at each check. Maximum turn drift after release
was zero. The driver counted 192 swings, 480 melee contacts,
96 lamp activations and 96 armour breaks.

| Sample | Count | Median | P95 | P99 | Peak |
| --- | ---: | ---: | ---: | ---: | ---: |
| All draw intervals | 57,314 | 16.646 | 20.473 | 21.035 | 32.554 |
| First 120 s | 6,661 | 16.642 | 18.815 | 19.597 | 26.132 |
| Last 120 s | 6,662 | 16.632 | 18.190 | 19.090 | 26.167 |
| Rounds 2–11 | 5,970 | 16.642 | 18.867 | 19.585 | 26.132 |
| Rounds 87–96 | 5,970 | 16.632 | 18.191 | 18.866 | 26.167 |
| Attack to post-draw | 672 | 11.520 | 14.663 | 16.406 | 18.821 |
| First melee press to post-draw | 96 | 13.466 | 16.430 | 18.821 | 18.821 |
| Last melee press to post-draw | 96 | 11.361 | 13.666 | 14.501 | 14.501 |

P95 was 3.806 ms above the 16.667 ms budget.
Intervals over two target periods numbered 0. The largest
interval was in round 16 at sample 149, offset 6 from
`sweep`. A nearby event identifies timing only. This trace
cannot attribute the peak to a specific effect.

During the [six-enemy arrival](../../../tests/seven/impact_ride.gd)
the interval P95 was 20.704 ms. Of 25 intervals longer than
25 ms across the run, 21 coincided with the start of the wave.
The fixture requests all six enemies on one tick.

The median draw count was 977, with 258,621 median primitives.
First and last two-minute median resident memory values were
1112.1 and 1112.7 MiB. Median engine static memory in
rounds 2–11 and 87–96 was 267.88 and 268.30 MiB,
respectively. Median node counts were 4,707 and 4,707. Median
orphan counts were 63 and 63. The host pressure
samples recorded 86 nominal.

The next table takes the largest of three intervals beginning at
each cue. The first measurement is for round one. The others
summarize rounds 2–96. The break and pulse can share a frame.

| Cue | First | Later median | Later P95 | Later peak |
| --- | ---: | ---: | ---: | ---: |
| First burst | 19.06 | 18.57 | 22.05 | 22.52 |
| Melee | 23.88 | 18.55 | 21.94 | 23.11 |
| Relay preview | 18.80 | 19.00 | 21.52 | 21.85 |
| First swap | 23.02 | 18.29 | 20.77 | 21.71 |
| Armour break | 17.94 | 18.57 | 20.57 | 21.13 |
| Pulse | 17.05 | 17.95 | 20.57 | 20.87 |
| Heavy swap | 19.67 | 18.29 | 21.88 | 22.13 |

## Why the full Medium P95 exceeds both end windows

The [twelve-round blocks](pacing-windows.tsv) show changes in pacing
during the run. Medium P95 reached 20.878 ms in rounds 73–84 and then
fell to 18.227 ms in rounds 85–96. Low P95 ranged from 35.608 to
35.751 ms across its eight blocks. Using just the first and last
two minutes would miss the larger variation on Medium.

We also paired every interval with its immediate successor in the
same round. A longer interval was often followed by a shorter one.
On Medium, 5,395 intervals exceeded 20 ms and had a following sample.
Of these, 5,382 were followed by an interval below 16.667 ms.
On Low, all 128 intervals over 40 ms with a following sample were
followed by an interval below 33.333 ms. These thresholds are 120%
of the corresponding target periods. All individual intervals stay
in the original distributions, including the last one in each round.

The table gives the Pearson correlation between consecutive intervals
and the P95 of their two-sample means. Each pair overlaps the next.
Even if a short interval follows a long one, the player can still
see the delay. The counters do not tell us whether the driver, the
cap or the game caused the alternation. Both tiers exceeded their
individual frame budgets at P95.

| Tier | Adjacent pairs | Correlation | P95 of pair means, ms |
| --- | ---: | ---: | ---: |
| Low | 28,512 | −0.3715 | 34.703 |
| Medium | 57,218 | −0.9229 | 17.241 |

Both runs recorded the same counts for all seven event types,
including 1,342 contacts and 838 hits on armour. In both tiers,
the start of the six-enemy wave accounted for most of the largest
delays. This is a useful place to measure first on a phone.

## Repeat the check

Run from a prepared checkout. Choose a unique tag and keep the window
drawable. Run one renderer at a time and leave the checkout revision
unchanged through the test. Use `--fps 60 --tier medium` for Medium.

```sh
export GREYLINE_EDITION=seven
app="$PWD/export/Spanwatch/Spanwatch.app/Contents"
tag="belfry-low-$(date +%Y%m%d-%H%M%S)"
.venv/bin/python -B tools/field/seven_steady.py "$app/MacOS/godot-runtime" "$tag" \
  --pack "$app/Resources/game.pck" --tier low --fps 30 --rounds 96 \
  --size 844x390 --profile full --camera on --flash 1 --place carpet
.venv/bin/python -B tools/field/seven_sustain.py "tmp/seven/steady/$tag"
```

Require a clean engine log and `SPANWATCH_RIDE_RESULT` with zero
failures, then the steady result and [sustained audit](../../../tools/field/seven_sustain.py).
Check coverage and the number of successful traces. A process exit
code alone is insufficient. The local timing logs, raw intervals and
display counters are in `tmp/seven/steady` under each run name above.
The additional audit and per-round table generator are in
`tmp/seven/day24/axle/inputs.7xxdpelx/inspect11`.
