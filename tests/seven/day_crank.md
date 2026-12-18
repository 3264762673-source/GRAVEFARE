# Belfry bridge lever

Only the first field chapter overrides the common lever. The player approaches
from the west. In this installation the housing's positive Z points west.
The inherited rod ran along local Y. At rest the grip centre sat at world
X 17.155 m, behind the front face. During a pull the shaft passed through
the centre of the signal at about −20.8 degrees.

The new arm runs along local Z with a 460 mm reach. At rest the grip
centre is now at world X 16.284 m, on the player side. The existing
switch still owns its pivot, easing, ±50 degree stops, 450 ms duration,
interaction, sound and one-shot signal. The marker remains at
(16.58, 1.55, 25.5). The collider remains 0.9 × 1.5 × 0.7 m.
The separate split and joined brass rings still follow bridge power.

## Castings

| Part | Triangles | Detail |
| --- | ---: | --- |
| Housing | 1,262 | Rolled rim, panel returns, inset fasteners |
| Fixed drum | 640 | Stepped shoulders and bearing caps |
| Lamp guard | 992 | Four chamfered stays, rolled crown, open signal windows |
| Stone plinth | 542 | Stepped foot with a flat seat |
| Red guide | 92 | Recessed channel |
| Shaft | 336 | Ferrule and narrow neck |
| Cross grip | 768 | Turned ends and two grooves |
| Signal glass | 400 | Same 80 mm radius, smoother silhouette |

The first three share a single iron surface. The previous separate
axle mesh stays hidden. The five imported surfaces and the glass
replace seven primitive meshes. This accounts for 5,032 triangles
in place of 540. Each of the four measured views submitted the
full additional 4,492 primitives.

The lamp seat has 124 mm of flat radius. The guard is 107 mm at its
widest radius, overlaps the case by 2 mm and clears the glass by
6 mm. The eye rays from the corner and west approaches retain
77.4% and 86.7% of the projected sphere respectively. The centre
stays clear. A continuous conservative bound puts the arm at least
24 mm in front of the case. The actual minimum of 201 sampled poses
is 34 mm. The offline checks also cover winding, vertex fans, closed
edges and intersections between non-adjacent housing faces.

## Reproduce

Use the repository Python environment with NumPy and Pillow. The
four original bridge meshes still bake byte for byte with the shared
OBJ writer. For the rendered comparisons use the **study_field** shell
function from [day_valves](day_valves.md#reproduction) and fresh tags.

```bash
set -eu
tool=tools/field/belfry_hoist
.venv/bin/python -B "$tool/check_body.py"
.venv/bin/python -B "$tool/check_lamp.py"
.venv/bin/python -B "$tool/bake.py"
bash tools/install_webrtc_native.sh
engine-cli check import --project "$PWD"
engine-cli check scripts --project "$PWD"
python3 tools/check_client_dependencies.py --godot "$GODOT_BIN"
for tier in low medium
do
    study_field "crank-$tier" day_crank "$tier" DAY_CRANK --fixed-fps 60 chapter=1 images
    .venv/bin/python -B tests/seven/day_crank.py "$work/crank-$tier"
done
for tier in low medium high
do
    study_field "crank-cost-$tier" day_crank "$tier" DAY_CRANK --max-fps 0 chapter=1
done
```

## Signals and exposure

The original disc used an unshaded, constant colour. The first lit
glass trial with attenuation 1.4 clipped both active signals and
increased spill on the housing. With the light radius reduced from
2.2 to 1.38 m and attenuation set to 0.58, the next trial still
saturated the centre. The final version also softens the two active
tints. The switch controls the same three states on its local material
and the existing light. A low emissive component (0.26) keeps the
signal legible across the unlit side. No extra lamp or post process
is involved.

In the two signal pairs only the bulb and pool change. Freeze the
same room, live lamp state, castings, arm and ring. Sample the
interior of the glass and the strip directly below it. Values are
encoded channel levels out of 255. Use red when ready, green once
pulled.

| Quality | State | Lens median, original / current | Housing mean, original / current |
| --- | --- | ---: | ---: |
| Low | Ready | 255 / 212 | 129.5 / 77.3 |
| Low | Pulled | 255 / 202 | 124.9 / 68.4 |
| Medium | Ready | 255 / 218 | 132.2 / 79.6 |
| Medium | Pulled | 255 / 209 | 125.9 / 69.2 |

For the four approach views, hold the new geometry and glass fixed.
Compare the original iron to the pressed iron with a black and white
mask on the casting. All eight masked regions returned without
a pixel moving by more than five code values after restoration.
At Low, median luma went from 8.0 to 18.0 at the side and 12.7 to
25.8 at the front. At Medium these pairs measured 13.6 to 22.3
and 18.4 to 29.9. The corner still has very dark recesses at Low.
These tests disable camera kick, grading, glow and the HUD.

Each preset passed 157 engine and 26 image checks. One real interaction
started the bridge after a locked press was rejected. The 27 rendered
steps at fixed 60 Hz travelled monotonically through centre to the
down stop. A repeated press, reset and restore emitted no further pulls.

## Stationary cost

The first design put the guard, drum and housing on separate draws.
The Medium run failed the draw budget at west (+4) and side (+3).
Combining the three fixed parts and reducing the lamp pool brought
every station below its original draw count. The final check requires
no increase, identical draw and primitive counts across repeats and
the exact change in visible geometry.

Use Godot 4.7.2 Compatibility on Apple M2 at 844 × 390, uncapped
with vertical sync disabled. At each station run original, current,
current and original without screen reads. Discard 18 warm draws and
take 120 wall intervals per block, 1,920 per quality. These are the
maxima of the block statistics in milliseconds. Each pair lists the
original first.

| Tier | Draws saved | Median | p95 | p99 | Peak |
| --- | ---: | ---: | ---: | ---: | ---: |
| Low | 2–4 | 4.506 / 4.564 | 6.529 / 6.737 | 6.979 / 7.197 | 7.064 / 7.430 |
| Medium | 2–4 | 6.497 / 6.530 | 7.434 / 7.228 | 7.968 / 7.832 | 8.125 / 7.953 |
| High | 2–3 | 6.608 / 6.666 | 7.353 / 7.206 | 7.923 / 8.072 | 8.728 / 8.923 |

The largest median increased by at most 0.058 ms. Low p95 rose
0.208 ms. All 48 blocks and 5,760 intervals are included. The three
processes passed 206, 187 and 186 checks respectively. The count
depends on the number of rendered frames during the subsequent 450 ms
pull. The stationary measurements exclude entry and motion. Phone
performance, touch latency and GPU timing remain separate questions.
