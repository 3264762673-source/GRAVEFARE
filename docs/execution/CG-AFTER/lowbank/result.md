# Lowbank | After Two Taps

[Silent picture](Lowbank_clean.mp4) · [Inspect timing and contacts](review.html) · [Technical report](qc.json) · [Physical measurements](motion.json)

Private previsualisation, B07–B09. The lead inspected the native frames and approved their use in the independent study. Creator sign-off, device review and integration remain pending. This material contains no playable encounter, input, audio, captions or HUD. No level, game setting, SDK or production scene changed.

**Final file** — 53,829,237 bytes, SHA-256 `84ea9308e84f410c2aa60af645a47026b5ac9c5d0bb92d76171396efdbf1f44f`. Native 2560×1440, square pixels, progressive 30/1, 408 frames, 13.600 s. AVC 4:2:0 at 31.66 Mb/s. Godot filmic display RGB captured at 8 bits per channel and preserved as SDR display values, encoded with a 709 matrix at video range. The first encoder pass inherited the PNG transfer tag. A packet copy corrected both VUI and MP4 colour fields. Final matrix, primaries and transfer all report BT.709. No second grade, interpolation, duplicate frames or audio stream. Strict project master-shot QC found zero failures, review flags or grid error. A subtitle sidecar is outside this silent insert.

## Staging

| Cut | Lens | Performance and observation |
| --- | --- | --- |
| 0–113 | 32 mm | The clapper meets the casting once, the signal turns green, the head turns from the train at 15, trunk follows at 26 and rifle at 29. [Strike](toll.jpg) shows 6–10 and 27. The ball's 343 mm radius against 4,788 local casting triangles gives clearances of 218.725, 0.0004 and 96.194 mm at 7, 8 and 9. Only 8 falls within 3 mm. |
| 114–278 | 45 mm | The coach moves away on one continuous trajectory. Its warm edge leaves the armour as the muzzle lowers by up to 150.63 mm, then settles. The lens keeps the last track lights left of Ward. |
| 279–407 | 65 mm | The movement catches at 292 after the original 290 ms radio lead-in. Left little-finger pad 3469 opens from 0.035 mm at 279 to 10.731 mm at 292, holds through 305, reaches 39.012 mm at 324, closes from 327 and returns to 0.035 mm at 349. The helmet turns 66.64° toward the train while shoulder yaw spans 1.07°. [Finger detail](contact.jpg) gives ±2 frames around 292, 324 and 349. The signal sound and speech belong to the editor's separate mix. |

S01 and S09 use the unmirrored local `game/induction/cg/march/Ward.tscn`, its own helmet, numbered pauldrons, harness, pennant, visor, twin tanks and enamel, original `RifleHands.tscn` and `assets/models/V2-BOLTER/V2-BOLTER.tscn`. The principal seven on screen right in the frontal composition is Ward's **left** shoulder. The original armour also has the far pauldron marking visible from the opposite side. No number was moved, mirrored or added. His physical **right** hand grips the rear and his **left** hand supports the fore-end. The stage samples the existing inherited bell casting of `FieldBelfry.tscn`, `effects/cg_belfry/Departure.tscn` and `game/induction/last_train/LastTrain.tscn`. Railway exposure, reflection, steam and motivated lights are local to the off-screen camera. No mesh was replaced for this edit. The two named P15/F09 references absent in the sparse checkout were viewed read-only from the main checkout.

## Inspection record

- S02. [Front](front.jpg) and [side](side.jpg) show 0, 8, 26, 46, 72, 113, 114, 196, 278, 279, 292, 324, 349 and 407, in order. [Overhead](plan.jpg) shows 8, 114, 278 and 324. Ray tests found the same 225 mm stone deck under the stance and signal footprint. Skinned tread groups of 204 and 195 vertices had maximum centroid excursions under 0.001 mm and maximum sole-to-plane error 0.326 mm. Both wrist errors stayed below 0.005 mm.
- S03. [All 5,304 samples](surfaces.csv) measure closest unsigned distances to the actual 1,926 weapon triangles at 1.32 scale. Five rear pads, five supporting pads and shoulder seam 192 peaked at 1.5654, 0.9262 and 0.0584 mm. Maximum drift across those contacts was 0.0346 mm. Released index 1772 stayed 5.220–5.225 mm clear. The intentionally free little finger and index are separate from the load-bearing test. Distances are measurements at the specified points, with visual review for penetration elsewhere. The viewer projects those points even when occluded.
- S04. [Cut strips](cuts.jpg) cover 111–116 and 276–281. [Track](track.csv) records SI units, degrees for helmet and shoulders, radians for clapper, and seconds at the centre of each exposure. At 113/114 and 278/279 the lens origin changes by 1,130.47 and 1,090.14 mm. World-space head displacement is 0.786 and 0.365 mm, hips 0.845 and 0.389 mm, and muzzle 1.104 and 3.696 mm. The local stock contact changes by less than 0.003 mm. One body clock drives both sides of each cut. No first-person handback occurs.
- S05. All 408 source frames were inspected in successive frame strips and decoded into the [photometry log with source hashes](photometry.csv). All hashes are distinct. The two largest successive luma changes occur at the two scheduled cuts. A reverse take matched 7/8 frames exactly. Frame 407, the first exposure of that reverse take, differed in 23,548 pixels by a frame-wide mean of 0.010 code values. Starting with the same first exposure as the picture, all nine rerendered PNGs including 407 matched byte for byte. Use that sequence for exact comparisons. The local viewer supports 1×, ¼×, frame stepping and the optional probe layer. Its data and controls were exercised over 408 indices in a JavaScript harness. Human timed playback and browser/device sign-off are pending.
- S06. [Plain witnesses](plain.jpg) disable glow and use linear tone mapping at 8, 113, 114, 278, 279, 292, 324, 349, 407. [Native stills](frames/) retain 8, 114, 324 and 407. Full-range reconstructed 709 luma at 640×360 has frame means 20.01–43.84 out of 255 and at most 0.0031% at or above 254. Deep shadows remain deliberate. Two-brightness phone photographs and display calibration remain pending.

## Reproduction

Use the project root, an empty study scratch directory beneath `tmp/.gdignore`, a new output destination for encoded media, the project's Python interpreter with NumPy and Pillow, Studio ffprobe and the local FFmpeg 7.1 executable in the FF argument. Preserve the existing Godot renderer. The scripts are excluded by `docs/.gdignore`. Capture at (n + 0.5)/30 using the following standalone commands, with the environment variables pointing to the indicated local tools.

```sh
bash tools/install_webrtc_native.sh
engine-cli check scripts --project "$PWD" --timeout 360
D=docs/execution/CG-AFTER/lowbank
engine-cli check run --project "$PWD" --script "$PWD/$D/lowbank.gd" --label cg-after-act-plate --timeout 595 --fps 30 --resolution 640x360 -- take=plate width=2560 all=1
engine-cli check run --project "$PWD" --script "$PWD/$D/lowbank.gd" --label cg-after-act-repeat --timeout 120 --fps 30 --resolution 640x360 -- take=repeat width=2560 ids=407,349,324,292,279,181,114,8
engine-cli check run --project "$PWD" --script "$PWD/$D/lowbank.gd" --label cg-after-act-warm --timeout 120 --fps 30 --resolution 640x360 -- take=warm width=2560 ids=0,407,349,324,292,279,181,114,8
engine-cli check run --project "$PWD" --script "$PWD/$D/witness.gd" --label cg-after-act-witness --timeout 140 --fps 30 --resolution 640x360 -- take=witness
"$PY" "$D/study.py" encode --ffmpeg "$FF"
"$PY" "$D/study.py" review --ffmpeg "$FF"
```

Godot 4.7.2, Apple M2 GL compatibility, 4× MSAA. The 640×360 host window does not set the native off-screen gate. Cold bootstrap had 12 initial font/theme errors, then clean import and compilation of 1,866 runtime scripts. The fast formatter and linter completed for all four new drivers. The API stage remains incomplete because the bundled WebRTC extension supplies no API description. Earlier exploratory runs exposed a scene path mismatch and two 5,460-byte texture leaks at teardown. Normalising inherited paths and retaining the scene through capture resolved these. Final runs on 2026-12-25 had no engine errors.

| Run | Evidence |
| --- | --- |
| 163940-cg-after-act-plate-8f66 | 408 exposures, 1,644 checks, zero failures, 283.11 s |
| 163834-cg-after-act-repeat-4f84 | 8 reverse exposures, 44 checks, zero failures |
| 164604-cg-after-act-warm-7ef6 | 9 repeat exposures, 48 checks, zero failures |
| 164453-cg-after-act-witness-c5a6 | 47 witness images, 58 checks, zero failures |

GameStudio rejected the single formal-asset card for `cg-after-lowbank` with HTTP 400, `artifact_source_invalid`, “此文件格式暂不能作为正式资产交付”. No version ID was issued. The original MP4 remains the local review entry. No platform publication was attempted.
