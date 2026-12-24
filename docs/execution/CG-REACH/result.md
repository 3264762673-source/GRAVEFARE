# CG-REACH · Seven reaches for Finn

**Local component checks passed.** This is the internal P06–P14 continuation on branch `cg1223-reach`, based on `033ac06d`. The hardware step is `1ac071a2` and the tested action is `7c5053a4e9f6b9d84cd49ed27eb402d1f9242ff9`. The coordinator owns the integrated South Bank film, soundtrack and creative approval.

## What the camera sees

The original Orders camera, FOV, roll, roster, wet cover, gun, lighting, timing and player controls remain with their existing owners. `FrontLine.sample` updates the actors and rifle before it passes the local eye, Finn's rig and SevenGun/Support to `KnockStudy.perform`. The existing left HandRig, articulated fingers, cuff and bracer work from absolute Orders seconds throughout. No independent animation timer runs. The handoff blends into the source gesture and finishes by 50.780 s, before the first P15 handle.

| Master seconds | Pose and cue | Camera evidence |
|---|---|---|
| 13.950–18.700 | The wrist rises after the head. A small check during the blink gives way to an intake of breath from 16.480. The roster side stays clear. | [Half rise](final_1478.png) |
| 18.700–25.320 | The index reaches towards Finn's real LeftArm joint and runs out of reach. The elbow drops before the sixth connection fails. | [Grey](grey_2263.png) · [Maximum](final_2263.png) · [Recoil](final_2340.png) |
| 25.320–34.460 | The fingers withdraw. The thumb meets the raised key at 28.590 and seats it at 28.740, 770 ms before the supplied 29.510 voice mark. | [Grey](grey_2874.png) · [First hold](final_2874.png) |
| 34.460–36.370 | The spring returns by 34.565. The first wait runs through 35.260. The next stroke takes 280 ms from 36.090, compared with 150 ms for the first. It seats 630 ms before the 37.000 lost cue. | [Wait](final_3526.png) · [Second hold](final_3637.png) |
| 40.520–45.700 | The key returns by 40.673. After the second wait at 41.400, fingers uncurl in order. At 43.660 the raised thumb is 22.00 mm above the cap along its normal. The wrist listens through the original call and name reveal. | [Receive](final_4366.png) |
| 47.300–49.880 | Thumb and index trap the turned edge of the rifle sling, take its tension, then open over the retreating fitting. | [Grey](grey_4730.png) · [Hook](final_4730.png) · [Load](final_4854.png) · [Free](final_4988.png) |
| 50.220–56.600 | One wrist approaches the cover. The original path delivers exactly two taps at 53.680 and 54.690. At 54.740 the visor echo keeps the second spray. Bearing transfers at 55.377. | [Approach](final_5022.png) · [Regression](p15.json) · [Original P15 views](../CG-KNOCK/result.md) |

## Measurements and limits

- [Frame table](travel.csv) contains 1,111 frame centres from 13.816667 through 50.816667 s at 30 Hz. Wrist XYZ are metres in cover coordinates. UV are normalized camera projections. A hidden fitting records cap UV (−1, −1) with a −1000 mm gap sentinel. The gap column gives signed height above the moving cap along the local key axis. A reading is meaningful for pressure only while the thumb lies over the cap.
- [Measured poses](result.json) include world points and image coordinates. At 22.630 the index is 1.5455 m from the shoulder joint and 1.1286 m from the nearest sampled shoulder or upper-arm vertex in a 450 mm joint neighbourhood. The visible air gap across the fingertip row is 0.03937 of image width, or 100.79 px at 2560. By 23.400 that gap is 130.63 px and the end of the sleeve has dropped 37.91 mm. The silhouette measurement intersects actual skinned edges at the projected image row. It includes the rest of Finn's body. The joint distance uses the shoulder itself.
- The probe independently skins 4,485 glove vertices and transforms 1,740 sleeve vertices plus the cuff. Index3 vertex 1778 supplies the reach tip. Thumb3 vertex 4464 supplies pressure. At 30 Hz the probe found two pressure cycles, maximum thumb tracking error 0.000122 mm, minimum shell clearance 8.476 mm and minimum cover-plane clearance 8.675 mm. The largest wrist step was 25.586 mm at 50.0833. At full grip opposing digit clearances against the 4 mm edge were 0.0020–0.0045 mm. Minimum measured hand and bracer clearance over the key and housing during full grip was 5.582 mm. These are sampled mesh and footprint tests. They measure the specified flat contact areas and plate plane. They do not simulate continuous collision, cloth tension or contact forces.
- The one [fitted unit](paint_full.png) threads a 29 × 4 mm web through both ears and a [double keeper](paint_back.png). The chest side widens to 51.6 mm. The opposite side follows the original gun support direction, stopping out of frame above the cover. The web uses a curved centreline and a straight turned section held between fingers. Offscreen cloth and body are omitted. The receiver appears with the withdrawal after 25.320. The earlier reaching beat communicates strain through the sleeve and hand.
- [Grey profile](grey_edge.png) · [Finished profile](paint_edge.png) · [Rest](paint_rest.png) · [Depressed](paint_down.png). The [bench result](fixture.json) measures a 111 × 34.8 × 90 mm housing, 11 mm stroke and 1.4 mm seat gap. Four native compressed meshes total 145,679 bytes. The existing iron and wet-mask mipmapped S3TC imports are 174,828 bytes each. The [official check](procedural.json) reports 8,272 triangles across five surfaces, three markers and zero degenerate triangles, non-finite values, stray viewer nodes or disabled-cull surfaces. No new external model, provider operation, voice, input, save, UI or sound was introduced.
- [Game check](game.json) used the regular game entry. Pausing Orders held the pad in place and skipping cleared the held key and restored the player camera. The headless pass also tests seeking and reduced camera strength. The P15 regression covers both eight-frame handles, replay, quality changes, skip and natural return. The 1,399 samples and header in the new contact CSV matched the [source CSV](../CG-KNOCK/contacts.csv) byte for byte. SHA-256 is `b9624c9b52332d260b48719803e0e7d5a8555024a44766352add33c04d69a47c`.
- These muted Compatibility captures are internal samples. The retained main-camera originals are 1280×720 in colour and 960×540 in grey. The isolated bench uses 960×540. Audio references use the supplied edit markers. Full-resolution playback and audibility remain with the coordinator after integration. [Corrections and earlier failures](failures.md) include the release-path defect and the headless entry limitation.

## Reproduction

The recorded worktree is `/Users/kl/Documents/类似doom/tmp/wt/CG-REACH`. Run from the corresponding checkout with the installed Godot editor host and World SDK 1.5.12. Run hardware and game renders sequentially on an available GPU. The procedural source in `game/induction/cg/reach/forge.gd` is an optional offline editor check that writes to CHECK_OUT. All runtime meshes are already present.

```sh
project="$(pwd)"
method="/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.55.9"
test_script="$project/tests/induction/cg_reach_check.gd"
bash tools/install_webrtc_native.sh
engine-cli check import --project "$project"
engine-cli check scripts --project "$project" --timeout 180
engine-cli check run --project "$project" --script "$method/scripts/check_procedural_asset.gd" --label cg-reach-v001 --headless -- --require-markers=InteractPoint,SlingGuide res://game/induction/cg/reach/Transmit.tscn
engine-cli check run --project "$project" --script "$test_script" --label cg-reach-v001 --timeout 240 --fps 30 --headless
engine-cli check run --project "$project" --script "$test_script" --label cg-reach-v001 --fps 30 --resolution 960x540 -- fitting grey
engine-cli check run --project "$project" --script "$test_script" --label cg-reach-v001 --fps 30 --resolution 960x540 -- fitting paint
engine-cli check run --project "$project" --script "$test_script" --label cg-reach-v001 --fps 30 --resolution 960x540 -- grey
engine-cli check run --project "$project" --script "$test_script" --label cg-reach-v001 --fps 30 --resolution 1280x720 -- paint
engine-cli check run --project "$project" --script "$project/tests/induction/cg_knock_check.gd" --label cg-reach-v001 --fps 30 --resolution 960x540
shasum -a 256 -c docs/execution/CG-REACH/review.sha256
```

| Local check on 2026-12-23 | Output |
|---|---|
| 160205-import-4eb0, 162826-import-5341 | Cold and final imports OK |
| 163037-scripts-3f17 | 1,837 compiled, 0 failed, 0 stale imports |
| 162559-cg-reach-v001-1fae | Procedural check OK, zero errors |
| 162804-cg-reach-v001-4f48 | `CG_REACH_RESULT checks=54 failures=0` |
| 162836-cg-reach-v001-c7f2, 162842-cg-reach-v001-a3d7 | Both benches printed `CG_REACH_RESULT checks=7 failures=0` |
| 162848-cg-reach-v001-9e13, 162915-cg-reach-v001-15fe | Both game runs printed `CG_REACH_RESULT checks=9 failures=0` |
| 162947-cg-reach-v001-45f1 | `CG_KNOCK_RESULT checks=1467 failures=0` |

[Source and evidence hashes](review.sha256) describe the isolated branch. The shared front line script and scene can change when the lead merges the independent shore work. Compare against this revision for original hashes. Execution used the assigned local game-implementation 0.55.9, game-animation-production 1.9.1, godot-procedural-asset 0.55.9 and game-validation procedures. No separate publication or creative sign-off was performed.
