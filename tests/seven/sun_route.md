# West window lighting survey

The test enters the live first Field chapter and lets the opening hand over
control before it pauses. The movable bridge is still down. The two sampled
banks are separated by the real gap at z = 21–27 m. A diagnostic camera uses
the current walk speed on each bank. The test never moves the player, changes
the mission or invents a crossing. The first position inside the existing
vestibule is a lighting sample. The player still spawns at (28.5, 0, 43.5).

## Setup

Use the imported checkout and the project's engine in a fresh process.
The fixture needs an isolated save directory under `tmp/seven/sun`. Each
run writes its own `result.json`, engine log and fixed-camera captures.

```bash
function survey_west_window() {
    export CHECK_OUT="$PWD/tmp/seven/sun/$1"
    shift
    mkdir -p "$CHECK_OUT/home"
    HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --resolution 844x390 \
        --audio-driver Dummy --disable-vsync --max-fps 60 \
        --script res://tests/seven/sun_route.gd -- \
        --language=en --v2-seed=54 "$@" > "$CHECK_OUT/run.log" 2>&1
    grep 'SUN_ROUTE_RESULT' "$CHECK_OUT/run.log"
}
survey_west_window study low clay walk
survey_west_window opaque low walk timed entry restart
survey_west_window shade low dark
survey_west_window air medium shaft timed entry restart stride
survey_west_window full high shaft timed entry restart
```

Require `SUN_ROUTE_RESULT` with zero failures and an engine log without
errors. Headless mode checks the survey scene, projection and camera data.
Only the rendered mode measures the light, geometry, line of sight or timing.

| Option | Visible change |
| --- | --- |
| Default | Low tier, fixed exposure, existing tone mapping and distance fog, no HUD, camera effects, grading, bloom, particles or shafts |
| `clay` | Replace visible architecture and props with neutral, untextured surfaces. Use the same aperture and pier shadows |
| `dark` | Close the directional light while retaining reflected fill and the installed fixtures |
| `shaft` | Keep the lightwell when the selected tier enables it |
| `walk` | Sample both banks at walk speed, then turn to the window and back. Save a frame every 15 route ticks and the three sweep endpoints |
| `timed` | Measure four stationary views uncapped. Each window discards eight frames and samples 100 further intervals without image readback |
| `entry` | Capture the real first-person view with the touch cluster and installed post before isolating the study |
| `restart` | Re-enter from the main menu and check the five light receivers, ten stand finishes and quality setting |
| `stride` | After `restart`, walk the player around the crate and through the light with ordinary movement input. Save five frames |
| `prior=name` | Compare the bell, nearby discs and floor reflections to an earlier capture in the sibling directory `name`. Use a matched, brighter display reference |
| `short` | Review only the door, spawn, window, runner, pier and step |

## Reading the evidence

- `west_door`, `west_spawn` and `west_return` cover the entrance from both
  directions. The relay check combines a camera frustum check with a static
  collision ray at spawn, across the north bank and at the approach.
- `west_window`, `west_runner`, `west_pier` and `west_shadow` follow the
  light from the high west wall across the old drainage plates to the
  receiving face and lee of the east pier.
- `west_side` and `west_gallery` look through the side opening and toward
  the wall behind the actual first group. `west_bank`, `west_north`,
  `west_step` and `west_relay` cover the crossing, platform and idle console.
- `west_standards` places the grey block, metal sphere and white ceramic on
  the same projected line. These props only appear in this one inspection
  frame. The metal sample analytically reflects the fixed west aperture.
- `section_floor` and `section_arm` are orthographic light samples at
  0.02 m and 1.34 m, independent of camera visibility. Red measures diffuse
  return, green the unobstructed key and blue the divided window pattern.
  The two plans span x = 17–43 m and z = 22–48 m at 20 pixels per metre.

For the small scene patches, `pins` records projected image coordinates,
mean RGB and Rec. 709 weighted display values from 0 to 255. The wider
exposure counters use the project's existing field-grade thresholds.
Read a plate beside its controls. A single dark patch may contain a railing,
a physical trim edge or the cast shadow of another surface.

## Scene controls and limits

The west source replaces the earlier east lighting study in the first
Field chapter. The campaign hall and the second chapter have their own
materials. Only the first chapter has the dark exit arch and burgundy
binding. The two banks keep the original carpet meshes, exposed drain holes,
brass rails, bridge gap and 6 cm platform edge. The dark arch reuses the
station's existing cast sections and has no collision body.

The hall had no authored lightmap atlas or reflection probes. The static
solution uses a wall projection, height-dependent fill and local analytical
reflections. There is no new light, capture pass or screen-space reflection.
The reflection visibility test uses the four solid piers and their 5.4 m
height. Small props and moving bodies are outside that approximation.
The wall cutouts use the existing lead mask. The floor, wall and iron
materials sample the existing mipmapped base colour, normal and linear
roughness and moisture textures in their existing conventions.

| Area | Control | Setting |
| --- | --- | --- |
| West opening | `daybreak.gdshaderinc` | x = 18 m datum, centre z = 39.50 m, sloping inward at (1, −0.49, −0.52) |
| Receiver key | `relay_sun(p)` | World position, two intersecting pier silhouettes, 1.25–2.30 m soft edge |
| Ambient return | `relay_spill(p)` | Entrance apron, first encounter rear wall and north platform |
| Cloth | `ground.gdshader` | 0.82–0.92 roughness, filtered herringbone and interrupted binding |
| Dry stone | `ground.gdshader` | Broad normal and 0.72–0.91 roughness, broken sheen in puddles |
| Suspended light | `Lightwell.tscn` | Density 0.059, cap 0.145, one depth read on medium and high |
| Stand reflection | `GlassHall.stand_specular` | 0.12 on the existing display lamps, original reveal radii retained |

The `GlassHall.window_enabled` inspector switch and
`set_window_enabled(active)` control local material instances.
`window_changed(active)` only fires on an actual change. Consumers can read
the initial property once and subscribe. The existing `FieldQuality`
component retains control of the lightwell's visibility. Turning the key on
cannot enable it on low. The complete static baseline is available in
commit `51c07dd6`. To review a rollback, compare its
`game/greyline/nave` with the current folder. Keep the shared include and
signal while other material owners depend on them. The local
`tmp/seven/sun/initial/nave-51c07dd6.tar.gz` contains the original scene,
material and shader files for a separate test copy.

## Observed desktop results

Godot 4.7.2 on Apple M2 used the Compatibility renderer over OpenGL 4.1,
an 844 × 390 window, fixed exposure 1.0 and the existing tone mapper
(mode 2). HDR 2D and screen-space AA were off. The low viewport used
0.75 scale with MSAA disabled. Medium and high used 1.0 scale and 2× MSAA.
The peak visible positional light count was 25 of 32 on all three tiers.
In the low reference comparison the entrance facing the hall retained
667 draws. Looking back at the new entrance casting added one opaque draw.

| Recorded set | Checks | Scope |
| --- | ---: | --- |
| `study` | 177 | 403 neutral surfaces and two beam sections, before final display tuning |
| `base1` | 146 | Initial low setting with the old station materials |
| `opaque` | 185 | Low, motion sweep, entry and restart |
| `shade` | 156 | Low with the west key closed |
| `air` | 168 | Medium with the shaft, entry, restart and actual walk |
| `full` | 181 | High with the shaft, entry, restart and matched display reference `testC` |
| `relics` | 72 | Existing rendered `tests/induction/field_relics.gd` including collection and campaign return |

The runs above passed with clean logs. Counts depend on the selected
options and the stage at which the fixture was recorded. The final
headless preflight passed 19 checks. On the first low-tier walk the centre
read 57.8 before the fast turn and 58.0 on return. The normal-speed player
run used the regular mobile view, retained camera movement and crossed
the strip near (30.14, 1.66, 33.41). At spawn the arm covers part of the
right-hand binding. Moving past the crate reveals the central strip.

| Low display sample | Previous | Key closed | Key open |
| --- | ---: | ---: | ---: |
| Door interior | 20.2 | 22.4 | 22.4 |
| Apron | 87.2 | 47.5 | 47.5 |
| Lit runner | 55.7 | 32.6 | 119.6 |
| Shaded runner | 15.3 | 45.1 | 45.1 |
| East pier face | 42.5 | 42.5 | 63.3 |
| East pier return | 42.8 | 44.6 | 81.0 |
| Floor behind pier | 6.7 | 18.0 | 18.0 |
| Gallery rear wall | 50.6 | 79.2 | 79.2 |
| Tread | 34.3 | 62.2 | 62.2 |
| Riser | 13.5 | 22.0 | 22.0 |

The matched high-tier display comparison used the same two camera poses
before and after the final enamel, lamp reflection and occlusion pass.
The closest disc's fraction above 170 fell from 13.6% to 3.6%. The
corresponding reflected patch fell from 25.9% to 7.8%. The bell retained
a mean of 95 and a 95th percentile of 170. Two floor samples had 95th
percentiles of 100.4 and 100.5 before the change and 90.1 and 70.7
afterwards. These figures describe light distribution. Player attention
requires separate observation.

| Stationary sample | Median | P95 | P99 |
| --- | ---: | ---: | ---: |
| Previous low, spawn | 4.80 ms | 8.20 ms | 8.96 ms |
| Previous low, runner | 4.56 ms | 7.82 ms | 8.06 ms |
| Low, spawn | 5.28 ms | 7.89 ms | 9.06 ms |
| Low, runner | 4.97 ms | 8.97 ms | 9.80 ms |
| Medium, spawn | 7.53 ms | 10.59 ms | 10.84 ms |
| Medium, runner | 6.69 ms | 9.15 ms | 10.85 ms |
| High, spawn | 7.80 ms | 10.48 ms | 10.81 ms |
| High, runner | 7.43 ms | 10.02 ms | 10.42 ms |

The windows measure intervals between completed desktop scene draws. Low
runner P95 increased by 1.15 ms in these short separate runs. Neither
device GPU duration nor mobile thermal stability can be inferred from
this test. Real-device views at two brightness levels and both landscape
orientations, a sustained play session and a user review of the first
wave's silhouettes remain open.
