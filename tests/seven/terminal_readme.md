# Pressure reader

The two field chapters use a cast enamel gauge salvaged from the station.
The central amber slit identifies a standby machine. Two vanes carry light
from the sides toward the middle once the machine can be operated. A solid
cap above the dial marks an accepted start. The recessed bar measures
progress independently of that cap.

## Ownership and rollback

| Field scene | Reader parent | Fixture |
| --- | --- | --- |
| `game/induction/FieldBelfry.tscn` | `Generated/Navigation/Props/Relay` | `RelayReader.tscn` |
| `game/greyline/foundry/FieldFoundry.tscn` | `Machines/Valve_high`, `Machines/Valve_low` | `ValveReader.tscn` |

Each child is named `PressureReader`. Toggle its exported `enabled` property
or call `set_enabled(false)` to restore the original meshes and lamp in place.
This also clears an open mask preview. Re-enable to sample current progress.
The low and high valves have independent materials. The hand and creature
window receivers, collision, objectives, mission saves and interaction targets
remain in their original scenes.

The gauge reads the live relay's reach, the north-bank mission gate and the
existing valve availability check, including the deck restriction. A turn
can pause outside its hold radius. The last earned length stays visible.
The reader accepts the final value on the same frame that the completion
film pauses gameplay. Rotation and menu pauses freeze the inward sweep.
The ordinary campaign scenes keep their original fittings.

## Assets and inspection

The prefabs, `pressure_reader.gd` and `pressure.gdshader` are in
`game/seven/terminal/`. The mobile mesh is
`assets/models/SevenTerminal/PressureFace.res`. One opaque surface carries
1,592 triangles. The reader has no extra lights or transparent effects.
The second casting has six recessed fasteners, a 32-segment bezel,
a stepped service cover, rolled lips and a raised scale. A vertex
weight brings indirect light onto exposed bevels while leaving sockets,
the channel and the three mission signals independent. To recast,
append `-- --write` to the headless jig command, then run it again without
the flag to compare the imported arrays and the mobile triangle budget.
The shader samples one existing hall iron map and uses the shared
`game/seven/alloy/surface.gdshaderinc` functions. UV.x follows the channel
from left to right. UV.y carries paint damage, UV2.x identifies a surface
and UV2.y isolates its rolled edges.

| Control | Default | Purpose |
| --- | --- | --- |
| `sweep_seconds` | 1.55 s | Period of the available signal |
| `indicator` | 0 | Standby 0, available 1, started 2 |
| `progress` | 0 | Current machine reading, with exact 0 and 1 endpoints |
| `intensity` | 1.12 | Strength of the lit glass |
| `amber`, `ivory` | Warm and pale | Standby slit, moving vanes, fixed cap and channel |
| `paint`, `steel`, `copper`, `seal` | Local material | Enamel, exposed seams, hardware and dark well |
| `alloy_preview` | 0 | Normal 0, wear 1, channel 2, filled channel 3, metal 4, roughness 5 |

Open `tests/seven/terminal_inspection.tscn`. Select `Face` and adjust its
material to inspect a fixed, unbound reading. In a running level call
`show_mask(2)`, `show_mask(3)` or `show_mask(0)` on the reader. This keeps
the actual gameplay reading in control of the fill.

## Reproduce

Follow the root README first and set `GODOT_BIN` to the prepared editor.
Use an isolated home and one rendered client at a time. Always check both
the test marker and the engine log. The unmodified high-first foundry
checkpoint fixture and the early terminal fixture both reported four
dummy-renderer material errors in headless mode. Run the live checks with
the actual renderer.

```sh
export QA="$PWD/tmp/seven/terminal"
export HOME="$QA/home"
mkdir -p "$HOME"
"$GODOT_BIN" --headless --path . --script res://tests/seven/terminal_cast.gd

terminal_study() {
    export CHECK_OUT="$QA/$2"
    mkdir -p "$CHECK_OUT"
    script="$1"
    shift 2
    "$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy \
        --rendering-method gl_compatibility --disable-vsync --fixed-fps 60 \
        --script "res://tests/seven/terminal_${script}.gd" -- shots=off "$@"
}
terminal_study inspect inspect
terminal_study relay relay tier=low
terminal_study relay relay_medium tier=medium
terminal_study relay relay_high tier=high
terminal_study valves valves_high_low tier=low order=high_low
terminal_study valves valves_low_high tier=low order=low_high
terminal_study valves valves_medium tier=medium order=low_high
terminal_study valves valves_high tier=high order=high_low
terminal_study sequence sequence --language=en --v2-seed=55

export CHECK_OUT="$QA/budget"
mkdir -p "$CHECK_OUT"
"$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy \
    --rendering-method gl_compatibility --disable-vsync \
    --script res://tests/seven/terminal_budget.gd
```

The casting check compares the embedded geometry against the offline jig.
Only pass `-- --write` after an intentional change to the casting. The
sequence fixture writes one numbered JPEG per frame. Use a 60 Hz input
rate when encoding those frames. A local FFmpeg build can encode them
without a soundtrack.

```sh
ffmpeg -framerate 60 -i "$QA/sequence/terminal_%03d.jpg" -an \
    -c:v libx264 -pix_fmt yuv420p -crf 16 -movflags +faststart \
    -metadata:s:v:0 language=eng "$QA/terminal.mp4"
```

## Visual checks for the original 800-triangle casting

All settings used for comparison have glow, flashes, camera feedback,
vibration and sound off. The photographs hide the gameplay overlay. The
live checks place the player at repeatable stations and use the original
mission's progress, gate, death and checkpoint handling. The relay fixture
uses the touch button. The foundry fixture uses player intent and the
checkpoint menu. Fixture travel and clearing enemies are scripted.

The first relay pass revealed a foreground obstruction at the right end
of a full-width channel. The final cast reserves this corner for the
service cover. Its channel runs from local x = −0.82 to +0.19 m. The valve
reader is lower and smaller so the top cap fits in the original view of
the wheel. Neither change moves the interaction point.

The independent bench passed 41 checks. With uniform readings of 0%, 25%,
50%, 75% and 100%, the white area of the filled channel measured 0, 1,392,
2,796, 4,200 and 5,592 pixels. The whole channel occupied 5,592 pixels.
The results below use the in-game camera, with each value
averaged over a 3 × 3 patch of display luminance.

| Tier | Relay checks | Standby slit | Ready left / right | Started cap |
| --- | ---: | ---: | ---: | ---: |
| Low | 128 | 0.689 | 0.836 / 0.866 | 0.896 |
| Medium | 128 | 0.691 | 0.837 / 0.866 | 0.898 |
| High | 128 | 0.691 | 0.837 / 0.866 | 0.898 |

Use `relay/00_legacy.png`, `01_standby.png`, `03_ready.png`,
`03_inward.png`, `09_running.png` and `10_full.png` for the fixed viewpoint.
Both ends of the channel are visible in `09_mask_2.png`. In
`09_mask_3.png` the live mission read 51.39%. The two samples before its
front were 0.925 and the two after it were zero, on all tiers. Leaving
the radius held 21.16%. The bridge checkpoint reset this to zero, the
relay checkpoint restored 100%, and a fresh entry cleared it again.

Both valve orders passed at low quality. High then low passed 180 checks
at both low and high quality. Low then high passed 187 checks at both
low and medium quality. These covered the lower-floor and deck restrictions,
simultaneous material independence, pausing outside range, a full reading
at the cut, both restores and the exit. The renderer logged no material
errors. In `valves_low_high/`, compare `approach_high_0.png`,
`approach_high_1.png` and `engaged_high.png` to see all three states.

The continuous desktop take in `tmp/seven/terminal/terminal.mp4` passed
20 checks. The fixture clears the encounter before recording and walks
from outside reach using touch input. The first 56 frames show standby.
The two vanes appear at 0.93 s and activation occurs at 2.50 s. After
1.10 s of the character cut the fixture uses the existing skip action.
The last of 360 frames shows 16% earned progress. The six-second study
uses the English client with no audio or HUD. It keeps the original
mission clock.

## Timing for the original 800-triangle casting

Measurements used Godot 4.7.2 on an Apple M2 running macOS 26.5.2, OpenGL
Compatibility via Metal, 844 × 390 output. Low used 0.75 render scale and
no MSAA. Medium and high used full scale and 2× MSAA. All tiers retain
one opaque pass, the same signs, genuine progress and one iron-map sample.

The budget fixture passed 236 checks. At each station it held the actual
camera still with gameplay paused, kept the arm receiver active and
switched only the reader. Four uncaptured blocks ran in the order
original, new, new, original. Each warmed up for 18 frames and timed
120 with no frame cap or vertical sync. The tail columns take the larger
value from the two new blocks. Times are wall-clock milliseconds per frame.

| Station | Visible draws original → new | Median by block | New p95 / p99 / worst |
| --- | --- | --- | --- |
| Relay low | 185 → 175 | 2.87 / 2.56 / 2.55 / 2.63 | 5.51 / 7.11 / 8.12 |
| Relay medium | 189 → 179 | 3.15 / 2.77 / 2.57 / 2.43 | 5.27 / 6.85 / 7.00 |
| Relay high | 201 → 189 | 3.17 / 3.14 / 3.11 / 2.75 | 5.71 / 6.99 / 7.41 |
| Upper valve low | 29 → 29 | 2.15 / 2.14 / 2.15 / 2.16 | 4.70 / 6.97 / 7.66 |
| Upper valve medium | 32 → 32 | 2.27 / 2.31 / 2.22 / 2.26 | 4.80 / 6.47 / 6.72 |
| Upper valve high | 32 → 32 | 2.12 / 2.28 / 1.99 / 1.94 | 4.73 / 5.64 / 6.34 |
| Lower valve low | 22 → 22 | 1.75 / 1.72 / 1.76 / 1.71 | 4.41 / 6.03 / 6.16 |
| Lower valve medium | 24 → 24 | 2.27 / 2.30 / 2.29 / 2.28 | 4.94 / 7.24 / 7.62 |
| Lower valve high | 24 → 24 | 2.27 / 2.26 / 2.25 / 2.26 | 5.44 / 6.30 / 6.72 |

The relay removed 556 visible primitives. Each valve view added 680
primitives at the same draw count. The timing query supplied no GPU samples.
The desktop results cover fixed views. Sustained combat, device thermals,
display latency and physical phone playback still need a device check.

## Second casting and handwheel

The new 1,592-triangle reader was measured on the same desktop at the
same resolution, after the handwheel rebuild and hall lighting pass. The
instrument toggles between the stock fittings and the second casting.
Both sides now contain the new wheel. Each run keeps the arm receiver.
These measurements precede the yard rebuild. They isolate the instrument
in that revision. The original 800-triangle casting was absent.

`tmp/seven/terminal/dayTurnBench` passed 242 checks over 4,320 measured
draws in nine views. Each row gives the two enabled medians and the
slower enabled tail in milliseconds, using the four blocks described above.
GPU samples were unavailable.

| Station | Stock → enabled draws | Enabled medians | P95 / P99 / worst |
| --- | --- | --- | --- |
| Relay low | 185 → 175 | 2.41 / 2.52 | 5.87 / 7.14 / 7.49 |
| Relay medium | 189 → 179 | 3.03 / 3.12 | 6.74 / 6.99 / 7.09 |
| Relay high | 201 → 189 | 2.52 / 2.19 | 5.89 / 6.88 / 7.00 |
| Upper valve low | 29 → 29 | 2.12 / 2.13 | 6.34 / 6.59 / 6.85 |
| Upper valve medium | 32 → 32 | 2.18 / 2.17 | 5.55 / 7.13 / 7.82 |
| Upper valve high | 32 → 32 | 2.06 / 2.03 | 5.45 / 6.28 / 6.41 |
| Lower valve low | 22 → 22 | 1.76 / 1.77 | 5.07 / 6.38 / 6.39 |
| Lower valve medium | 24 → 24 | 1.80 / 2.31 | 4.82 / 6.05 / 6.35 |
| Lower valve high | 24 → 24 | 2.28 / 2.34 | 4.89 / 6.11 / 6.52 |

The relay removed 1,070 visible primitives. Each valve added 1,472. The
high-first check on high completed 180 assertions after the wheel rebuild.

## Keeping the instruments readable during nearby impacts

Only the three field instrument bodies belong to `residue_exempt`. Their
collision boxes are wider and deeper than the visible fittings. A quad on
the front plane can cover an active vane, while a quad on the top can hover
above the handwheel. The group prevents surface deposits from the spray ray,
the delayed pool and a hard fragment landing. The collision remains solid.
A ray ends there even when the receiver declines the mark.

After import, use `field_study` from [the yard comparison](day_yard.md).
The residue study uses its own live level geometry and needs no control mesh.

```sh
field_study facetGuardAfter low terminal_residue --fixed-fps 60
field_study facetGuardMed medium terminal_residue --fixed-fps 60
field_study facetGuardHigh high terminal_residue --fixed-fps 60
```

The comparison at `tmp/seven/day24/facetGuardFrags` failed the three
instrument checks before the filter. Each actual instrument received a
directional mark, a pool and a fragment print. The relay spray used cell 5
at (30.30, 2.03, 10.51), in front of the face at Z = 10.03. Compare
`relay_contact.png` and `upper_contact.png` to the same filenames under
`facetGuardAfter`. All three tiers passed 94 checks each with
`TERMINAL_RESIDUE_RESULT`. Each instrument took zero marks. Each nearby
floor retained all three, and the physical fragments still struck their
target bodies.

The two independent low relay runs (`facetGuardBell` and
`facetGuardBellRepeat`) passed 128 checks each. The available vanes read
0.836 and 0.865 on the original three-by-three samples in both runs. The
medium lower-first and high upper-first Foundry routes passed 187 and 180
checks. These runs keep the original wait times and thresholds. Airborne
effects can still cross the sight line.
