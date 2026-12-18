# Spanwatch • The first playable frame and the next action

The item advertised on the touch button appeared on the first rendered
frame of each accepted switch. A switch advanced the preview once.
Only Far Beacon showed Aim. In the timed trials the first Track Cutter
draw took longer than its repeat in every process. Both the opening
handoff and the first change still need attention on slower devices.

## What the player sees

Each image is the first accepted draw at 844 × 390 from the installed
Mac pack. Read across a row. The main button changes between Fire and
Slash while the smaller button shows the next item.

| Chapter | Far Beacon • Saw next | Track Cutter • Rifle next | Last Light • Sniper next |
| --- | --- | --- | --- |
| Belfry • Low | [![Aim and Fire](choices/belfry-1.png)](choices/belfry-1.png) | [![Slash and Rifle](choices/belfry-2.png)](choices/belfry-2.png) | [![Fire and Sniper](choices/belfry-3.png)](choices/belfry-3.png) |
| Foundry • Medium | [![Aim and Fire](choices/foundry-1.png)](choices/foundry-1.png) | [![Slash and Rifle](choices/foundry-2.png)](choices/foundry-2.png) | [![Fire and Sniper](choices/foundry-3.png)](choices/foundry-3.png) |

The [silhouette reader](../../../tests/seven/day_switch.md#measuring-the-actual-silhouette)
takes a live image and pauses to isolate the held object with and without
the interface. It measures the right two thirds, including a protected
circle of radius 35.1 pixels at the centre. An exposed pixel must change
by at least 26 levels in a channel when the model appears, then match
the live image to within 10 levels per channel.

Across [96 samples](grip.tsv), the 48 initial draws all exceeded the
1,521-pixel minimum. At normal settings the lowest exposed counts were
6,755 for Far Beacon, 15,916 for Track Cutter and 5,473 for Last Light.
No blade pixels entered the protected circle on the first or third draw.
One third-draw sample of Last Light at 15 Hz had two changed pixels
in the circle. This occurred in the second cycle in Foundry with the
camera reaction, extra impact detail, flashes and master sound off.

These eight processes passed 868 checks. Six used a fixed step of
30 or 60 Hz. The two reduced-feedback runs used 15 Hz to test sparse
animation sampling. They cannot measure elapsed response time.

## When the new grip arrives

Six separate [clock runs](first-draw.tsv) used a real cap without
image readback. The table shows the median interval from the scripted
tap to the first post-draw after the game accepted it. Each cell uses
three processes, including two runs with Mac data and one using Web
data in the same native renderer. These figures include the wait for
an update. They do not include physical touch or display latency.

| Item | Low, first / repeat in ms | Medium, first / repeat in ms |
| --- | ---: | ---: |
| Far Beacon | 38.398 / 37.023 | 23.956 / 18.752 |
| Track Cutter | 44.696 / 34.883 | 27.226 / 17.602 |
| Last Light | 34.766 / 34.822 | 18.954 / 17.835 |

The longest first Track Cutter measurement was 48.215 ms in Foundry
on Low. Its repeat took 36.205 ms. The sequence always visits the
same items in the same order. This sample cannot isolate a shader,
a model upload or a scheduler as the cause.

The clock runs passed 468 checks with 1,971 covered draws and 1,530
pose samples. All 36 selections began with a draw, a brace and a
settle. On the second cycle the test pressed the primary button ten
or eleven physics ticks after each switch. Both ranged actions were
accepted at tick 16. The blade responded one tick after the press.
All 18 follow-ups generated exactly one expected action and paid
the expected inventory cost. The game ran at 60 physics ticks per second.

## The opening transition

The [handoff observer](../../../tests/seven/day_handoff.gd) skips each
opening after the initial protected frames. It times the interval
from the last film draw to the first playable draw. The six
[measurements](opening.tsv) ranged from 69.476 to 74.528 ms on Low
and 50.958 to 55.540 ms on Medium. Of these intervals, 11.818–15.137 ms
fell between the pre-draw and post-draw callbacks. The entire wait
should remain visible in performance reviews.

All six runs showed the current player camera, damage layer, primary
touch button, health, armour, ammunition and objective text on that first
playable draw. Every Belfry launch recorded 16 title draws and every
Foundry launch recorded 18. The six tracked classic HUD panels generated
zero draw callbacks in the field. The observer then restored the two
other layouts and re-entered the field presentation. All 186 checks
passed in the retained set.

Two preliminary launches are excluded. The source test loads a classic
campaign theme after timing. Its resource is absent from both client
packs. The first launch failed the status strip test. The first external
fixture copied only the four fields starting with `hud_`. Its success
marker coincided with a script error for the missing overclock colour.
The final driver reads all five fields used by the [HUD](../../../game/hud/hud.gd)
from the [source palette](../../../game/data/chapters/c2.tres) into a
test resource for the layout check. The timed code and all assertions
are unchanged. No classic campaign assets were added to the package.

## The first turn after Execute

The [return test](../../../tests/seven/day_reentry.md) put one eligible
target in front of the moving player. It started a finish with a touch
on the primary button. The next turn began on open ground, on the
melee control, after passing the turn to another finger or with a
stationary thumb. A fifth route followed the elite close-up.

The [34 returns](execution.tsv) all turned by 0.24345° on a two-unit
correction, matching a fresh stroke. All 347 late samples during
the lock left zero pending turn. The correction held when each drag
arrived in one, four or eight packets. In four elite trials at fixed
100 or 165 Hz the lock ended before the next physics tick. These
steps deliberately put the two clocks out of phase.

Ten elite trials pressed an extra button during the close-up, then
pressed it again with a different finger on the first unlocked draw.
The first draw carrying a fresh physics update arrived in one or two
draws. Three trials fired once each, three changed equipment once
each, two dashed and two cancelled. No additional cut, discharge or
switch occurred. The reserve stayed at 216 throughout. The six full
and four elite-only trials passed 510 checks.

## Touch travel, safe area and cancellation

[![Touch layout](choices/layout.png)](choices/layout.png)
[![Two simulated thumbs](choices/thumbs.png)](choices/thumbs.png)

In Settings, open **Touch layout**. Move the circles, select **Show
thumbs** and apply. Test a turn while moving, then move the right
thumb over Fire without lifting it. A drag that began in the open
area keeps turning. To restore the starting positions, choose
**Reset** and **Apply**. The circles in the second image show the
estimated coverage of the thumbs.

In both [gesture runs](../../../tests/induction/field_phone.gd) a
48 × 12 canvas drag produced a 0.222436 × 0.055609 radian turn.
The largest difference when splitting the drag into four packets,
24 packets or six draws was 0.000000047 radian or less. Portrait
orientation paused input. Returning to landscape ignored contacts
begun before the rotation and accepted a fresh one.

The [layout test](../../../tests/seven/spanwatch_grip.gd) moved the
cutout from left to right and then removed it. A horizontal drag of
8.2% of the usable width produced the same 0.562819 radian turn on
all three layouts in each chapter.

### A failed check in the older steering test

The [original test](../../../tests/seven/feel_check.gd) failed one of
21 checks on both packs. One window pixel plus 48 canvas units turned
0.231114 radians, below the 0.24 threshold. These results stay outside
the passing count. This is a real difference from the earlier
[0.25859 measurement](../../../tests/seven/feel.md). The current input
code scales by the safe width before applying the curve. The two
profiles here had 1,558 canvas units, 68 reserved on each side and
1,422 usable. A fixed 48-unit drag spans 3.38% of that width.

The separate [replay change](turn-test.md) gives the older test
the same 3.75% gesture as 48 units on its 1,280-unit reference. It
keeps the original threshold and adds two checks. One physical
window pixel followed by 53.325 canvas units turned 0.257573 radians.
The two observed angles matched their independently calculated values
within 0.000001 radian. Both new runs passed all 23 checks.

The first pixel had a gain of 0.34916 horizontally. After the pan,
the first vertical pixel had a gain of 0.34920. The first correction
after a finger change turned 0.003868 radians. While scoped it turned
0.001470 radians with less than 0.000001 radian of drift over twelve
ticks. The older fixed-distance check still fails when run unchanged.
We kept the shipped sensitivity and the original source test.

### An interrupted gesture

The [pause test](../../../tests/seven/day_suspend.gd) exercised a game
pause and three simulated focus or suspension notifications while
the left thumb moved. It interrupted the [Relay preview](choices/hold.png)
and the next selection in turn. None of the 16 interrupted gestures
spent a charge, changed the selection or applied a stale turn.
A fresh release in each chapter sent one lamp. Pausing held its
position and recharge clock. A single switch in flight updated the
preview. Each lamp scanned once. All 198 requested draws arrived.

Both [touch feedback runs](../../../tests/seven/day_palm.gd) recorded
six targets on one swing and exactly one 32 ms request at amplitude
0.61 on the contact draw. Interruption, changing cutouts, toggling
vibration and loading the other chapter cleared pending feedback.
A fresh gesture worked after the load. These are dispatch checks.
The device motor and actual OS suspension remain untested.

These ten retained runs passed 644 checks, including the two
safe-width replays.

## Local light on a moving character

The [contact test](../../../tests/seven/strike_check.gd) placed two
identical armoured characters in Belfry. Both shared the same base
material. A simulated surface event near the left chest lets us
inspect the local response without moving either character. Compare
each row at full size around x 344, y 171.

| Pack and preset | Before | Normal flash | Flash off |
| --- | --- | --- | --- |
| Web data • Low | [![Low reference](choices/low-plain.png)](choices/low-plain.png) | [![Low flash](choices/low-bright.png)](choices/low-bright.png) | [![Low reduced](choices/low-limited.png)](choices/low-limited.png) |
| Mac data • Medium | [![Medium reference](choices/medium-plain.png)](choices/medium-plain.png) | [![Medium flash](choices/medium-bright.png)](choices/medium-bright.png) | [![Medium reduced](choices/medium-limited.png)](choices/medium-limited.png) |

The [reader](../../../tests/seven/day_strike_pair.py) compares each
setting with its own preceding draw. The two circles use the smaller
13.42-pixel radius, covering 566 pixels each. The table counts pixels
where a channel rose by more than 12 levels. The peak is the largest
absolute change in any channel on a 0–255 scale.

| Preset | Left, normal → off | Peak, normal → off | Right, peak |
| --- | ---: | ---: | ---: |
| Low | 178 → 13 | 193 → 58 | 0 |
| Medium | 138 → 13 | 242 → 113 | 0 |

With flashes off, a small response stays on the struck surface while
the floor reflection disappears. The matching area of the other actor
does not change. Repeating with camera response set to zero returned
the same counts, peaks and summed gains. Each of four comparisons
passed ten surface checks and three fixed-crop checks.

[![A single sweep in Belfry](choices/six.png)](choices/six.png)

In the following live swing the player reached six stationary targets
on one tick. Each target received an effect at its own contact point.
All six remained active through the second displayed frame. The player
received one wrist check and one camera request. Camera motion peaked
at 0.46° with the normal setting and 0° when disabled. All four
combinations of camera response and flashes preserved the same
wrist response samples within each preset. The seven fired shots per
run each matched an arm pose. The [eight runs](strike.tsv) passed
964 game assertions and captured 240 frames.

## What a miss sounds like

For [six moving cuts](sound.tsv) a listener in the external test
recorded the main audio requests and the field hand and surface
signals during the [same walk](../../../tests/seven/day_sweep.gd).
Camera feedback and flashes were off. Extra impact detail stayed on.
Belfry used Mac data on Low at 30 Hz. Foundry used Web data on Medium
at 60 Hz. Each row below repeats in both rooms.

| Action | Start | Nine physics ticks later | Lit draws, Belfry / Foundry |
| --- | --- | --- | ---: |
| Miss | Swing and rising wind | No contact sound | 0 / 0 |
| Soft contact | Swing and rising wind | Bite and a heavy soft hit at one point | 3 / 6 |
| Armour | Swing and rising wind | One metal ring at the contact | 5 / 9 |

The wind player was running in every case. Only the two armour hits
started the copper sample. The four actual contacts shared their
recorded location with the associated sound events. The nine ticks
represent 150 ms on the game clock. Neither the miss nor the hit
created a floor reflection with flashes disabled. These six runs
passed 127 checks.

Two further [incoming damage tests](../../../tests/seven/day_audio.md)
passed 232 checks. A break kept priority over the scan in either
event order. Disabling the layer or muting the bus stopped active
effects. The voice bus kept its gain. These tests observe requests,
playing state and placement. They cannot establish perceived loudness
or dialogue clarity. See [recorded audio](07-build.md#film-and-sound)
and [browser output](08-web.md#matching-english-speech-in-the-web-mix)
for evidence about the mix.

## Repeatability

There were 60 serial processes on Apple M2, macOS 26.5.2, Godot 4.7.2
Compatibility, window 844 × 390, VSync off, Dummy audio, English and
seed 54. Each used a new home. The [retained 56](retained.tsv)
passed 3,999 game checks and produced 360 PNG files. The four excluded
runs are the two classic HUD attempts and the two fixed-distance
turn failures described above. The reader checks are separate.
The 16 images linked from this page are byte copies of the originals.

The delivered Mac executable ran each [client pack](delivery.sha256)
using an external script. The Web data used this same native renderer.
See the [browser review](08-web.md) for Chromium. Fixed steps exercise
ordering and sample poses. The two clock tests used real caps with
no screenshots. All retained runs had the expected named result,
matching structured counts, a clean engine log and a verified runtime,
pack and script identity.

Local material is under
`tmp/seven/day24/axle/inputs.7xxdpelx/inspect14`. The trial name
in each table is its directory. Inspect `run.json` for the command and
driver hashes, `result.json` for observations and `run.log` for engine
output. The extra HUD resource, second steering gesture and audio
listeners are confined to `layout.py`, `calibrate.py` and `foley.py`
and their private driver copies. The delivery and game inputs did
not change.
