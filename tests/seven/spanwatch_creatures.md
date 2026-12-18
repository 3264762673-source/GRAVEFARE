# The flooded maintenance crews

Belfry selects four local enemy scenes in `game/induction/field_mission.gd`. The foundry reuses the same cast through `FIELD.CREATURES`. Only these variants wear the ceramic pressure tools. The earlier campaign retains its original enemies.

| Role | What survives of the old station | What moves |
| --- | --- | --- |
| Platform runner, Crook | Half a brow of fired porcelain, the remaining lamp and a loop of copper pipe | The free claw opens as the head dips. The wrist trails the elbow, then catches the return. The committed hand stays on the original strike track. |
| Cleaner, Siphon | Two green inspection lamps and two pairs of mineral gills | The shoulders draw together before the jaw plates fan out. The first release closes the wrists. The animation leaves every ancestor of the mouth socket unchanged. |
| Boiler attendant, Bellows | A broken three-spoke valve wheel across the face | The first breath lifts the arms. The lamellae then pulse with the existing pressure clock. This carrier still ruptures directly. |
| Lift keeper, Lockjaw | A sheared locking collar, an asymmetric inspection lamp and heavy copper clamps | The shoulders bank opposite each hook. The last overhead swing drops the chest and rebounds. The shoulder shells retain their own lag. |

## Art and motion

The four fittings use a single indexed surface each. All lamp glass and mineral glints use the opaque pass. The shader follows the physical head socket, carries its pits in reference space and suppresses small marks as their screen footprint shrinks. UV holds material and signed hinge gain. UV2 holds the local pin on moving plates and the normalized radial coordinates on fixed lamps. Vertex RGB carries pigment and alpha carries roughness. The masks have no additional light or shadow caster. Their visibility range ends at 22 m with 2 m of hysteresis. Fallen fittings use 14 m with 1 m of hysteresis.

The living rig updates the jaw from the actual shell state and impact, keeping the finisher contour separate from hit-stop. Near-hand motion fades by 15 m. No pose drives the actor clock, root position, collision, health or damage. Three inherited fallen scenes retain the original rigid bodies, collision settings and launch forces. The runner now plays the existing finite hit response when it tumbles. The cleaner and keeper retain their original death clips. Pressure drains as the lamp goes out. The plates shudder once at the fall and stop processing.

## Rebuild

From an already prepared and imported project, with NumPy available and `GODOT_BIN` pointing at the project editor binary, run the two offline steps. The intermediate mesh files stay under `tmp/seven/bestiary`. Repeating both steps should preserve the hashes of the four assets.

```sh
python3 tools/field/spanwatch_masks.py
"$GODOT_BIN" --headless --path . --script res://tools/field/spanwatch_pack.gd
shasum -a 256 assets/models/SpanwatchMasks/*.res
```

## Read the frames

Run one rendered client at a time. Check the result marker, the failure count and the script and shader logs for every run. The first fixture can also run headless, omitting the frame and draw comparisons. The other two require a real renderer. The inspection fixture uses staged inputs and a real deferred death handoff. The threats fixture requests attacks from the first chapter's actual enemies.

```sh
inspect_spanwatch_creatures() (
    set -eu
    export MOTION_FPS="$1" CHECK_OUT="$PWD/tmp/seven/bestiary/$3"
    export HOME="$CHECK_OUT/home"
    mkdir -p "$HOME"
    "$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy --disable-vsync \
        --fixed-fps "$MOTION_FPS" --script "res://tests/$2.gd" -- --language=en \
        >"$CHECK_OUT/game.log" 2>&1
    grep -E '^[A-Z_]+_RESULT checks=[1-9][0-9]* failures=0$' "$CHECK_OUT/game.log"
    if grep -E 'ERROR:|SCRIPT ERROR|SHADER ERROR|CHECK FAILED' "$CHECK_OUT/game.log"
    then
        exit 1
    fi
)
inspect_spanwatch_creatures 30 seven/spanwatch_creatures masks30
inspect_spanwatch_creatures 30 induction/field_deep pressure30
inspect_spanwatch_creatures 60 induction/field_threats threats60
```

Compare the bare and fitted close portraits at identical animation times. Check the upright and folded shapes, timing of the pressure lights, weapon-free limbs, the motion of each surviving mask against the falling body, and the final extinguished lamp. Inspect the attack warnings against the metalwork in the actual combat scene. A desktop viewport at phone resolution cannot establish phone performance.

## Local verification

The following checks passed on Godot 4.7.2 Compatibility, Apple M2 at 844 × 390. Fixed frame rates ensure consistent samples. The counts include repeated checks on consecutive frames.

| Script | 24 Hz | 30 Hz | 60 Hz |
| --- | ---: | ---: | ---: |
| `seven/spanwatch_creatures` | 6,584 | 7,611 | 12,178 |
| `induction/field_deep` | 2,389 | 2,736 | 4,400 |
| `induction/field_threats` | — | — | 142 |

A separate 1280 × 720 frozen lineup compared all four characters against their bare rigs. The near view went from 18 to 22 draws and from 27,657 to 30,893 triangles. At 28 m both views used 14 draws. The OpenGL GPU timer returned zero. These measurements establish a geometry and draw cost only. Rebuilding to the original resource paths preserved all four SHA-256 digests.
