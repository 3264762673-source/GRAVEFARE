# Spanwatch · Metal and light

[Compare the four pairs](index.html) or [watch the two introductions](../../../../export/Spanwatch-Lightwork.mp4).
The new cut uses the actual Mac data pack, English game mix and touch controls at 1280 × 720.
It runs for 773 frames at 30 fps. The cuts remove menu waits and the jump past the remainder
of the second briefing. The long playthrough and its contact sheet on the [delivery page](../spanwatch.html)
predate this change.

## Art direction

The references were [Syama Pedersen’s Astartes](https://www.warhammer-community.com/en-gb/articles/YmrLCBqO/introducing-the-next-wave-of-warhammer-animations/)
and [Erasmus Brosdau’s production notes for The Lord Inquisitor](https://80.lv/articles/w40k-lord-inquisitor-cgi-interview).
The first suggested framing the operator against a practical light and preserving a strong
helmet silhouette. The second informed how the glass, paint and bare metal share surfaces.
The suit keeps the Spanwatch green, covered bridge insignia and segmented cyan visor.
All mesh changes use the project’s own generators.

- Seven’s head went from 8,498 to 10,458 triangles. The brow projects beyond the rolled
  front plates and the visor has a finer arc. The rigid armour and articulated suit reflect
  the same high window. The contact bake still darkens recessed joints.
- The cab has 6,496 triangles. Xu Lan’s cheekbones, jaw, peak, cuff and fingers move on the
  existing controls. Isolated normal groups smooth the lenses without blending them into
  their brass seats. The brim shadow uses the face’s rest height. The two English amplitude
  curves and the rain on the pane still follow the shot clock.
- Both chapters retain the original camera, dialogue, encounter and input logic.
  The regulator and four moving or nearby meshes total 25,252 triangles. The dial shadow
  uses the actual needle transform. Ten hall lamps share the pier mesh and the original
  material. A single opaque pass shades the hood, guard bars and warm inner reflector.

## Matched captures

Baseline source bc22b3ef and updated runtime 3b409d3b. Both use the same local import
settings and gameplay tuning. PNGs are full engine frames. The two plot beats are flood
and dark at 81%. For the hall, skip the opening, wait 16 physics ticks and retain the spawn
camera. The browser and the renderer have separate checks.

| Frame | Viewport | Draws before and after | Visible primitives before → after |
| --- | --- | ---: | ---: |
| Cab | 1280 × 720 High | 24 | 137,267 → 139,827 |
| Gauge | 1280 × 720 High | 20 | 81,805 → 87,155 |
| Hall | 1280 × 720 High | 157 | 136,247 → 139,687 |
| Hall | 844 × 390 Low | 143 | 122,215 → 125,655 |

The Low hall lamp projects to (120.1, 111.8). In the same 25 × 28 pixel rectangle
at (108, 98), the 90th percentile of display luma drops from 238.9 to 195.4 and
the count above 234 drops from 233 to zero. The rest of the screen stays at the
same exposure. In the Medium dark shot, the [actor mask](../../../../tests/seven/day_exposure.md)
has 4,882 samples below 12, down from 5,206. The median rises from 26.6 to 28.2
while the count above 234.6 drops from 53 to 49. The masks are recomputed on
each version because the helmet silhouette changes slightly.

## Cost and checks

Uncapped Apple M2 warm frame intervals in milliseconds, using one client at a time.
Each row reports P95 over 120 frames after warm-up at 844 × 390. Low renders at
75% scale. The two runs use identical lenses and poses. No frame readback during timing.

| Shot | Low before → after | Medium before → after |
| --- | ---: | ---: |
| flood | 5.537 → 7.083 | 5.438 → 5.985 |
| rising | 5.871 → 5.690 | 5.923 → 5.078 |
| escape | 8.602 → 8.543 | 9.344 → 9.169 |
| dark | 5.508 → 6.014 | 5.582 → 6.144 |
| here | 5.401 → 6.035 | 4.978 → 4.997 |
| ticket | 5.644 → 6.670 | 5.901 → 5.549 |

The largest observed increase was 1.546 ms on Low flood. The new geometry adds up to
5,350 visible primitives in these story shots. No new draw calls were measured.
Desktop intervals include scheduling noise. Physical phone heat and sustained frame
rate remain unmeasured.

Repeat [the lighting checks](../../../../tests/seven/day_exposure.md) and
[the cab framing checks](../../../../tests/seven/day_cab.md) after project preparation.
Use the same rendered run_shot helper for the pressure fixture.

```bash
run_shot furnace tests/seven/furnace_check.gd FURNACE_RENDER_RESULT "" --fixed-fps 60
GREYLINE_EDITION=seven .venv/bin/python -B tools/field/greyline_pack_check.py "light-$(date +%s)" \
  --release "$PWD/export/seven-rc1" --artifacts "$PWD/export" --godot "$GODOT_BIN" --cases closeups --lang en
shasum -a 256 -c docs/field-study/seven/delivery.sha256
```

The pressure fixture passed 168 checks including the needle projection on 30 draws.
The Godot renderer loaded both client data packs and passed 336 lighting checks plus
223 cab checks per pack. Separately, Chrome exercised the Web ZIP in touch emulation
at 844 × 390 with safe insets, passing 75 checks across 47 states. The local Mac
app uses an ad hoc signature and a debug runtime. No notarization or hosted deployment.
