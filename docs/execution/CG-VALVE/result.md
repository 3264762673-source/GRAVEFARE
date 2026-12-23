# CG-VALVE • Local valve checks

The local validation entry is `tests/seven/cg_valve_take.gd` at `3f1b8339`. It covers first closure in both routes in [F06L](../../handoff/cg-1223/briefs/F06L.md) and [F06H](../../handoff/cg-1223/briefs/F06H.md). It adds only a test script and this report. This is a station test, using the creator’s fixed stations, invulnerability, an opening skip and scripted local policy responses. It measures actual game rendering at 864 × 486. The coordinator owns master capture, frame-to-file alignment, stereo review and final acceptance.

## Reproduction

Use the isolated project with base `1a4510f0`, the supplied creator files and this check. The baseline alone lacks the live cue and its fixture. Use a fresh private home per run. Do not run in a player's profile. Run one row at a time. The engine checker provides private storage and the output directory. Capture time is simulated time.

```sh
bash tools/install_webrtc_native.sh
engine-cli code check --project "$PWD" --file tests/seven/cg_valve_take.gd --write --json
engine-cli check scripts --project "$PWD" --timeout 240
engine-cli check run --project "$PWD" --script "$PWD/tests/seven/cg_valve_take.gd" \
  --fps 30 --label cg-valve-v001 --resolution 864x486 --timeout 210 -- \
  --language=en --v2-seed=54 order=high_low profile=standard
engine-cli check run --project "$PWD" --script "$PWD/tests/seven/cg_valve_take.gd" \
  --fps 60 --label cg-valve-v001 --resolution 864x486 --timeout 210 -- \
  --language=en --v2-seed=54 order=low_high profile=still movie film_audio=on
```

Replace only order and profile for the rows below, using the matching rate. The 60 fps checks use the movie assertions and enable the game's capture audio policy. Neither checker invocation writes an AVI. For the coordinator's direct writer, use a unique, newly created private `$TAKE` under ignored scratch, with `$TAKE/home` already created and the same project prepared. Use `$GODOT_BIN` from Studio. This recipe leaves the real gate in the **private raw capture**.

```sh
env HOME="$TAKE/home" CHECK_OUT="$TAKE" GREYLINE_EDITION=seven "$GODOT_BIN" \
  --path "$PWD" --disable-vsync --windowed --resolution 2560x1440 \
  --write-movie "$TAKE/raw.avi" --fixed-fps 60 --quit-after 2800 \
  --log-file "$TAKE/take.log" --script res://tests/seven/cg_valve_take.gd -- \
  --language=en --v2-seed=54 order=high_low profile=standard movie film_audio=on
```

For every run require `CG_VALVE_TAKE_RESULT checks=N failures=0`, clean logs, `result.json` with `ok=true`, and an empty `trace.json` issues list. Reject partial or stale output. The trace reports every visible draw after render and state snapshots separately. At lock the previous draw is still the last completed image. Only the first observed cue draw can start the clip. The process marker for gate may follow the first rendered ticket by one frame.

## Evidence

Studio engine-cli 0.1.38, Godot 4.7.2.stable.editor_host.custom_build, OpenGL 4.1 Metal 90.5 Compatibility, Apple M2, windowed. The bundled native WebRTC install succeeded. Import `20261223-152008-import-9b69` and script check `20261223-152051-scripts-bde6` returned `ok` with 1828 scripts and zero script failures, no reported engine errors or project drift. The separate fast code tool formatted this file and reported one nonblocking line-length warning. Its API build remains incomplete because the bundled WebRTC extension lacks native class API metadata. Only the engine script check establishes compilation.

| Profile | Order | fps | Checks | Draws | First X, mm | Peak abs Y, mm | Light | Chips / mist | Frozen s |
| --- | --- | ---: | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| standard | high_low | 30 | 52 | [645, 685) | 4.5390 | 13.8536 | 1.323629 | 96 / 12 | 15.200 |
| still | low_high | 60 | 55 | [1167, 1248) | 0.0000 | 0.0000 | 1.446086 | 96 / 12 | 16.300 |
| lowflash | high_low | 30 | 52 | [645, 685) | 4.5390 | 13.8536 | 0.330907 | 96 / 12 | 15.200 |
| low | high_low | 60 | 54 | [1101, 1182) | 4.5390 | 13.8536 | 1.446086 | 48 / 6 | 15.200 |
| quiet | low_high | 60 | 56 | [1167, 1248) | -4.5390 | 13.8536 | 1.446086 | 96 / 12 | 16.300 |

For each row, the process markers give hands, lock, gate, pending, denial, retry and return in that order. Each run ended with the reported check count and zero failures, no project drift, no errors, no warnings and no trace issues. Trace hashes below identify transient samples. Rerun in isolated storage for fresh traces.

| Profile | Engine run | Process markers | SHA-256 of trace.json |
| --- | --- | --- | --- |
| standard | 20261223-152138-cg-valve-v001-b313 | 495, 645, 686, 690, 703, 706, 708 | `f120182f8c1f090e0548dd2b2ecf2963d29e5f12c30fedda141e02f94966b07b` |
| still | 20261223-152221-cg-valve-v001-995c | 866, 1167, 1249, 1257, 1283, 1288, 1293 | `394acaaae6c7a8f543e26d0280b7f381daefa6365d8750ce0010206e89c777a7` |
| lowflash | 20261223-152549-cg-valve-v001-afa0 | 495, 645, 686, 690, 703, 706, 708 | `0f5218b41e73b393fba9b47248d24b82881d0299ec48fd33fa1a3099f1719c7e` |
| low | 20261223-152611-cg-valve-v001-3f7b | 800, 1101, 1183, 1191, 1217, 1222, 1227 | `29996aee4570b8efd6d5a44750f0b108e0ee3f83e3e1ed5d25e26781a44286e3` |
| quiet | 20261223-152637-cg-valve-v001-1901 | 866, 1167, 1249, 1257, 1283, 1288, 1293 | `06d47e4587d4594447898838427e95631fbc9a2af99639e491c2042cf969567e` |

Draw ranges are zero-based and exclude the ticket. Camera distances are measured relative to the original camera offsets. The first signed X is the first displacement exceeding one micrometre. Warm light is the actual peak of the Bounce OmniLight3D. Chips and mist are rendered MultiMesh counts.

All five listed rows passed, with 269 checks and 323 visible cue draws across the runs. Each 60 fps route yielded 81 consecutive draws, with gate draw 1182 or 1248 excluded. These are five cross-checks across two directions. The full-resolution matrix belongs to the coordinator.

- Standard and low flash use the same lower station, rate, camera, picture size and timing. The latter sets flash to 0.25. Its light peak is exactly 25% of the standard sample. At draw 654 the reduced spray and chips are still legible against the wall. The camera kick is unchanged.
- The still profile sets camera strength to zero and disables vibration. Its 81 measured offsets are zero on both axes. The quiet profile uses the same upper station with normal camera feedback and the Master bus muted. Its negative initial offset mirrors the positive one at the lower valve. Voice activity here indicates internal trigger state only.
- Other than the low profile, all rows pin high graphics, scale 1.0 and effects budget 1.0. Low applies the actual 0.75 render scale and 0.50 effects budget. It halves both batches. The lower-station image has softer edges and the weapon, wheel and gauge remain distinguishable. This is a deliberate QA setting. It does not alter the project's defaults.

The script and UID can be integrated from `3f1b8339`. Preserve the matching original fixtures. All checker processes exited independently. The isolated worktree remains with the coordinator for merge and retirement. The only dedicated temporary execution directory was the empty `tmp/cg-valve-v001` marker directory and it was removed. The read-only asset scratch check proposed no deletions. Native checker receipts remain in the disposable worktree. No shared cache or user file was removed. During the isolated import, ten unrelated UID files appeared and the local filters reported another 23 legacy animation resources whose bytes match the main project. All remain outside the commits.

The fixed implementation and effects methods follow [the assignment](../CG-VALVE.md). Additional validation used game-validation 0.55.9, local-default, selection `2569118c1e2e4520a423da3d972bc090`, entry and reference fingerprint `5a97bfaca2e40c1bf697ec8c9508dc6983a9fe6dcad2df34c967729a6a065b9f`.

## Temporal and gate review

- The wheel order, saved first-wheel bookmark and frozen clock are inspected at lock. The check confirms that the player's original camera remains current. The check sees the exposure of the original valve model, weapon and glove in both orders. It never replaces the camera. In the lower room the warm flange is legible under the pressure strike and the cool wake sits along both edges during the falloff. On the upper deck the pale pipe, grated windows and rails distinguish the view.
- Nominal pressure ends at 110 ms. The strike threshold is 120 ms, the second vent is at 310 ms and 740 ms marks the mist sample. The trace records the first actual process step crossing each threshold. At 30 fps the first visible sample is 33.33 ms, the impact 133.33 ms, the second pair 333.33 ms and the falloff sample 766.67 ms. At 60 fps those values are 16.67, 133.33, 316.67 and 750 ms. These are sampled times. They do not establish sample-accurate audio alignment. Each of Detent, Anvil, Bleed and Scale starts once and has stopped at return. The impulse fires once. Both offsets are restored by the 1360 ms cleanup, before the first access request.
- A 30 fps take contains only 40 clean draws and cannot supply the required 41. For the 60 fps master, verify the first draw against the same-frame `cue_0_*.png` and the AVI. Verify the first ticket independently. For observed start `s`, take only `s + 2*i` for `i=0..40` when all 41 lie before the first ticket. The 41-frame review duration is 41/30 s. The physical cue still terminates at 1.36 s. Never pad frames, extend audio beyond the original cue, stretch the effect or move the ticket. A mismatch calls for another controlled run. The non-movie checker also saves onset, strike, second vent and mist sample PNGs.
- While held, both valves stay recorded, the clock is frozen, the furnace stays hot, the central door stays closed and the core wave never starts. Desktop input is blocked. Radio remains at 21 or 22 with no active transmission. The first pending request locks the controls. Firing and repeated button taps produce no shot or additional request. A negative fixture answer leaves the game held. A guarded early retry has no effect. Only the explicit retry makes the second request. On a positive local answer, normal input and HUD return, cooling starts, the core wave begins and radio advances to 23 while the mechanical door is still closed. No subscription dialog opens and no strike repeats.
- The separate `waiting.png`, `denied.png` and `fixture_resume.png` are QA-only snapshots. None of them, the ticket frames, or the post-answer game may enter F06 or serve as F07. This test does not make any account claim, purchase or service request. Exit, cancel, readback and re-entry should retain the two-wheel checkpoint and bypass the original shock. They require separate gate regression. G16 and actual platform checks belong to the coordinator. The Dummy audio driver allows trigger and mute checks. Headphone mix, platform entitlement, physical haptics on mobile, real-time performance and retail acceptance remain outside this test.

## Source fingerprints

The following SHA-256 values pin the test, its local fixtures, the live cue, the valve environment and direct effect dependencies. The original project files remain unchanged. `PressureRelease.play_once` uses the last valve transform, samples the existing player camera, calls `FoundrySurge.begin`, then restores the view and stops its voices when the surge terminates. The test only observes this chain. No external asset service was used.

```text
7c828d89788f134b7f4d182d69b4f493cb2ca710c34f294d582d145732ee291c  tests/seven/cg_valve_take.gd
410b56e2b7ed685d7093d94df64259e285db4c5b70bd0bdbae1fb6a83910e8c0  tests/seven/mercer_surge.gd
c8bc165414bae05e573a60975fb839c746c28e5f1a54962342d8c365f740fe43  tests/induction/field_foundry_checkpoint.gd
56bf524608940b817df973974bb943d6d9344a943358cbade7e46b3162a4b111  tests/induction/field_foundry_run.gd
7ab921d364399bc419168e54ff722e4b49f9023bb3e72fb7947b0004812627d9  tests/seven/night_ticket.gd
d5079b81a37fe39f8191f185c2c92f42abd9d6d1b789f47c4cbe41eb4a991476  game/greyline/foundry/FieldFoundry.tscn
424254d93831d14801c5ec21ee16ca0539609050f9a9d0952633cc6d0346be8a  game/greyline/foundry/field_foundry.gd
2d21695e046fddd4ba57ac24f93edeefe1b85cf87aff7c0a3e33a3c9a1bced68  game/greyline/foundry/pressure_cue/Release.tscn
e6777eac50e550618b313d582186b12f7ff27b2ac6ee9edbeb3e3579331f25b4  game/greyline/foundry/pressure_cue/release.gd
aa7a1da083d1016acf1e8f881991cdff986753a601dcb8a41b4d64fcdcca5b16  effects/foundry_surge/FoundrySurge.tscn
72d280229713a401a27011c431263e09839010cf176ee89b37584b6c2fc3c3a3  audio/field_takes/latch.wav
f9ffbffacd1b4199585fc5e7c5182d8c9fb9a4444c5d0e3bab5aaec2229ffc67  audio/field_takes/clank.wav
96741f7a2e4e7bd38ad2abfd75e3716ca91eeef848cd5541a78eb14be6b58b64  audio/field_takes/swing.wav
62a18b44078a2c3885b66445f2c57872ee2a7976db05c8da34125b6af96a8bfa  audio/field_takes/debris.wav
6ae41b5e31f09f7a9574735e57fd13862ac292ce2e508f4b08d6f5f9944cf23d  effects/foundry_surge/surge.gd
0832e55fab4a52315ac6ff85304219b54fbe3edcfd4e0b740b205937f20a64b2  effects/grey_steam/Swirl.res
45292966280dd89f34b14fc12a1ac624e864f865040aba63a26be8d9bd72b9ae  effects/foundry_surge/bleed.gdshader
a1fec2728ec842257829bede57faeea69c259888b9ca1902214c4d09af8d2059  effects/foundry_surge/wake.gdshader
d48c93ab108115e8cd3b37f7de53bc0277736e26422fbc0ae15af9b72883d7f4  effects/foundry_surge/scale.gdshader
4421a2962482772dc3c0efc937804c5fae54f1aaa24836fc03307f59762fd393  tests/d54/m2_check.gd
ba7b550a809a1a90413611e846be4bfe7a9975f54dee0e1a17ef1fb4522fcd22  tests/induction/film_audio.gd
e2a5baaa477ac9fbf17fbb05211d9f4f642c5240d2f36efbb3fc13fd71212bd6  game/v2/foundry/FoundryValve.tscn
7e120c5f6027ea62890e41697177afb12e5f7ea24f8f674c2cf8b7840bde5a66  game/seven/terminal/ValveReader.tscn
c37a1738eb77d164c3f35620985f03228447546056704233faf71932579712f2  game/induction/field_transmission.gd
b601c253c7056135ac65fc2d073b2da2ae8964a90bd8b49712d3a62805174ce6  game/greyline/ticket/through_ticket.gd
```
