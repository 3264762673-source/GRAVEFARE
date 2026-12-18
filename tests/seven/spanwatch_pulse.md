# Spanwatch pulse presentation

Both field chapters keep the three original slots. The existing relay
provides its local list of scanned actors and calls
`GreyBlast.prime_pulse(at, weight)` immediately before the existing event.
Only a release in the same frame at that position consumes the tag. The
director owns dispatch, slot choice, holds and floor marks. This effect
emits no signals and writes no character materials, targeting or damage.

| Age | Visible response |
| --- | --- |
| 0–35 ms | A compact ivory centre with a warm edge meets the deck, the nearest pier and one visible mask. Scene geometry hides the centre. |
| 35–140 ms | The centre contracts. Open folds of flame separate and a band of dust slows at the floor. The warm reflection fades. |
| 140–450 ms | Dark folds rise. The low edge clears first and the sight opens. A few fragments continue along the original directions. |
| 450–1500 ms | Faint ash and warm grains drift up, leaving the lower silhouette and floor visible. All slots in use retire individually. |

## Controls and limits

- Set `GreyBlast.pulse_enabled` to false to clear tagged presentations
  and use the original 740 ms release. The same fallback handles missing
  or expired tags. A flash weight of zero disables the warm lamp, fitting
  and transient reflections while retaining muted motion.
- Low uses the original low mesh, one flipbook cell per sample, no depth
  read, no second smoke roll and no lamp. Medium and high interpolate two
  cells, reuse one short lamp per slot and soften intersections. Setting
  `GreyBlast.soft_intersections` to false removes depth sampling at any
  tier without changing the mesh or lamp budget.
- The original 192 × 192 RGBA8 texture contains sixteen 48 × 48 cells
  with separate interior, roll, rim and density channels. To reproduce
  the compressed 60,738-byte resource run `cinder_atlas.gd` with
  `-- bake_cinder`. The default invocation compares every texel. A reused
  station steam texture breaks up the finer edges. Neither branch reads
  scene colour or refracts the whole view.
- Vertex colour carries edge density and lifetime. The soft shader
  unprojects depth with the Compatibility clip range and compares the two
  positive view distances in metres. The fade width is 0.13 m for folds,
  at most 0.05 m on the floor. Low uses a thin floor sheet and a graded
  trailing edge. All branches taper near the lens and clear a central
  circle by 140 ms.
- One floor query and 24 horizontal queries sample stationary surfaces at
  release. The four cardinal samples select a nearby vertical face. At
  a pier edge, a large difference between adjacent rays uses the closer
  surface. Dust checks that limit per fragment, including on the coarse
  mesh. This approximation can miss moving cover or thin objects between
  the 15-degree samples. The lamp is range-limited and casts no shadows.
- Up to three instances share the same contact draw. The moving reflection
  uses the nearest visible mask within 3.6 m of the pulse, checking clear
  paths from both the camera and the source at selection. A mask moving
  more than 1 cm is checked again against cover on the source side.
  Losing the target retires that highlight for the rest of this release.
- A new bright release within 2 m removes the preceding pulse's lamp,
  drops its smoke to 58% immediately and clears the roll over 80 ms.
  Distant events stay independent. Muted events leave other lamps alone.
- The clock uses the scale that produced the incoming frame interval.
  Holds pass zero speed. A pause freezes age and restores the current
  scale on resume. Physics can advance before the first draw, so a fresh
  glint samples at most 18 ms on that first image. Age continues unchanged.
  The 1500 ms cutoff also clears the lamp, instance count and actor link.
  The [title pass](day_cloud.md) prepares the current sheet below the map
  and covers later quality changes. A low start draws the depth-aware
  variant once in the hidden view when `prepare_quality_raise` is enabled.
  Disable `soft_intersections` to exclude depth from both views. Low play
  always uses the thin sheet and leaves the pulse lamp off.

### Material parameters

The scene and slot live in `effects/grey_blast/GreyBlast.tscn` and
`Jet.tscn`. Their scripts own `cinder/clock.gd` and `cinder/receivers.gd`.
The two local materials `cinder/thin.tres` and `cinder/deep.tres` use their
matching shaders and share `cinder/sheet.gdshaderinc`. The contact pass
uses `brine.gdshader`. The original release uses `vent.gdshader`.

| Parameter | Owner and value |
| --- | --- |
| `burst` | Per slot. Age in seconds, reveal radius in metres, random turn, fade range of 22 / 28 / 35 m by tier |
| `pulse` | Per slot. Flash weight in [0, 1], measured height above the floor or −1, current smoke weight |
| `cuts` | Six vectors of four sector distances in metres. An open sector stores 12 |
| `book`, `turbulence` | Shared `cinder/Boil.res` and `../grey_steam/Swirl.res` |
| `fade_width` | Depth-aware path only. Positive view distance, default 0.13 m |
| `pulse_contact` | Age and flash weight. A negative age selects persistent salt marks |
| `pulse_energy`, `pulse_seconds` | Jet defaults of 1.45 and 0.18 s. Low disables the lamp and medium scales base energy by 0.68 |

## Reproduction

Run from an imported checkout with `GODOT_BIN` pointing at the local engine.
Use an isolated home under `tmp/seven/cinder` for the rendered tests. Inspect
each run for engine errors, a result marker and zero failures. A zero process
exit alone does not establish a pass.

```bash
for script in seven/cinder_atlas seven/cinder_check seven/cinder_replay \
              seven/spanwatch_pulse induction/field_blast_mesh
do
    "$GODOT_BIN" --headless --path . --fixed-fps 60 \
        --script "res://tests/$script.gd"
done

function render_pulse_check() {
    local tag="$1" script="$2" rate="$3"
    shift 3
    local -a clock_args=()
    if [ "$rate" != 0 ]
    then
        clock_args=(--fixed-fps "$rate")
    fi
    export CHECK_OUT="$PWD/tmp/seven/cinder/$tag"
    mkdir -p "$CHECK_OUT/home"
    HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --resolution 844x390 \
        --audio-driver Dummy --disable-vsync --max-fps 60 "${clock_args[@]}" \
        --script "res://tests/$script.gd" -- --language=en --v2-seed=54 "$@"
}

for hz in 30 60
do
    render_pulse_check "chapter$hz" seven/cinder_chapters "$hz"
done
render_pulse_check dry seven/cinder_replay 30 high dry sparse
render_pulse_check mutedLow seven/cinder_replay 30 low dim sparse
render_pulse_check muted seven/cinder_replay 60 high dim sparse
for tier in low medium high
do
    render_pulse_check "study$tier" seven/cinder_replay 0 "$tier" timed budget
done
for tier in low high
do
    render_pulse_check "near$tier" seven/spanwatch_pulse 0 "$tier" timed
    render_pulse_check "original$tier" induction/field_blast 60 "tier=$tier"
done
```

## Test coverage

The isolated tests and the two live routes exercise different paths.
The latter use synthetic touch input through the real on-screen control
with mission staging held still. The actor, capsule, bounce, scan and
original event use their production code. The test pauses mid-effect and
returns to the menu before the plume has dissipated. The paused title may
retain the current chapter. The next selection must free its old pool.

| Test | Scope | Passed checks |
| --- | --- | ---: |
| `cinder_atlas` | Cell variation, bounds and exact reproduction | 22 |
| `cinder_check` | Clock at 24–144 Hz, polar profile, lost, hidden and moving masks | 117 |
| `cinder_replay` headless | Holds, pause, changes of scale, overlap, interrupted tier and tag changes | 83 |
| `spanwatch_pulse` headless | Original three-slot contract | 28 |
| `field_blast_mesh` | Geometry and bounds | 18 |
| `cinder_chapters` | Both maps at fixed 30 and 60 Hz | 80 per rate |
| `field_blast` | Previous encounter on low and high | 121 per tier |
| `cinder_replay high dry sparse` | Forced depth-free branch at fixed 30 Hz | 224 |
| `cinder_replay dim sparse` | Zero flash on low at 30 Hz and high at 60 Hz | 221 per tier |

Chapter one used low and a flash weight of 1. Chapter two used medium and
0.38. Both first draws showed the core at 18.0 ms on the 30 Hz simulation
and 16.7 ms at 60 Hz. These are effect ages read on the draw signal. The
images are `chapter1_core.png` and `chapter2_core.png` in each chapter run.

The replay anchors one real Relay scan at (34.34, 0.19, 33.90) in the first
station. The front, pier and aisle views inspect the same paused slot at
eleven ages. No new event, UI, arms, grade or glow enters those comparisons.
The FieldXeno uses its chase animation, with the root advanced on a fixed
path across the source at 600 ms. Maximum ankle rotation was 38.76 degrees.
The off-axis exposure turns the camera at that same instant to move the
entire lower silhouette outside the central fade.

The lower 85 cm mask comes from pixels where the bare actor differs from the
empty scene by at least 12 on a mean absolute RGB scale from 0 to 255. A
pixel is counted as preserved if adding the plume changes it by less than
10. The test requires at least 60 pixels and 80% preservation in each view.
Compare `front_0600.png` and `off_axis_0600.png` against their
`_no_smoke.png` counterparts. The behind-pier floor comparison uses a
0.19 m radius around (39.56, 0.13, 33.90) at 232 ms, where the original
wave had already passed through the stone.

## Desktop observations

These runs used Godot 4.7.2 Compatibility on Apple M2, macOS 26.5.2,
OpenGL 4.1 Metal and an 844 × 390 viewport. Low requested 0.75 scale
(approximately 633 × 292) without MSAA. Medium and high requested full
scale with 2× MSAA. Each replay passed 166 checks in its own new process.

| Tier | Deck / pier / mask, mean increase at 0 ms | Rear centre at 0 ms | Rear dust at 232 ms | Front legs at 600 ms | Off-axis legs at 600 ms |
| --- | --- | ---: | ---: | ---: | ---: |
| Low | 48.61 / 43.43 / 42.06 | 0 | 0 | 99.34% of 916 px | 99.63% of 1080 px |
| Medium | 57.38 / 33.44 / 39.31 | 0 | 0 | 99.64% of 835 px | 99.41% of 1011 px |
| High | 62.30 / 33.62 / 40.19 | 0 | 0 | 99.64% of 822 px | 99.39% of 989 px |

Receiver values measure positive mean RGB changes on the 8-bit image after
hiding the sheet. The rear dust value uses absolute changes with and without
the sheet. For the earlier build the pier increase was 2.95 low and 4.22
high. The rear dust difference was 5.80 low and 6.36 high. Recheck the same
location in `front_0000_light.png`, `front_0000_no_light.png`,
`pier_0000.png` and `pier_0232.png`. The 86 ms pier increase with flash at
zero stayed below 0.04 in both tiers. The recorded mask is a local fitting
and the original gameplay reveal remains untouched.

The closest tested off-axis leg pixel was 99 px from the image centre, past
the 58.5 px outer fade. At 140 ms and later the largest mean change inside
the central circle was 0.34 or less. A nine-position camera sweep at 232 ms
changed at most 6.67% of sampled pixels by more than 10. Looking away and
moving 37 m out left the sheet invisible. The near and distant five-view
test passed 122 checks each on low and high. Peak positional lights were 22
and 24 respectively, below the Compatibility limit of 32.

### First activation

The timed route skips the isolated fixture and enters through the real title.
The survey camera uses the room's original output for the first release.
The title warms the active mesh and shader. This estimates the first use in
a new process with existing OS and driver caches. It excludes the cost of
the title itself. The room and actor are paused, gameplay HUD and grading
are off and the world glow setting is retained. Each row has 24 settling
draws, 32 preceding intervals and 14 observed intervals after a single
`RelayCast._pulse` call. There is no screenshot during those intervals.

| Tier | Previous P50 / P95 ms | Dispatch µs | First three intervals ms | Slowest of 14 intervals, ms | Repeat first three intervals ms |
| --- | --- | ---: | --- | ---: | --- |
| Low | 3.32 / 6.32 | 328 | 7.31 / 3.45 / 3.38 | 7.31 | 3.59 / 3.12 / 3.10 |
| Medium | 5.21 / 7.68 | 399 | 6.32 / 5.12 / 5.10 | 7.88 | 5.28 / 4.75 / 5.34 |
| High | 5.14 / 8.29 | 312 | 5.67 / 5.64 / 5.11 | 8.42 | 5.21 / 4.83 / 6.20 |

After obtaining the comparison images, the test restores the room output and
replays only the visual pool at the same point and seed. This second pass
omits scan, event dispatch and audio. Turning off glow before the first use
can select another set of unprimed Compatibility shaders. Earlier diagnostic
runs with that change reached 45–96 ms. A port with a different output format
should warm that format and measure again.

### Recurring cost

The visual window repeats the first 400 ms at 60 animation samples per
second. Each case takes 192 uncapped draw intervals after 24 settling draws.
The full pool adds one sheet draw, one contact draw for three receivers and
one existing floor-mark draw. The other passes each switch off one component.
Timings use the interval between consecutive `frame_post_draw` notifications.

| Tier | Empty / full peak draws | Full P50 / P95 / P99 / worst ms | P95 with sheet / contacts / lamp / glow individually disabled, ms |
| --- | --- | --- | --- |
| Low | 237 / 240 | 3.13 / 5.75 / 7.73 / 8.33 | 6.13 / 6.09 / already off / 5.85 |
| Medium | 298 / 301 | 4.22 / 7.13 / 8.70 / 9.11 | 6.40 / 6.76 / 6.62 / 6.93 |
| High | 309 / 312 | 4.87 / 7.13 / 8.06 / 8.41 | 6.96 / 6.46 / 6.97 / 6.56 |

The separate close-range sweep omits the persistent floor-mark draw.
Three overlapping slots added six draws and 210 low or 492 high triangles.
The slower P95 across its paired 144-frame windows was 5.71 ms low and
8.67 ms high. Short-window differences include CPU scheduling and driver
variance. GPU duration, native phone performance, sustained play and thermal
behaviour remain unverified.
