# CG-CUT · Continuous film plates

2026-12-23, branch `cg1223-cut`, base `e72a5672`. Plate capture landed in `c2492791`, assembly in `2a2f44fe`, the isolated coach fix and opt-in live sound check in `90e78c7f`. This card supplies internal tools. The integrated project owns capture of the complete film, review, approval and delivery. It does not change gameplay, ticket checks, saves, settings on disk, P15 presentation, or the original `reel.py`.

## Capture from the integrated project

Start in the project root. The isolated development tree used the bundled WebRTC 1.2.1 installer before the cold import. Keep the Studio rendering slot exclusive during a capture. Supply the absolute path to a full FFmpeg 7.1 binary through `FFMPEG`, the exact 48 kHz stereo WAV through `MIX_WAV` and the matching English subtitle path through `EN_SRT`. The installed ffprobe 9.0.2 was on PATH. The project has an ignored local FFmpeg at `tmp/cgprep/deps/imageio_ffmpeg/binaries/ffmpeg-macos-aarch64-v7.1` on the authoring machine.

```sh
project="$(pwd -P)"
bash tools/install_webrtc_native.sh
engine-cli check import --project "$project"
engine-cli check scripts --project "$project"
engine-cli check run --project "$project" --script "$project/tests/induction/cg_track.gd" --label cg-prologue-v001 --fps 30 --resolution 1280x720 --timeout 600 -- --language=en view=track event=0 width=2560 format=raw
```

Use the returned `out_dir` as `CAPTURE`. Verify `status=passed`, `errors=[]`, `project_changed=false` and the `CG_REEL_RESULT` line with zero failures. Check the run ID and keep the entire check directory including log, result, raw plate and camera trace until the version has been verified and archived. Check logs are local diagnostics and should stay out of the publication bundle.

- Event 0 uses the free first-chapter entry, the real Orders camera, the current renderer and the original scripts, actors and lights. A native 2560×1440 SubViewport shares the actual World3D. Its 3D scale is 1.0. Host resolution controls the window. The sampled camera copies projection, transform, cull mask, near/far range, attributes, environment and offsets. The run never changes project resolution.
- The continuous branch draws once at t=0 to prime the prologue, then records the midpoint of every interval from frame 0. It tests 30 Hz delta and consecutive draw numbers. The plate contains no CanvasLayer. Only the sampled `HudLayer/Film/Shutter` RGBA is used for exposure. No visor echo, caption, letterbox, touch controls, navigation UI or additional transitions are baked into it.
- Native full-range sRGB RGB24 is written directly to `track/plate.rgb`. A 2560×1440 frame takes 11,059,200 bytes. Event 0 needs 21,167,308,800 bytes for 1,914 frames over 63.800 s. Reserve additional space for encoded products. `format=png` instead writes lossless RGB PNGs. Each draw has an RGB SHA-256 digest and camera, raw shutter, clamped alpha, visible material clocks and source fingerprints in `track/capture.json`.
- Prefer one run. Recovery uses inclusive `start` and exclusive `end` in master frames. For each later chunk the script draws the entire preceding timeline, including the preceding frame fingerprint. Supply each check with a separate `--capture` in chronological order. The assembler requires matching project files, camera, shutter, material clocks, engine, adapter, settings and exact RGB at the shared previous draw. If independent rasterization changes even a few bytes, use the single-pass take. Never skip or fabricate a boundary frame. Use the P01–P17 boundaries for inspection only.

## Assembly and inspection

```sh
out=docs/execution/CG-1223/GRAVEFARE/SC00/Prologue/v001
python3 -B tools/cinematics/continuous.py --capture "$CAPTURE" --out "$out" --ffmpeg "$FFMPEG" --mix "$MIX_WAV" --srt "$EN_SRT"
python3 -B docs/handoff/cg-1223/qc/cg_qc.py "$out/master/Prologue_v001_clean.mp4" --profile master --kind shot --frames 1914 --ffmpeg "$FFMPEG" --json "$out/qc/master-technical.json"
python3 -B docs/handoff/cg-1223/qc/cg_qc.py "$out/review/Prologue_v001_mix.mp4" --profile review --kind film --frames 1914 --ffmpeg "$FFMPEG" --require-srt --srt "$out/review/Prologue_v001_mix.en.srt" --strict-review --json "$out/qc/mix-technical.json"
```

The master and review picture are silent, with no text. Omit `--mix` and/or `--srt` for picture-only work. The mix requires exactly 3,062,400 PCM samples per channel. It creates a separate copy by stream-copying the clean video with AAC audio. SRT is checked as UTF-8 for numbering, text, timing, overlap and duration and copied beside the mixed picture or the silent clean picture. Keep the audio team's original separate WAV and subtitle files. Do not use a sidecar as a burned-in picture layer.

The assembler reads `docs/handoff/cg-1223/shots/shots.csv` by default. In a separate worktree provide the main copy explicitly with `--shots`. Use `--preview` only for a technical subset or smaller raster. Choose a fresh output location or a new `--version v002` after an interrupted job. An existing qc folder or output file is a hard stop. The external master audio directories can already exist.

| Location under v001 | Contents |
|---|---|
| `master/Prologue_v001_clean.mp4` | Native 10-bit 4:4:4 H.264, CRF 9, original 8-bit RGB source |
| `review/Prologue_v001_clean.mp4` | Native 8-bit 4:2:0 H.264, CRF 15 |
| `review/Prologue_v001_timecode.mp4` | Independent silent reference with event, frame and non-drop 30 fps timecode |
| `review/Prologue_v001_mix.mp4` and `Prologue_v001_mix.en.srt` | Optional sound and English sidecar |
| `review/Prologue_v001_poses.png` | One pose per prologue card, two for P15 at M1610 and M1641 |
| `review/Prologue_v001_boundaries.png` | Decoded frames on both sides of each card or chunk boundary |
| `qc/Prologue_v001/` | Per-run source and camera traces, cards with recoverable ±8-frame handles, exposure fields, frames.csv, decoded PTS and manifest.json |

The source and the recorded shutter color are decoded from sRGB to linear light, the alpha is clamped to [0,1], and FFmpeg maskedmerge combines them at 16-bit precision. Only the two uniform 2×2 fields `ink.gbrp16le` and `alpha.gbrp16le` are expanded during this step. The plate retains native camera pixels. Zscale converts once to limited-range SDR BT.709. Raw RGB stays outside the review directory so the exposure can be replaced or removed. A deeper container does not increase the precision of the source.

Review actual frames near blackout, wake, blink and the run cut with the matching alpha, camera steps and 640×360 YMIN/YAVG/YMAX/YDIF measurements. The manifest lists identical adjacent raw hashes and large changes for inspection. A planned fully covered draw can legitimately look frozen. Preserve the original review report and assess ±12 frames visually. Technical decoding leaves artistic, loudness, hardware and story approvals open.

## Live audio and handoff

```sh
engine-cli check run --project "$project" --script "$project/tests/induction/cg_track_audio.gd" --label cg-prologue-live --realtime --resolution 1280x720 --timeout 180 -- --language=en proof=return
engine-cli check run --project "$project" --script "$project/tests/induction/cg_track_audio.gd" --label cg-prologue-skip --realtime --resolution 1280x720 --timeout 180 -- --language=en proof=skip
```

Use the `CG_TRACK_AUDIO_RESULT` marker. These runs never seek Orders. `return` observes the real event through completion. `skip` injects tutorial_skip after 52.30 s. Both exercise the touch pause near 51.85 s, the same playback identities after resume, single completion, audio cleanup and camera/input return. The log records consecutive eligible director updates around 51.100 for Rail/Knock and 51.210 for Dialogue, actual playback positions, and crossings of 2.580 and 3.590 in the single original reply WAV. The imported take is decoded separately after the event to count its two transients. This does not authorize another sound at the visor-only 54.740 echo. The exact anchors are source times. Observed starts are bounded by the live director update cadence. No speaker or device latency measurement is implied.

## Offline event 53

The dedicated track path also understands the existing 501-frame clock and a separate 801,600-sample stereo WAV. This card was authorized only for the first three technical frames. No chapter, admission flow, account operation, new performance or story edit was invoked.

```sh
engine-cli check run --project "$project" --script "$project/tests/induction/cg_track.gd" --label cg-cut-v001 --fps 30 --resolution 1280x720 --timeout 120 -- --language=en view=track event=53 width=1280 format=raw start=0 end=3
```

LastSeat and ThroughOrders are instantiated as isolated resources. The inherited RouteLights script normally requires a Mission on entry. The fixture retains its invisible zero-instance mesh for the pre-existing Minimap, MissionFocus and Transmission references, and detaches only that mesh's route-planning script before tree entry. The real game path is untouched. There are eight unrecorded t=0 draws before the first midpoint. The original director, camera, actor gestures, key and rim lights, shader time and shutter stay active. No visual approval or basis for release of this event is claimed.

## Measured evidence

Apple M2, OpenGL 4.1 Metal 90.5 Compatibility, Godot 4.7.2.stable.editor_host.custom_build, Studio engine-cli 0.1.38. All reported passes had no engine errors. The two early prologue picture checks used the default host language. Subsequent runs specified `--language=en` after the argument separator.

| Studio run ID | Result |
|---|---|
| `20261223-153859-import-697b` | Cold import ok in 41.69 s |
| `20261223-154308-scripts-6f1a` | 1,829 scripts ok |
| `20261223-154421-cg-cut-v001-332b` | Event 0 native 2560×1440 `start=0 end=30 format=raw`, 46 checks passed. Recording 3.166653 s, 9.473725 frames/s, full run 20.12 s |
| `20261223-155314-cg-cut-v001-9208` | Event 0 same raster `start=10 end=13 format=png`, 19 checks passed. Pre-roll 0.730573 s, recording 2.934038 s |
| `20261223-155548-cg-cut-v001-cd35` | `--realtime -- --language=en proof=quick`, 17 checks passed. Pause 0.579548 s, resumed 0.666055 s, skip 0.974085 s, one completion. Imported reply onsets above 0.04 at 2.585986 s and 3.595215 s at 44.1 kHz |
| `20261223-155935-cg-cut-v001-f2c9` | Offline event 53, 19 checks passed. Three 1280×720 draws 8, 9, 10. Eight preheats in 0.361165 s, recording 0.059225 s. 202 source files verified. Sample times 0.016667, 0.050000, 0.083333 s. Rain time = sample + 14.6 s. Both light energies positive, first to last alpha 0.996984 to 0.931185. Raw bytes verified and discarded immediately |
| `20261223-160008-scripts-2049` | Final engine compilation ok, 1,830 scripts, zero failures, project unchanged |

The isolated coach attempts `155618-6cda`, `155753-6baf` and `155838-050b` were rejected for missing mission or inherited navigation references. The first attempt also caught startup draw instability. The last two returned zero script failures but had engine errors. They are excluded from passing evidence. The final run preserved the navigation node references and passed both checks. The separate offline code tool finished formatting and lint on the three affected scripts. Its API stage was incomplete because the bundled WebRTC GDExtension has no native class API documentation. No SDK or warning setting was changed.

The prologue trial used the first capture commit and assembly commit before the offline coach adjustment. All 698 input digests matched. Draws 213–242 were consecutive at 30 Hz. Mean decoded picture luma moved from 29.5841 at alpha 0.992144525 to 83.6417 at alpha 0. All sea foam and mist times matched the midpoints. The 331,776,000-byte RGB stream had no identical adjacent frames. Independently pre-rolled PNGs decoded to their original hashes. Between the two runs M0010 matched exactly. At M0011 and M0012 only 37 and 64 of 11,059,200 channel bytes differed, with maximum differences of 6 and 8. M0009's pre-roll digest also differed. Those runs must not be spliced. No multi-process seam was approved. The recommended integrated path uses a single sequential capture.

The assembly trial used the original contact.wav cropped to the one-second interval with a 110 ms lead, converted locally to 48 kHz stereo PCM, and its single English cue at 110–1000 ms as external test inputs. All four H.264 products decoded 30 frames at PTS 0–29000 in steps of 1000, time base 1/30000. The optional mix decoded 48,000 samples per channel. The handoff checker returned TECHNICAL_PASS with no warnings on the clean, master and subtitled mix as 30-frame **shot** tests. Full film loudness and live P15 remain separate checks. An independent comparison of sampled channels on six frames after inverse SDR conversion measured a mean absolute error of 0.45–1.65 levels out of 255 against linear shutter math. The timecode copy and paired frames 9/10 were also inspected visually.

Rejections exercised the short non-preview budget, wrong WAV, pre-existing version, wrong sample clock, mist/foam drift, altered shutter, changed RGB, camera jump, missing source hash and overlong SRT. The earlier tests used `c2492791` and `2a2f44fe`. The current source guard requires a fresh capture after tool changes.

| Local evidence | SHA-256 |
|---|---|
| Original Orders | `e0e4bcbe3ad245e374695bfa63de8c179bab456f140aea73f686da5f384d7430` |
| Original FilmTrack | `2f7fdeda28ae0107273d602cde86dcdebf270f2ce59bda457db70c6e8f86edab` |
| Original FrontLine script | `f9683c7dce4f67da11854695fa3ade837ee18175041d22691e3a26249d728ab8` |
| Integrated KnockStudy script | `53ce594330139991fd7aa50e3c70d10fa6762187f26dc523c5a92d00e827baa2` |
| Shot table | `dff2ce264d88db5a9137429130420aaadf5d5d66b7f9889856f6f559c222267a` |
| Raw trial | `d8c4495d31e166126970c2cb7bc4e21ae54b140bdef6352a25fda3d37dec0a5d` |
| Trial trace | `0771450d99903cc173cb5b5d686a5ce015b6d3b5048f640599bace981a727a85` |
| Trial manifest | `1e2d2063b7bbab7aab2b4d5328f5534bfca9b88de6837823f4c01f3fac352516` |
| Trial silent review | `01a2140217c539b2e646ab1010b72ebec16823d230eabf4fbd9621776b98fbff` |
| Trial silent master | `a4ea188072e8739f85134f9c0ec7d8d6af3dcfc2df18171442b607303c31d765` |
| Final cg_reel.gd | `4858ebd080e1cda53cce04208c3371ac3ac2467a431a6f6d53903fe2b6ebe25a` |
| Final cg_track.gd | `9ed36b1ebbf48d897cd1dae1a6eab9a7c7dabe09f616e99a99b5c8748220738b` |
| Final cg_track_audio.gd | `02c393d65253ba666b4b703e28ab86edebc13e09b9e49e29ac825ac12fba0ec0` |
| Final continuous.py | `9b7e98d0cef273e3462c29495ab2f0ff8e6572c74cd164576827280a8345cc50` |

S03, S05 and S09 are covered at tool and short-sample scope. S04 and S07 retain full-length real playback, human sound review and integrated validation as separate gates. No production movie, game art override, new take, publication or creator-source edit was made in this worktree.

After verifying the digests, the worker removed the dedicated temporary directory and all 13 worker-created check runs. The lead owns worktree removal.
