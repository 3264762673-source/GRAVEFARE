# Field gauntlet motion

The arm modifier listens to the existing combat events. It works on the
authored first-person skeleton after the clip has played. Both chapters use
the same rig and field feedback resource. Timing, equipment selection and
contact resolution stay with the player and equipment system.

## Review the movement

* Begin a sprint and release movement on a footfall. The leading shoulder
  lowers immediately. The other hand carries forward on the stop even when
  the heel lands on that tick. Side steps alternate the weight.
* Dash in either direction. A successful dodge reverses the lean before
  either hand settles. The screen centre should remain usable through the
  plant.
* Cycle equipment. The leading hand starts at once, the second hand catches
  the weight and both hands settle. A shot accepted on the return from quick
  melee takes priority over the catch.
* Compare a miss, ordinary contact, weak point and defeat. Watch the support
  hand compress and the fingers close. A group hit uses the strongest
  response once. Looking through the scope suppresses the extra motion.
* Alternate sweeps. The edge approaches from opposite sides and passes
  through centre once. Resistance requires a confirmed hit. The returning
  hand lowers before it comes back across the body.

The field profiles reduce camera shake and remove their extra FOV pulses.
The shared high-tier and multiple-kill effects remain in the feedback
director. The quiet-camera check covers standard contacts in tiers 1–3.

## Repeat the checks

Use the prepared project and Godot binary from the root README. The isolated
scene loads the real player, clips, gauntlets and feedback director. It drives
the skeleton manually and emits synthetic contact outcomes. The checks record
the bones at `modification_processed` before the engine restores the clip pose.

```sh
export CHECK_OUT="$PWD/tmp/seven/weight/manual"
export MOTION_FPS=120
"$GODOT_BIN" --headless --path . --audio-driver Dummy --fixed-fps "$MOTION_FPS" \
  --resolution 844x390 --script res://tests/seven/weight.gd -- mixed
```

Require `SPANWATCH_WEIGHT_RESULT` with positive checks, zero failures and
clean engine output. Inspect `result.json` in `CHECK_OUT`. Remove
`--headless` for a rendered run with load, contact, release and return
captures. The rates drive the sampled poses. Measuring device performance
requires a separate real-time run.

| Argument after `--` | Display rates in Hz | Sweep clock |
| --- | --- | --- |
| `narrow`, `std`, `wide` | 24, 30, 60, 120 | One step per frame at 55°, 63° and 80° base FOV respectively |
| `mixed`, `offset` | 24, 27, 30, 45, 48, 60, 90, 120, 144 | Project physics rate with initial phases of 0 and 0.7 ticks |

`distance_per_depth` is the lateral distance from the existing edge marker
to the camera axis divided by depth on the first frame after resolution.
Smaller values place the crossing closer to the reticle. `recovery_gap`
uses the nearest sample after 270 ms to catch a second crossing.
`repeats` counts wrist motion below 0.1 mm between frames during the central
90–270 ms of the arc. These are presentation measurements.

For live gameplay, run the existing `tests/induction/field_hands_dusk.gd`,
`field_motion.gd`, `field_balance.gd`, `field_actions.gd` and
`field_phone_actions.gd` with rendering enabled. The isolated fixture leaves
actual control handoffs, level loading, target selection and finishers to
these checks.

## Calibration

The field equipment still accepts the same inputs and resolves each attack
on the existing clock. The short sweep uses 420 ms with contact due at
140 ms. Its first hit at 60 physics ticks per second resolves at 150 ms.
The 600 ms example in the art direction provided the sequence of poses.
The camera stays responsive while the hand absorbs a hit.

| Pose | Starting point | Trial | Retained behaviour |
| --- | --- | --- | --- |
| First sweep | A shared clip lifted the hand above the target during contact | Guiding the edge alone still let the tip pass within 7% of screen height on the return | Alternate the diagonal, lead the right wrist and fold the tip down on recovery. The rising stroke turns earlier than the backhand to clear the target without holding a pose. |
| Resistance | Every target could add feedback during one motion | A separate stop for each victim would hold the wrist past the last target | Check the first confirmed contact for 35 ms with the clip still advancing. Add 9 mm at the wrist on a soft hit and 15 mm on armour, then ease the check away. |
| Automatic | The first peak arrived on the first sampled frame | Shape a 15 mm rise over 35 ms and reduce subsequent rises to 82% | Offset the shared spring by the distance still required. Fade back to it over the release to avoid a second throw. |
| Heavy | The two models reached very different depths | A 65 ms envelope peaked at 83 ms on a 48 Hz display. Early cuts in the correction exposed a second rise of about 6 mm. | Start the 46 mm arc with a 61 ms rise. The underlying rig supplies the remaining lead into the visible crest. Retain shoulder pressure across rapid shots. |
| Screen motion | The field profiles added 0.30°, 1.45° and 0.48° of FOV on impacts | Read the hit in the hands and reduce shake | Zero extra FOV from these profiles. Shake scales are 0.29, 0.52 and 0.17 for automatic, melee and precision. |

The measurements below use the right wrist in camera space. Each row starts
with a settled model and one accepted shot. The response includes shared
animation and rig motion. Zero camera strength isolates the hands.

| Model | Detail off, 30 Hz | Detail off, 60 Hz | Detail on, 30 and 60 Hz |
| --- | --- | --- | --- |
| Automatic | 0.86 cm at 33 ms | 1.02 cm at 17 ms | 1.50 cm at 33 ms |
| Heavy single | 3.28 cm at 100 ms | 3.28 cm at 100 ms | 4.94 cm at 67 ms |
| Heavy automatic | 0.64 cm at 33 ms | 0.76 cm at 17 ms | 4.57 cm at 67 ms |

The heavy single was sampled out of its scope. Its scoped pose suppresses
the extra impulse for the entire report. Scope eligibility remains in the
equipment data. The heavy automatic is exercised in the fixture without
changing either chapter's loadout.

The additional arguments `tablet` and `panoramic` exercise 520 × 390 and
900 × 390 headless windows. Combine each with `narrow`, `std` and `wide` at
30, 60 and 144 Hz. The tests project both wrists and the segment between
the edge and tip markers. A radius of 9% of screen height reserves an
18% central diameter. Inspect the actual silhouettes, trails and flashes
separately in a rendered capture.

## Field sound and live contacts

`tests/seven/contacts.gd` enters the first chapter. It uses a short burst
against a real elite and matches the metal sound to the resolved position
and physics tick. It then records six distinct targets, one feedback burst,
one camera request and one resistance window. Repeat with `-- quiet` to
check that the camera receives the request and the resulting angle stays at
zero. The inherited result marker is `FIELD_HANDS_DUSK_RESULT`.

```sh
export CHECK_OUT="$PWD/tmp/seven/weight/live"
"$GODOT_BIN" --path . --audio-driver Dummy --fixed-fps 60 --resolution 844x390 \
  --script res://tests/seven/contacts.gd -- --v2-seed=54 --language=en
export CHECK_OUT="$PWD/tmp/seven/weight/quiet"
"$GODOT_BIN" --path . --audio-driver Dummy --fixed-fps 30 --resolution 844x390 \
  --script res://tests/seven/contacts.gd -- --v2-seed=54 --language=zh quiet
```

`impact_detail` also controls the new close and spatial audio layers.
Switching it off restores the earlier sound palette, including the original
hurt cue. Camera strength operates independently. Mission and dodge cues
can reclaim the two borrowed voices at any time. A missed swing retains
the air sound. A hit uses the resolved body region or existing surface
metadata. The melee system emits no wall event on a miss, so a turn near
a wall cannot invent a collision.

Run the isolated sound test with no user argument for cue checks. Use the
following real-time captures to compare the mix. The result marker is
`SEVEN_FOLEY_RESULT` in each case.

```sh
for mode in stock mix
do
  export CHECK_OUT="$PWD/tmp/seven/weight/listen/$mode"
  mkdir -p "$CHECK_OUT"
  "$GODOT_BIN" --headless --audio-driver Dummy --path . \
    --script res://tests/seven/foley.gd -- "$mode"
done
```

In two runs the early mix measured −13.1 to −13.0 LUFS with true peaks
between −4.0 and −2.3 dBTP. The detailed version measured −14.6 LUFS with
true peaks between −5.4 and −5.3 dBTP. These are isolated 44.1 kHz stereo
captures without dialogue or music, before the field limiter. Listen for a
single low tail at the start of a held burst, a shorter steady rhythm and
a distinct closing sound on release.

## Review results

The 48 isolated runs cover three viewport shapes, the FOV limits and
fractional display cadences. In 240 sweeps, no pair of adjacent wrist
samples in the main strike repeated within 0.1 mm. The minimum projected
clearance from the centre was 10.17% of screen height along the returning
edge segment and 17.81% at the wrists during reports.

A second pass inspected the rendered silhouettes during a sideways dodge,
counter-lean and plant. A tall reversal could cover up to 8.5% of the
reserved central disk at 30 Hz. Moving the peak shoulder pitch from +2.5°
to −0.5°, then reducing the plant lift from +1.45° to +0.16°, cleared
that disk in the isolated 30 and 60 Hz captures on both sides. A stronger
counter-lean still clipped the edge on the right. These measurements
compare the models to a solid background at 844 × 390 with a 63° base FOV.
Effects in the full encounter can still pass through the centre.

The rendered first-chapter test registered two hits on an elite. The
first touched the exposed head and the second hit the torso. Only the
second carried the ring, with the same location and physics tick. The
following sweep registered six victims, one pulse request and one wrist
check. The camera reached 0.46° with normal feedback and 0° with feedback
silenced. The peak hand response was 0.8836 in both runs. The two-chapter
test also checked the low preset and frame timing of the field accents.
All display tests here ran on the desktop renderer. Testing device
latency, frame pacing and controller rumble requires physical hardware.
