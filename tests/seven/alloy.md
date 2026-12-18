# Field finishes and mobile lighting

Use [the independent casting](alloy_study.tscn) to tune the coating, then run
[the live route](alloy_route.gd) through both Field missions. The route retains
the player camera, rig, level collisions and ordinary movement. It holds mission
progression and temporarily removes the HUD, shake, grading, adjustment and glow
to isolate the contribution from the room. The first walk and return are
continuous. The detail views after that use fixed poses. The separate twins
test uses normal gameplay presentation.

## What receives light

- [RoomLight](../../game/seven/alloy/receiver.gd) listens for level entry.
  It selects GlassHall in the first mission and PressureHall in the second.
  Level signal and window switch work happens on changes. There is no
  per-frame script on the receiver.
- The two pilot scenes are `assets/models/FieldGauntlet/V2-ARMS-Field.tscn`
  and `game/seven/impact/HandOff.tscn`. The former uses Liner and Cuff.
  The latter uses Cuff and Seal on the sleeve and wrist. Both retain the
  existing near-depth scale of 0.6. The handoff palm, relay light, cinematic
  costume, camera, bone transforms and contact timings are unchanged.
- The FieldXeno, FieldSpitter, FieldElite and FieldBloater scenes apply the
  room to their articulated carapaces. The scout shell, heavy plate and
  deep crust sample the final vertex after the hinge and distal motion.
  Existing skin, membrane transmission, pressure, readiness and local hit
  overlays retain their owners. The two elite instances share the underlying
  `char1` material. Each movable plate keeps its own local shader material.
- [The room calculation](../../game/seven/alloy/room.gdshaderinc) samples the
  world position of the actual surface. Return light varies across the door,
  gallery, central aisle, high deck and pump tunnel. The nave shares
  `relay_sun`, `relay_pane` and `relay_bars` with the west glass. The mill uses
  `roof_at` and its two strip positions. The two maps overlap in world space.
- The hall has no authored reflection capture or lightmap set. A roughness-
  dependent angular rectangle and softened arch approximate the missing room
  reflection. It is static in world space. The panes account for the two
  piers. The approximation omits small blockers, moving props and transient
  reflections. Godot still shades installed and short-lived lights. No new
  light, capture pass, screen read or new texture was added.

## Tunable material values

The controls are in [coating](../../game/seven/alloy/coating.gdshaderinc)
and [the near cuff](../../game/seven/alloy/Cuff.tres). The preview uses one
opaque surface with 6,436 triangles, rounded lips and four independent
finishes. The source colour uniforms and glove atlas are colour managed.
Casting colour channels are linear edge, rubbed area, oxidation and
visibility. UV2.x assigns the finish. The cuff reads its existing sheet IDs.

| Finish | Metal | Roughness | Near colour in source space |
| --- | ---: | ---: | --- |
| Blue-grey enamel | 0 | 0.52 | 0.145, 0.244, 0.259 |
| Exposed steel | 1 | 0.31 | 0.401, 0.440, 0.466 |
| Worn copper | 1 | 0.442 | 0.529, 0.345, 0.215 |
| Copper oxide | 0 | 0.784 | 0.158, 0.242, 0.226 |
| Rubber | 0 | 0.776 | 0.088, 0.094, 0.102 |

The steel and copper inspector values affect the corresponding layers.
`finish_detail` controls the low-amplitude roughness grain and rubber folds.
The grain has a maximum offset of 0.046. The filtered roughness floor rises
to 0.48 on small features. A single `alloy_wear` value drives paint colour,
metalness and roughness. The rolled lips use a local 4 mm inset with a 1–6 mm
falloff. Computing this distance after interpolation keeps broad plates clean.
The casting can switch `alloy_gray` on to compare gloss with equal pigment.

## Inspection and fallback

Use `set_enabled(false)` on the scene's `RoomLight` to restore the original
arm materials or the original shell lighting. `set_enabled(true)` brings the
room contribution back. To disable it for newly spawned instances, clear the
exported `enabled` flag in the six affected scenes. Other modes select zero
room contribution. No project settings change is needed.

`GlassHall.set_window_enabled(false)` disables the common aperture and keeps
the environmental return. Use `RoomLight.set_window_enabled(false)` for a
receiver-only A/B pair. These toggles change neither exposure nor geometry.

| `RoomLight.show_mask` | Image |
| ---: | --- |
| 0 | Normal finish |
| 1 | Exposed wear |
| 2, 3 | Slot and filled slot. Wrist indicators use a fixed slot. The terminal owns actual progress. |
| 4, 5 | Metalness and roughness |
| 6, 7 | Candidate edge and local rub |
| 8 | Direct room contribution after occlusion |
| 9 | Local visibility or shell silhouette |

The shell shaders support 0, 8 and 9. The remaining channels apply to the
finish shaders. Use [surface](../../game/seven/alloy/surface.gdshaderinc) for
the independent slot, wear and mask functions. The fill endpoint at zero is
fully dark and the endpoint at one is fully lit.

## Repeatable checks

Prepare the project with the root [README](../../README.md). In an imported
checkout with `GODOT_BIN` set, run each capture in a fresh output directory.
The image checks use Pillow and NumPy. Each script must emit its own positive
check count with zero failures and a clean engine log.

```bash
function inspect_field_alloy() {
    local tag="$1" script="$2" rate="$3"
    shift 3
    local -a clock_args=()
    if [[ "$rate" != realtime ]]; then
        clock_args=(--fixed-fps "$rate")
    fi
    export CHECK_OUT="$PWD/tmp/seven/alloy/$tag"
    mkdir -p "$CHECK_OUT/home"
    HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --resolution 844x390 \
        --audio-driver Dummy --disable-vsync --rendering-method gl_compatibility \
        "${clock_args[@]}" --script "res://tests/seven/$script.gd" -- \
        --v2-seed=54 --language=en "$@" > "$CHECK_OUT/log" 2>&1 || return 1
    grep -E 'RESULT checks=[1-9][0-9]* failures=0' "$CHECK_OUT/log" || return 1
    ! grep -E 'ERROR:|leaked at exit|Failed to load' "$CHECK_OUT/log"
}

inspect_field_alloy slot alloy_masks 60
inspect_field_alloy handles alloy_receivers 60
inspect_field_alloy casting alloy_study 60
.venv/bin/python tests/seven/alloy_measure.py "$CHECK_OUT"
inspect_field_alloy single_cost alloy_study realtime cost
for tier in low medium high; do
    rate=60
    if [[ "$tier" == low ]]; then rate=30; fi
    inspect_field_alloy "walk_$tier" alloy_route "$rate" "tier=$tier"
    .venv/bin/python tests/seven/alloy_walk.py "$CHECK_OUT"
    inspect_field_alloy "budget_$tier" alloy_budget realtime "tier=$tier"
done
inspect_field_alloy pair_60 strike_check 60 quiet
.venv/bin/python tests/seven/alloy_walk.py "$CHECK_OUT" pair
inspect_field_alloy pair_30 strike_check 30
.venv/bin/python tests/seven/alloy_walk.py "$CHECK_OUT" pair
```

The optional `alloy_build.gd` regenerates `alloy_cast.res`. Keep the casting
and its test fixtures out of production scenes.

## Observed results

Desktop rehearsal on Apple M2, macOS 26.5.2, Godot 4.7.2 editor host,
GL Compatibility over Metal. Output PNGs were 844 × 390. HDR 2D was off.
Exposure stayed at 1.0 with the authored tone mapper. The image analysis uses
display-code luma in 0–1. A clipped pixel has any channel above 0.986.

1. The first casting buried the rubber grooves. Adding a directional roof
   return restored their gradient but clipped 1.68% of the polished ball.
   Fading the mirror peak from 0.74 to 1 as roughness grows from 0.08 to
   0.27 retained the window divisions and brought clipping to zero. The
   rubber crop regained a 0.091 p95–p05 span.
2. With unchanged exposure, the shared band showed mean luma of 0.086
   on the dark sample, 0.291 on the grey block, 0.264 on metal and 0.501
   on porcelain. Metal p99 reached 0.836. Closing the aperture changed
   the lit half of the casting by 0.162 on average and the other half by
   0.0002. Five viewing angles verified moving reflections and a fixed wear
   pattern. The chart passed 30 checks, casting 39 and image readback 24.
3. On the first wrist trial, the cast colours under the near lamps clipped
   7.85% of visible hand pixels at the centre and 9.47% on the turn.
   Lowering the indicator from 0.34 to 0.18 and darkening the metals
   brought those to 2.69% and 3.70%. Broader steel and copper lobes at
   0.35 and 0.49 increased the affected areas to 3.05% and 3.85%. The
   final cuff retains 0.31 and 0.442 with a dimmer palette and interrupted
   wear, yielding 1.61% and 2.41% in the same trial pose.
4. All three final quality runs passed 173 scene checks and 63 image checks
   each. The camera followed the same five walking stations as
   [the window survey](sun_route.md) on the central runner at x ≈ 30.14,
   turned and walked back. Zero p95 direct-light gain was observed at
   the entrance, return, both occlusion controls, mill entry and tunnel.
   The four individually masked shells each had positive mean gain.
5. The paired hit tests passed 117 checks at 60 Hz with shake off and 116
   at 30 Hz, plus three chest image checks each. In equal 73 × 36 chest
   crops the struck side changed 76 and 73 pixels above 12 code values.
   The second actor's chest had zero channel delta in both captures.

| Fixture rate and tier | 3D scale | MSAA | Centre direct p95 | Mill strip direct p95 | Normalized highlight x before → after turn |
| --- | ---: | --- | ---: | ---: | --- |
| 30 Hz low | 0.75 | Off | 0.0628 | 0.0622 | 0.536 → 0.659 |
| 60 Hz medium | 1 | 2× | 0.0614 | 0.0605 | 0.524 → 0.666 |
| 60 Hz high | 1 | 2× | 0.0614 | 0.0605 | 0.524 → 0.666 |

## Uncaptured timing

The budget fixture uses the same entry, poses, neutral camera and tier
settings. It holds each view still with the game clock paused and rendering
active. Four blocks run with the receiver off, on, on and off. Each block
waits 18 frames, measures 120 and reads the final visible scene counters.
Display synchronization and the frame limit are off. The wall times below
are per-block medians in that order. The tail columns take the higher of
the two enabled block p95, p99 and worst values respectively, in ms.
The trial passed 112 checks per tier. The visible draw and primitive
counts were unchanged across the four blocks at each station.

| Tier and station | Draws | Primitives | Off / on / on / off medians | Enabled p95 / p99 / worst |
| --- | ---: | ---: | --- | --- |
| Low centre | 527 | 102,600 | 4.31 / 4.60 / 4.53 / 4.42 | 7.14 / 8.40 / 8.94 |
| Low row | 557 | 131,864 | 5.05 / 4.99 / 5.10 / 5.11 | 7.97 / 8.71 / 8.88 |
| Low strip | 113 | 110,741 | 3.04 / 2.72 / 3.07 / 3.07 | 6.08 / 7.12 / 7.73 |
| Medium centre | 693 | 101,742 | 6.59 / 6.17 / 6.24 / 5.96 | 9.27 / 9.69 / 9.98 |
| Medium row | 768 | 131,876 | 6.95 / 6.79 / 7.53 / 6.72 | 10.31 / 11.85 / 11.95 |
| Medium strip | 125 | 120,557 | 3.11 / 3.70 / 4.03 / 2.84 | 5.75 / 6.91 / 7.34 |
| High centre | 790 | 103,104 | 6.29 / 6.32 / 6.21 / 6.32 | 9.27 / 9.74 / 10.05 |
| High row | 888 | 131,876 | 7.08 / 7.17 / 7.05 / 7.46 | 10.05 / 10.41 / 10.49 |
| High strip | 126 | 120,797 | 3.15 / 3.31 / 4.15 / 3.33 | 6.21 / 7.00 / 8.02 |

The isolated casting stayed at one visible draw. The OpenGL timing query
returned no usable GPU times. The budget JSON preserves wall and viewport
CPU samples by block, leaving GPU timing null. The mill showed the largest
movement in medians, particularly at medium quality. Remeasure that view on
a target phone under sustained load before choosing a mobile frame budget.
These desktop results describe fixed poses. Physical-device frame pacing,
thermals, touch latency and on-device recording remain unverified here.
