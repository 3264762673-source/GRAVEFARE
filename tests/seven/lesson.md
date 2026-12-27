# Seven’s touch lessons

The [lower strip](../../game/induction/guidance.gd) shares its panel rectangle
with the route marker. Its ring follows the live button, even when a notch
moves the controls. It yields to a held finger, a disabled action and the
button’s own cooldown. Starting the floating stick over the strip hides the
strip until the contact ends. A close-range finisher has its own prompt on the
melee button and needs a fresh press. Holding Fire keeps shooting.

Orders supplies the confirmed result. A mint check draws in 140 ms and cues
the existing UI sound once at 120 ms. The two amber arcs contract and fade
over 1.65 seconds. A paused valve calls the player back. Once the player returns,
the wheel continues without another press.

## Rendered checks

Use a prepared and imported project. Run the [fixture](lesson_check.gd) with a
fresh profile per pass, a rendered window and fixed 60 Hz steps. An example for
a narrow English phone follows.

```sh
mkdir -p tmp/seven/lesson
export CHECK_OUT="$(mktemp -d "$PWD/tmp/seven/lesson/play.XXXXXX")"
mkdir "$CHECK_OUT/home"
HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --audio-driver Dummy --disable-vsync \
  --fixed-fps 60 --resolution 640x360 --quit-after 7000 \
  --script res://tests/seven/lesson_check.gd -- --language=en --v2-seed=54 \
  width=640 height=360 chapter=1 quality=low
```

Repeat with `chapter=2 valve=low` and `chapter=2 valve=high`. Also check Chinese
at 844 × 390 on high quality and English at 1024 × 768 on medium. Require
`SEVEN_LESSON_RESULT` with zero failures and no engine errors. Inspect the PNGs
alongside the panel and target rectangles recorded in `result.json`.

- Chapter one holds the mission scheduler while stepping between lessons.
  Actual viewport contacts drive the stick, firing, camera, blade, reload,
  switch, scope, execution and dash. A staged incoming hit exercises the
  player's defence calculation. Scope practice needs an uncleared bridge.
  Melee needs a reachable enemy. Verify that reloading, aiming and distant
  devices hide the strip. The lever sample checks the light at four
  times against the same view after it settles. The measured values are
  distance from the button rim in canvas units and summed red-channel gain.
- Chapter two checks that the fork is clear of premature instructions.
  It then places the player at the requested valve, taps Use, and moves
  the player outside the interaction radius and back. The mission controls
  progress.
- These runs check simulated touch and cue dispatch. Check physical reach,
  audible balance, browser controls and continuous play separately.
