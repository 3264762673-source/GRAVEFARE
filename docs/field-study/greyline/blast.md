# Grey Line pressure bursts

## Visual direction

The organism lives in hot conduit trenches beside brackish water. At rupture the hot interior shows through a narrow split. Steam escapes along the ribs and curls into low blue-grey mist. Bright beads travel faster than the heavier shell splinters. An interrupted skirt of spray moves across the deck and dissipates. Wet soot and a pale salt edge remain at the fracture. The ground mark has no glowing centre, so a player returning to the deck can distinguish the spent site from a live warning.

## Integration

Both chapter scenes own a [GreyBlast](../../../effects/grey_blast/GreyBlast.tscn) node. While it is in the tree its provider offers three reusable slots and a material for the existing floor MultiMesh. The coordinator still selects slots in order, raycasts the deck and propagates a clear or hold. The Arsenal explosion listener skips its extra shell, sparks and flash only while this chapter provider is present. Every ordinary explosion routed through the shared director in these two chapters uses this treatment. The event contains a position and a radius, with no monster identifier.

This work changes presentation only. The monster owns the swell, warning and delayed detonation. Its existing event drives the same damage, audio and camera response. The floor contact and origin arrive in world space. The rebound is a visual approximation around the 0.7 m creature origin, with no additional physics queries.

The first glint opens the centre over 18–94 ms. After that interval all burst layers leave the central 2.5% of screen height clear in radius. The projection cap limits individual cards while crossing the blast. Hit holds explicitly freeze the slot, and otherwise the local clock compensates for slow motion. Hiding and disabling the slot at 740 ms stops all per-frame work. Two hidden samples share the existing creature prewarm view for one frame. They compile the materials without emitting an event.

| Preset | Skirt segments | Glint | Hot vents | Mist | Splinters | Beads | Triangles | Peak light energy | Visual cutoff |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Low | 12 | 1 | 5 | 3 | 4 | 8 | 66 | 0 | 22 m |
| Medium | 18 | 1 | 7 | 5 | 7 | 14 | 104 | 0.986 | 28 m |
| High | 24 | 1 | 11 | 8 | 12 | 24 | 160 | 1.45 | 35 m |

All cards in a slot share one authored surface. The material samples the existing foundry turbulence texture. Only the initial 180 ms can light nearby geometry. The light casts no shadow and fades over 10–16 m. Salt stains share one more draw and fade over 9–16 m. The saved surface data is checked by [the mesh fixture](../../../tests/induction/field_blast_mesh.gd). Its optional `-- bake` argument regenerates all three assets from the same seed.

## Test protocol

Use the project editor host as `GODOT_BIN`. Set `CHECK_OUT` to a fresh absolute directory per run. The local runs also used a separate `HOME` under each directory.

```sh
"$GODOT_BIN" --path . --headless --script res://tests/induction/field_blast_mesh.gd
"$GODOT_BIN" --path . --resolution 844x390 --disable-vsync --audio-driver Dummy --fixed-fps 60 \
  --script res://tests/induction/field_blast_lab.gd -- --language=zh angles
"$GODOT_BIN" --path . --resolution 844x390 --disable-vsync --audio-driver Dummy --fixed-fps 60 \
  --script res://tests/induction/field_blast.gd -- --language=zh --v2-seed=54 tier=high
"$GODOT_BIN" --path . --resolution 844x390 --disable-vsync --audio-driver Dummy \
  --script res://tests/induction/field_blast_cost.gd -- --language=zh
```

The coverage fixture aims a 63° camera at a 3.5 m event, 0.9 m above the origin at horizontal distances of 1.87 and 5 m. A pixel counts when any RGB channel changes by at least 0.035 against the same empty view. The axis measurement uses a radius of 2.2% of frame height. The fixture compares the primary classic explosion and the isolated chapter burst. It excludes both floor marks and other listeners. Classic CPU smoke has stochastic variation.

The chapter fixture holds progression still and places a single bloater 1.87 m in front of the player. It taps the real touch control and observes the delayed event, armour and audio signals before directly exercising the presentation pool. Captures use the first draw at or after the requested time. See `result.json` for measured ages.

The cost fixture measures consecutive wall-clock draw intervals without readback. It repeats the first 24 animation samples at fixed 1/60 s steps while the renderer runs freely. Each case discards 48 frames and retains 192. The script column measures only the calls to start and advance the effect. The full stress case also draws 24 overlapping floor marks. These isolated desktop numbers cannot establish phone frame times.

## Local results for 9a150658

Godot 4.7.2 editor host, macOS Apple M2, Compatibility renderer, 844×390, Chinese, dummy audio driver. Raw results, captures and logs are under `tmp/answer/greyblast/`. Each run used a separate home. Timing cases can overlap other desktop work and the host can queue draws. Treat the observations as a cost envelope, without interpreting small differences as GPU timings.

The primary classic effect filled all 232 central test pixels at 100 and 200 ms. All three pressure presets changed zero central test pixels from the 100 ms sample onward. The following values are the fractions of all image pixels that changed in the 1.87 m view. These include faint steam.

| Effect | 33 ms | 100 ms | 200 ms | 350 ms | 600 ms | 817 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Classic primary | 13.28% | 35.63% | 42.78% | 29.04% | 4.29% | 5.50% |
| Low | 12.15% | 6.25% | 4.60% | 3.02% | 0% | 0% |
| Medium | 12.42% | 7.29% | 8.22% | 6.10% | 0% | 0% |
| High | 12.33% | 8.56% | 10.33% | 7.69% | 0.16% | 0% |

At eye height the first version covered 22.56% at 1 m during a 152 ms crossing. The final clearance curve brought the same view to 7.71%, falling to 2.65% at 4 cm. The `angles` sweep also sampled twelve rotations, six distances from 1.0 to 2.5 m and ages of 100, 150 and 200 ms. The largest measured coverage among those 216 cases was 13.37%. All 216 left the central test pixels unchanged.

| Active effects | Draws | Triangles | Median interval | P95 interval | Script mean |
| --- | ---: | ---: | ---: | ---: | ---: |
| Empty before | 0 | 0 | 0.575 ms | 0.697 ms | 0.05 µs |
| One low | 1 | 66 | 0.569 ms | 0.686 ms | 2.32 µs |
| Three low | 3 | 198 | 0.576 ms | 1.300 ms | 3.74 µs |
| One medium | 1 | 104 | 0.621 ms | 2.024 ms | 2.78 µs |
| Three medium | 3 | 312 | 0.625 ms | 2.126 ms | 3.73 µs |
| One high | 1 | 160 | 0.610 ms | 2.021 ms | 2.14 µs |
| Three high | 3 | 480 | 0.706 ms | 1.969 ms | 5.84 µs |
| Three high with 24 stains | 4 | 528 | 0.603 ms | 0.700 ms | 3.74 µs |
| Empty after | 0 | 0 | 0.560 ms | 0.657 ms | 0.03 µs |

The two touch runs observed one 3.5 m event per encounter and the existing armour loss. Both `explosion` and `blast_big` were signalled at the exact event location and frame in both chapters. At high 60 Hz the events occurred on draws 242 and 404. At low 24 Hz they occurred on draws 218 and 292. The checks measure signal timing. They do not assess loudness or output latency.

| Evidence directory | Fixture and options | Checks passed | SHA-256 prefix |
| --- | --- | ---: | --- |
| `mesh_final` | Mesh streams and bounds, headless | 18 | `154b63f660b3` |
| `lab_final` | Coverage and rotations, 60 Hz | 340 | `1891d06e4dd4` |
| `cost_final` | Draw and triangle counts, uncapped | 18 | `9872f4cba9a1` |
| `in_high` | Both chapters, high 60 Hz | 121 | `8a8a00e13cc3` |
| `in_low` | Both chapters, low 24 Hz | 121 | `9b59dc3b1e23` |
| `touch_high` | [Contact sequence](../../../tests/induction/field_impact_response.gd), `tier=high all_kinds`, 60 Hz | 120 | `31c9a1c609eb` |
| `touch_low` | Same sequence, `tier=low all_kinds`, 24 Hz | 108 | `1d7fb8cf5e20` |
| `legacy_m1` | [Original cabinet](../../../tests/doom/m1_fxt03_explosion.gd), 1280×720 at 60 Hz | 15 | `c9e7eeb6fb76` |
| `legacy_v2` | [Original campaign](../../../tests/v2/v2_arsenal_check.gd), 1280×720 at 60 Hz | 195 | `0f4809cd78e1` |

Each run printed its expected marker with zero failures and no engine errors or warnings. Hashes refer to `result.json` except for the mesh check, which writes only `run.log`. The contact results in `touch_high` and `touch_low` matched the archived results in `tmp/answer/tactile/final_high60` and `final_low24` byte for byte. Compare `2_melee_bloater_recovered.png` and `2_melee_elite_recovered.png` between the corresponding directories to inspect the open sight line and visible elite silhouette. The source tests cover desktop rendering and simulated touch. Physical devices, browser builds and hosted sessions remain outside this sample.
