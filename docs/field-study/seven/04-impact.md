# Spanwatch • Mobile impact review

This pass covers Belfry and Foundry. The combat changes belong to the field
chapters. The release menu offers Belfry, Foundry and Settings.
The original first-person rig, protagonist and four adversaries still drive
the animations. New shoulder, forearm, wrist and finger offsets sit on top of
the existing clips. Contacts, stock, movement speed, damage and cooldowns
still come from the game.

## What to try

Begin in the hall with the red carpet. Move on the left. Press Fire and drag
horizontally, release outside its circle, then tap Melee without stopping the
turn. Near a staggered target the Fire circle becomes Execute. A fresh press
is required. Slide out with Dash. The next equipment icon is the destination
of a swap. Only the long-range optic exposes Aim. An empty magazine starts
the existing automatic reload when reserve is available.

Hold Relay until Seven's left hand comes into view. Drag to turn, slide into
Cancel to see the cross and lift there to abort. Re-enter the normal hold
before lifting to commit. After release, switch immediately. The same lamp
keeps moving, bounces and signals nearby creatures in the open. Behind a
column look for light on the stone. Turn to face a side hit while the light
fades. The crack belongs to the player's last point of armour. Life loss
has a separate note and readout.

On desktop hold and release G for the relay. In **Settings → Touch layout**
move the buttons, adjust size and opacity, or show thumb occlusion. Reset
and Apply restores the field layout. The camera strength, flash, vibration
and additional impact detail have separate settings. Reducing detail keeps
movement, actual contact time, damage direction, the warning and the lamp's
scan. [Touch layout and edge cases](../../../tests/seven/spanwatch_grip.md)
cover changing orientation, interrupted touches and cancelling the preview.

[The last shot](../../../tests/seven/day_clasp.md) checks the handoff from an
empty magazine to Execute. Held fire keeps the offer open. A fresh tap commits
the action and the unavailable controls lose their colour. The interrupted
refill credits nothing until it finishes after the action. With no reserve,
holding the primary gives one click. A new press can give the next one.

[The first turn back](../../../tests/seven/day_reentry.md) follows the right
thumb through that lock. Movement during the close-up updates the touch
position without building up speed. Once control returns, a two-unit nudge
turns by the same angle as a new touch. A tap on a grey control cannot leak
into play when the close-up ends between physics ticks.

## Decisions and tradeoffs

| Action | Starting point | Trial | Retained and why |
| --- | --- | --- | --- |
| Movement and turning | Fixed offsets and pixel travel | Stick at 16%, 74%, main at 85%, 68%, melee at 72%, 78%, relay at 87%, 42% | Use these inside the safe area and reserve the bars and reticle first. Normalize drag travel against a 1280-unit safe width. |
| Primary and secondary | 154 and 102–116 canvas units | 72 and 56 on a 360 short edge with 8 between circles | Keep the larger hit area and shift obstructed secondary actions first. The pressed finger owns its action until release or cancellation. |
| Sweep | 420 ms with a 140 ms contact, multiple target reactions | 600 ms art reference and individual stops | Keep the original attack and the 150 ms resolved contact at 60 physics ticks. Compress the wrist for about 35 ms on first contact. Six actors each react to their own event. |
| Automatic | 8.6 mm at 33 ms at 30 Hz | 15 mm at 35 ms | 15 mm at 33 ms at 30 and 60 Hz. Reduce following rises to 82%. A brief metal onset separates the first shot. |
| Heavy single | 32.8 mm at 100 ms | 40–60 mm at 65 ms | 49.4 mm at 67 ms, followed by a short settling dip. This leaves the next action free. |
| Heavy sustained | 6.4 mm at 33 ms at 30 Hz | Same broad envelope as single | 45.7 mm at 67 ms. Forearm compression distinguishes it from primary fire with the camera at zero. |
| Camera | Several overlapping impulses | 0.15° in 90 ms, 0.45° in 220 ms | Use these envelopes for light and heavy. Merge within 80 ms, take the strongest and cap additional field displacement at 0.60°. Leave aim input alone. |
| Relay | No equivalent | 120 ms presentation, 180 ms recovery | The reusable lamp leaves the hand on release. It signals at 1.27 s, reveals within 5.5 m, marks up to eight visible candidates for 1.65 s and recharges in 5 s. It deals no damage. |
| Side impact | Generic 900 ms arc | 220 ms armour and 300 ms health | Keep both times. Resolve the horizontal direction each frame. Up to three sectors survive. No direction is drawn for an unknown source. Split a crossing hit into two losses and show a 350 ms crack once. |
| Low health | Label and bar | 30% crossing | One short warning and a stable tick. The warning sits below the armour symbol so the current loss remains legible. A restored warning stays quiet. |
| Haptics | Per-hit request with 94 or 155 ms spacing | 100 ms merge | A break can override an earlier cut in [the same update](../../../tests/seven/day_buzz.md). Select once before drawing, then suppress new requests for 100 ms. A control reset requires a new touch. Physical response still needs a device. |
| Light | Broad card near the centre | Short glint and an independent narrow trace | Keep both with the flash setting. The opaque opening and off-screen viewport each prime a small sample. No fabricated attacks run during loading. |

Detailed evidence lives with the [motion tests](../../../tests/seven/weight.md),
[beacon and occlusion tests](../../../tests/seven/spanwatch_pulse.md),
[first-use draw tests](../../../tests/seven/spanwatch_glint.md) and
[light counts](../../../tests/seven/spanwatch_light.md).

## The filmed comparison

The 9.97 s continuous take and the stacked comparison use a 1280 × 720
Godot Movie Maker capture at 30 fps. Game audio is included. The stacked
version uses the newer mix by default and contains the prior mix as a second
track. The top image is a frozen copy of `00691d13` with the touch driver
added. A plain look gesture replaces the missing Relay action in that image.
The lower view was recorded during tuning. Later changes to shader priming,
arm clearance, the reserve icon and wording followed this recording.

The fixture reuses the actual hall, player, camera, contacts, movement and
touch layer. It holds the initial armoured target and the left actor still,
brings in six moving actors and injects a side hit at physics tick 345 to
reproduce overlapping feedback. It deliberately suspends mission advancement.
This is a choreographed encounter. The separate route tests run mission rules.
No timing below is inferred from the film.

## Uncaptured tests

Godot 4.7.2 host on Apple M2, Compatibility, landscape window, Dummy audio
driver, no movie writer or screen readback. Values are milliseconds between
`frame_post_draw` signals. Separate processes exercised each case. Column
**Input P95** covers the injected touch through the first submission after
a changed right-hand pose. The two caps and camera options are different
conditions, so the table cannot isolate the performance cost of the camera.

| Place | Window | Cap | Detail | Passes | Intervals | Mean | P95 | P99 | Slowest | Input P95 |
| --- | --- | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Carpet | 844 × 390 | 30 | High | 97 | 28,906 | 33.34 | 40.65 | 43.60 | 95.85 | 23.02 |
| Carpet | 844 × 390 | 60 | High, camera and flash off | 6 | 3,580 | 16.68 | 19.44 | 23.73 | 49.35 | 18.39 |
| Side window | 640 × 360 | 30 | Low | 3 | 893 | 33.36 | 39.46 | 42.03 | 117.38 | 51.71 |
| Side window, repeat | 640 × 360 | 30 | Low | 2 | 596 | 33.33 | 38.04 | 41.15 | 73.85 | 49.10 |
| Relay | 896 × 414 | 60 | Low | 3 | 1,791 | 16.67 | 21.14 | 23.71 | 40.30 | 18.82 |

The long run lasted 1,044.39 s including resets and covered 963.63 s of
active intervals. There were 1,067 shots, 194 swings, 1,356 contacts
including 485 melee contacts, 97 light pulses and 97 armour breaks.
The script observed the world heading rotate on the HUD in all 97 passes.
After each side hit the continuing drag turned the player 40.275° in this
fixture. Across the 13 physics ticks after release the largest measured
yaw change was 0.000°. Peak added camera displacement was 0.60° on the
long run and 0° with camera strength at zero.

The first and last two minutes are grouped by pass end time. P95 was
39.84 then 39.73 ms, P99 was 43.70 then 43.05 ms. Median engine allocations
were 294.86 then 295.35 MiB. The largest count of orphan nodes was 63 in
both windows. The longest gap on the carpet was in pass 40, before the
crowd arrived. The side window had a 117.38 ms first heavy frame. In the
repeat process the same frame took 33.78 ms and the next pass showed
59.03 ms. This remains a pacing risk. No run demonstrates a locked phone
frame rate.

The dial test used a second copy of the same scene with only one covered
draw disabled. The first switch measured 144.24 ms with the draw disabled
and 33.55 ms with it enabled. The next two primed switches were 36.75
and 35.34 ms. Priming moves first use under the title. It can still cost
time at entry.

| Engine segment | Observations | Median | P95 | P99 |
| --- | ---: | ---: | ---: | ---: |
| Touch injection to combat signal | 679 | 0.65 | 1.72 | 1.93 |
| Signal to first observed rig change | 679 | 2.54 | 3.66 | 5.10 |
| Rig to post-draw | 679 | 12.75 | 19.12 | 23.32 |
| End to end within this instrument | 679 | 16.15 | 23.02 | 28.47 |

The driver samples seven preselected starts per pass. The rig is already
moving and a changed joint can include locomotion. These numbers exclude
the time before event injection and after rendering. A high-speed camera
and a physical device are required to establish touch-to-photon latency.
Independent GPU time, OS temperature, sustained battery behaviour,
phone speakers, vibration and grip comfort are outstanding. Use both
landscape orientations, a muted repeat and a no-haptics repeat on a device.

## Reproduce

Use a prepared project, engine and environment from the
[project instructions](../../../README.md). Run from the project root.
Keep the output under a new directory. Each process has its own writable
home and will not touch the normal player profile.

```bash
export CHECK_OUT="$PWD/tmp/seven/impact/review"
mkdir -p "$CHECK_OUT/home"
HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --resolution 844x390 \
  --disable-vsync --max-fps 30 --audio-driver Dummy --quit-after 90000 \
  --script res://tests/seven/impact_ride.gd -- \
  width=844 height=390 --language=en seconds=1035
python3 tools/field/seven_ride.py "$CHECK_OUT"
python3 tools/field/seven_lab.py --output "$CHECK_OUT/review.html" "$CHECK_OUT"
```

Require `SPANWATCH_RIDE_RESULT` with positive checks, zero failures and
a clean error log. The report reads the event stream, frame intervals,
counters and result marker. For the short camera-off run use a 60 fps cap
and replace the last duration argument with
`rounds=6 camera=off flash=0`. For the other stations change both size
arguments and use `rounds=3 place=glass tier=low` or
`rounds=3 place=relay tier=low`. Never mix movie timings into these results.
Additional checks live in `tests/seven/relay.gd`, `contacts.gd`,
`weight.gd`, `spanwatch_grip.gd` and `pulse.gd`. The automatic fixture
suppresses vibration to avoid physical dispatch during unattended runs.

For a separate recorded pass use 1280 × 720, `--write-movie`,
`--fixed-fps 30`, `rounds=1` and `film_audio=on`. The Python converter
accepts `--movie` with the desired MP4 path and `--ffmpeg` with the
encoder path. Supply `--compare PREVIOUS.mp4 BOTH.mp4` for the stack.
The comparison uses recorded images only. To roll back a local development
change, restore the affected source paths from their preceding Git revision
in a clean checkout, prepare WebRTC and repeat the import and verification.
No previous executable or separate campaign selector is needed.
