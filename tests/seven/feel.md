# Seven's touch checks

Keep the left thumb running while the right thumb turns the corner, levels the
view and lifts. A second finger may land just before that lift. Count only its
movement after the handoff, even if it crossed an action button in the meantime.

The [Genshin Impact 1.6 notes](https://genshin.hoyoverse.com/en/news/detail/13423)
describe crosshair tracking for small adjustments. Its
[1.5 notes](https://genshin.hoyoverse.com/en/news/detail/12409) discuss mobile
aim sensitivity separately. The [Warzone Mobile controls overview](https://www.callofduty.com/blog/2024/03/call-of-duty-warzone-mobile-complete-control-plus-customization-controller-options)
describes camera control during simultaneous actions. Those observations led
to two local checks. A short vertical correction after a horizontal sweep
should turn as far as the same correction from rest. A gesture that crosses
an action must keep its original role. The curve and thresholds are local
choices for the first two Greyline missions.

## Replay

Use an imported project, one rendered process at a time, and a fresh profile
per pass. Run [feel_check.gd](feel_check.gd) with the same settings on both
revisions.

```sh
mkdir -p tmp/seven/feel
export CHECK_OUT="$(mktemp -d "$PWD/tmp/seven/feel/run.XXXXXX")"
mkdir "$CHECK_OUT/home"
HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --audio-driver Dummy --disable-vsync \
  --fixed-fps 60 --resolution 844x390 --quit-after 7000 \
  --script res://tests/seven/feel_check.gd -- --v2-seed=54 chapter=1 width=844 height=390
```

Repeat with `chapter=2 width=740 height=360`. Require `SEVEN_FEEL_RESULT`
with zero failures and check the engine log. The fixture enters the actual
mission, skips the introduction, then suspends enemy scheduling. It delivers
Godot touch events through the viewport and measures player yaw and pitch.
The first drag uses a single window pixel. The remaining packets use canvas
units. The safe area simulates 68 units at each side and 24 at the bottom.

## Rendered measurements

The clock tower run used a native 844 × 390 window at default sensitivity.
Gain is angular movement divided by canvas travel and touch sensitivity.

| Sample | Before | After |
| --- | ---: | ---: |
| First pixel gain | 0.495 | 0.395 |
| First vertical pixel after a horizontal pan | 0.920 | 0.395 |
| Pan of one window pixel plus 48 canvas units, radians | 0.25859 | 0.25859 |
| First pixel after an overlapping handoff, radians | 0 | 0.00438 |
| Bottom margin swipe starts a sprint | Yes | No |

The scope test stages a stationary target 5.2 degrees to the left. With the
new curve alone, a one-pixel drag to the right still moved the camera left by
0.00320 radians on the first physics tick. Manual movement now takes precedence
while the scope is held. The same drag moved right by 0.00166 radians. Drift
over the next 12 ticks stayed below 0.000001 radians. Lifting and pressing the
scope again restored assistance against the same target.

Use [field_phone.gd](../induction/field_phone.gd) for packet grouping,
rotation and sprint thresholds. Use [field_actions.gd](../induction/field_actions.gd)
and [field_phone_actions.gd](../induction/field_phone_actions.gd) for the old
campaign, action buffers, automatic refill and close-range prompts. The
fixed-step runs check input behavior. Physical reach, real touch latency and
browser gesture handling still require device tests.
