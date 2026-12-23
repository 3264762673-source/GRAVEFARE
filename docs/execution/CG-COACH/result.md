# CG-COACH • Mercer rear coach

## Independent staging and recovery

Worktree `tmp/wt/CG-COACH`, local branch `cg1223-coach`, base `cc31d096`. Only the independent inserts F08, F10, F11 and their diagnostics belong here. None of these shots enters a mission, reads a player profile, requests access, issues dialogue, simulates acceptance or changes the published game. Leave the parent’s F09 at its own entry and clock. Crew drawings, audio, source cards and original game resources remain read-only.

The study entry is `res://tests/cinematics/mercer/coach/Coach.tscn`. The three independent shots start at local frame zero. Pose samples use the shutter centre (n + 0.5)/30. The source sensor measures 36 × 20.25 mm. The cue clock starts at 0.0, 7.8 or 11.8 seconds, preserving the intervening 123 F09 frames. The new study rejects F09 and frames out of range. Its authoring and measured geometry are separate from live action evidence. The parent handles actual dialogue gates, compositions, audio and masters.

- First stage `d58c41d0` supplied the split window and locked grips. Old GL material assignment on ClinkerStacks caused a red field in 8104, corrected locally by mapping actual brick material and limiting emission to the relevant furnace positions. The isolated frame 5119 omitted the near cast arches for diagnosis. Do not use either as editorial frames.
- Separate request `cb667d9f` moves only SevenGun_grip’s physical light and paint samples from the occluded right side to the measured gap between the ruler and muzzle. Real material spheres and chip samples, ruler, lens and strict readback limits are preserved. Parent repeats that calibration separately.
- The early 766e and 7947 attempts failed to parse a leading decimal in the yard transform at line 391. Explicit decimals restore the file. Wrist reach and departure foot reach were rebalanced after sampling the actual body and glove rigs.

## Method

- All engine work runs with Studio's `engine-cli` through the absolute execution root `$W` for this worktree, independent windowed mode, local CHECK_OUT and label `cg-coach-v001`. Incoming WebRTC archive was prepared with `bash tools/install_webrtc_native.sh`. Compatibility renderer, Godot 4.7.2, Jolt and existing campaign startup remain untouched. No scratch trees or player-data reads.
- Import with `engine-cli check import --project "$W" --timeout 180`, compile with `engine-cli check scripts --project "$W"`. File-specific `engine-cli code check --project "$W" --file <new file> --write --json` gives formatting and lint results. The known WebRTC extension API metadata gap leaves its project build incomplete.
- Use `engine-cli check run --project "$W" --script "$W/tests/induction/cg_coach_check.gd" --label cg-coach-v001 --timeout 240 --resolution 1280x720 --fps 30 -- --language=en shot=F10 width=1920 view=beauty frames=0,20,39,74,105,119`. Replace the last group by `shot=F08 width=2560 view=beauty`, `shot=F10 width=2560 view=beauty` or `shot=F11 width=2560 view=beauty` for complete corresponding sets. The standalone process hosts the camera's native 16:9 SubViewport and 4× MSAA independently of the host window. Frame files are `CHECK_OUT/<view>/<six-digit frame>.png` and the measured row set is `CHECK_OUT/result.json`. Omit frame indices and replace window arguments with `--headless` plus `view=geometry` for CPU-only rig tests. The receipt must contain `CG_COACH_RESULT` with no failures, a passed state and no engine errors.
- Original input hashes are locked for Bay, Bench, Satchel and Strap. The original Ward, rifle, two-hand and shoulder fit come from `game/induction/cg/march/Ward.tscn`, `assets/models/V2-BOLTER/V2-BOLTER.tscn`, and `game/induction/cg/march/RifleHands.tscn`. Skin sampling reuses `cg_march_check.gd`'s SkinProbe helper without launching that scene. The 204 right and 195 left lowest bind vertices are re-skinned and measured in stage space. Wrist measurements use each true articulated hand mount. The butt pad check follows shoulder rim vertex 192 and the rifle mount in true local metres. The firearm clearance uses all 1914 vertices of the original bolter surface. These samples measure contact and planted drift. They do not establish a full triangle-by-triangle suit or limb collision test.

## Stage coordinates

The map survey established no common coach transform between FieldFoundry and FieldRailyard. Here only, local +Z is inside, the glass is z = 0.014, Ward remains at negative Z, Bay1 is centred at x = −1.60 and Bay0 at x = 0. The Saloon, Bay and Bench meshes keep their placement. No entrance, cut or route has been added to the game maps. Coordinates describe an illustrative spatial match.

F08 follows the rear observer’s 55 mm eye. The irregular hole is evaluated from 18 vertices in the pane’s own metre coordinates, excluding both rain and film where glass is absent. A locally fitted strip of the existing woven Strap mesh shares these edges and carries only a small loose end. It is separate from the bag's unlifted strap. A single warm spot and narrow cold edge separate the cab and Ward. The broken pane goes by camera-left before the intact passenger window comes into view. A short central mullion occlusion physically separates the two bays.

F10 starts outside the intact pane with one reflected actor. A secondary camera on the same 3D world mirrors the taking camera across z = 0.014. Its cull mask includes only the exterior and the same moving Ward. The glass reflection does not flip the taking camera, actor, shoulder badge or gun. The projected image is sampled in glass space and softened by beads. The reflected target changes continuously with angle. The broken area always discards this film. Original shape of the seat and sill may occlude the cushion in low exterior views. The next camera observes the same seat from inside.

The map master `game/d54/m3_railyard/D54Railyard.tscn` supplies PlayerSpawn at (−3.4,0,74), inherited by FieldRailyard, and Track/Cart at (0,0.22,66). `game/greyline/yard/FieldRailyard.tscn` lines 1000–1002 supply Yard30 at (−2.8,0,68). A single rigid local transform rotates by −0.68 radians and translates by (49.177431,−0.896,−56.122485), sending the spawn to (0.003,−0.896,−0.72). Yard30 is then (4.242302,−0.896,−5.008163), bearing −0.779669 radians in Godot yaw. The same transform is used for the original MailBed, MailTies and MailRails. The mapped cart marker provides a numerical direction check, with no mail cart staged. The guard and raised iron use the project’s actual PointsPost and LeafRail surfaces in a static dressing. No fall, simulated action, signal or lever is shown. The scene does not claim the two original maps join or expose an uninterrupted playable sightline.

## Measured handoff

The first assembled CG-COACH in `568d9887` and the final study in `cb3e72b9` each compiled 1,858 scripts with zero failures. The independent headless runs below covered all 321 frame centres, boundary poses and reverse seeks. The measured support errors are spatial values in millimetres. Gun clearance is the closest local Z vertex of the real gun to the plane at +0.014. Hand and shoe checks use the existing March calibration conventions.

| Shot | CHECK_OUT, all 20261223, cg-coach-v001 | Checks, zero failures | Max wrist mm | Max planted drift mm | Max tread gap mm | Min gun clearance mm |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| F08 | 180623…ed1d | 1237 | 0.000557 | 0.000642 | 0.3425 | 162.65 |
| F10 | 180630…ca30 | 1341 | 0.000538 | 0.000243 | 0.3425 | 132.34 |
| F11 | 180637…e05f | 1006 | 0.000524 | 0.000246 | 0.3424 | 429.00 |

The actual F08 end head attachment is (−0.0068,1.0408,−0.6241), arriving at the original passenger-window mark (0.003,−0.896,−0.72) and yaw 2.986 radians. The F10 opening follows the 4.1-second F09 head dip at (−0.0057,1.0205,−0.5935). Its last head, (0.0962,1.0381,−0.7544), and muzzle, (0.5749,0.6274,−1.4048), match the next F11 local zero. The measured F11 end root is (1.0611,−0.896,−1.7903), a 1.505 m departure along the mapped yard direction. The weapon never enters the positive-Z cabin. The voice remains the original parent track with returning, here, ticket and late. No audio is embedded in these silent lanes.

The F09 head source comes from the literal Ward transform and helmet attachment in `tests/cinematics/mercer/Window.tscn`. I applied the local X sway, nod and Y breath equations in its source `window/window.gd` at t = 0 and 4.1 without instantiating or changing F09. The boundary separation from F08 to F09 is 0.000051 mm, and F09 to F10 is 0.000036 mm at that point. F10 and F11 boundaries produce identical head, boot, gun muzzle, actor and hem XYZ values. These are attachment values at the cut. Lens, perspective and glass opacity differ by design. Ward approaches on the +X axis in F08. His final mark is outside the adjacent intact bay. F11 takes the diagonal route, with a single 0.153-radian nod peaking on frame 11, a gun settle reaching its target on frame 34, one return glance most readable in frames 43–50, and an empty cushion at 89. The F10 head and body rotations begin 0.47 seconds apart.

| Shot | Right boot support, inclusive frames | Left boot support, inclusive frames |
| --- | --- | --- |
| F08 | 0–15, 31–46, 62–77, 93–110 | 0, 15–31, 46–62, 77–93, 108–110 |
| F10 | 0–29, 50–72, 96–119 | 0–44, 78–119 |
| F11 | 0–28, 49–60, 85–89 | 0–43, 69–89 |

## Diagnostic corrections

- In 180130…cc79 the surface checker reported 14 original material sampler names outside its convention. The original artwork used `ashlar`, `plate` and `tooth`. The study now binds the same masonry and iron textures as `surface_texture` for staging. The post shader uses the project's own `cast_enamel.gdshaderinc`. Patina and soot have scene-local adaptations of the original `freight_body` and `clinker`, without changing those files. Gating, exemption lists and measurement tolerances are untouched. The new barrier uses real shadows.
- 180157…bb5b is rejected despite a passing marker. The clay override replaced the auxiliary volume's shader material. Keep post, pane and the volume separate from the solid-material switch. The new dry check omits wet surface colour as well as the reflection and airborne ash.
- 180247…8b33 and 180333…9cf8 found the headless clock settling from 0.025 s through 0.041667 s during startup. The next experiment 180424…3c2c exposed a callback at the attachment frame. The live harness allows eight empty engine updates before attaching the real scene, predicts each delta before processing, and checks the count and end pose without changing engine settings. The first reliable playbacks (180446…d43a, 180453…d511 and 180501…6ebc) revealed a sub-picosecond remainder from repeated addition. The scene now closes within one nanosecond at the end, and the harness requires the exact full step count in addition to actual elapsed times. These checks cover fixed-clock playback only. Hardware performance remains unmeasured.

## Replay and occlusion

Use the normal check script with `--headless --fps 30 -- --language=en shot=F11 width=1280 view=live`, or replace the shot with F08 or F10. Each `CG_COACH_RESULT` from the revised script had zero failures and no engine errors.

| Shot | Live clock, steps, checks | Full geometry, frames, checks |
| --- | --- | --- |
| F08 | 180611…208a, 111, 245 | 180623…ed1d, 111, 1237 |
| F10 | 180617…48d8, 120, 263 | 180630…ca30, 120, 1341 |
| F11 | 180605…bd31, 90, 203 | 180637…e05f, 90, 1006 |

In F10, the opening head attachment plus 0.12 m projects to (0.543581, 0.090387) after reflection. Eye and mirrored camera rays agree to the recorded pixel precision. The reflected image uses a separate real camera at the taking resolution. The hero’s direct head is initially below frame and the rotated reflection is intentionally present. At the first shutter centre, ray intersections through the original Bay0, Seat0 and Saloon triangles hit the top of the actual sill (y = 1.0115 m) before the cushion centre and emblem zone. The warm bar at normalized image (0.47, 0.751) and (0.65, 0.64) hits the same surface. The same-angle dry view reveals armrests, tops of the pads and no occupant, while F11 ends inside on the full empty seat. No duplicated or flipped seat, retouched glass image or proxy body was used. The three guard feet all span −3.047 to +0.153 m and pass through the viaduct deck. The 3.2 m original posts are socketed past the visible surface.

## Rendered verification and review boundaries

Final incremental import 180701…4570 succeeded. The first compilation 180713…d870 observed a file change while the notes were being written. A clean repeat in 180920…51e9 reported `status=ok scripts=1858 failed=[] project_changed=false`. Formatting and lint completed. The separate API discovery limitation above remains. The local SHA list fixes the checked inputs.

Studio’s game-3d-development 0.55.9 scripts were run with the same project, label and window. Replace the test path with `$D/scripts/check_scene_surfaces.gd` or `$D/scripts/check_lookdev_baseline.gd` and the arguments after `--` with `res://tests/cinematics/mercer/coach/Coach.tscn`. Surface run 180751…80f1 reported 26 textured surfaces, one ground, 25 scene surfaces, real sky, no uncovered areas, no exemptions, MultiMesh checked and zero errors. Lighting run 180757…6ad9 passed with no warnings. The following 18 sampled images carried no errors or failed checks. The side view is retained from the earlier working geometry before the material rename. It omits most of the interior to show relative offsets. The fixed camera holds the joint between both panes, with Ward leaving that frame early. These are diagnostic views only.

| Shot | View | Pixels | Local frames | Run | Checks |
| --- | --- | --- | --- | --- | ---: |
| F10 | beauty | 2560 × 1440 | 0, 36, 119 | 20261223-180803-cg-coach-v001-4bcd | 45 |
| F10 | clay | 1280 × 720 | 35, 117 | 20261223-180812-cg-coach-v001-9bb5 | 32 |
| F10 | no_fx | 1280 × 720 | 0 | 20261223-180818-cg-coach-v001-d19f | 19 |
| F11 | beauty | 1920 × 1080 | 12, 43, 89 | 20261223-180824-cg-coach-v001-9e91 | 45 |
| F08 | beauty | 1920 × 1080 | 20, 110 | 20261223-180832-cg-coach-v001-cbf6 | 32 |
| F08 | pane | 1280 × 720 | 19 | 20261223-180839-cg-coach-v001-0053 | 19 |
| F11 | fixed | 1280 × 720 | 9, 55 | 20261223-180845-cg-coach-v001-10b7 | 32 |
| F10 | rail | 1280 × 720 | 117 | 20261223-180851-cg-coach-v001-a671 | 19 |
| F08 | side | 1280 × 720 | 17, 58, 102 | 20261223-180145-cg-coach-v001-1ac5 | 45 |

The in-engine images show a sharp break with a dry opening and damp intact glass. Seven’s teal visor, shoulder insignia, rifle support and original direction remain readable in the moving angle. The exit leaves the guard and rails with the shoulder at bottom right. The insignia and gun retain their real handedness. A bright sill crosses the reflected gun and a brief mullion hides the body between bays. The F11 interior resolves the seat most clearly. The scene is intentionally silent and has no on-screen letters, HUD, captions or editorial graphics. Shot audio, the complete 321-frame set, cross-shot pacing review, original game access checks and export acceptance belong to the parent. Neither full image sequence nor cue mix was generated by this worker.

The scene owns the cloth, glass and volume controls. Instantiate once per shot. Set `shot` and `autoplay` before entering the tree, then drive `sample(t)` for an absolute shutter seek. This stops the live clock. The normal clock stops at the authorised duration. The script binds elapsed cue time to the pane, torn edge, dust volume and actor. The exterior mirror renders only during the reflective opening of F10. Glass film fades between 1.913 and 2.704 local seconds. Rain stays on glass and the fading dust source is centred at (6,0.5,−2.36) in the staging volume. The test disposes of its own viewport and scene together. No external service, newly generated model, paid material, persistent worker, or local scratch copy is part of this delivery.

## Reproducible evidence

The local engine check directory rotates. Each PNG was checked against the SHA-256 in its own result. A suffix below identifies the corresponding run in the table.

```text
f63b1c1403cefc2260d3513f5fd587e86b878ba245331c786cf28bf46a46f284 4bcd/beauty/000000.png
984c214b4b53164545a3b69a4b6a3a47ec16206d82a5fb781549975bcee4b193 4bcd/beauty/000036.png
35ead9ad2ef9bb1ba90be3adbee6b1abe458890d844be0c09caa78bb3a2db94d 4bcd/beauty/000119.png
dc697055080b82af42f6835ba3f719164f6ae9baf7c1c8e0eef4b378abe3bb59 9bb5/clay/000035.png
dca1815697f6eee7ea1e0d92280261d53e689b55e48577513afac696dae9eafb 9bb5/clay/000117.png
14e3c2aa0ffaf5777e8ca2cdb6aab6e033fb6712c5552de4a953e7864a38ed7b d19f/no_fx/000000.png
61bb0da17afd5bf52be28829450dd570ef3aa3ec44cd5a591020fe4227c3f2b0 9e91/beauty/000012.png
ca4cd571b80b335700409e8aa5618a14c575c488016765b7aa5bb4ac394f6b0b 9e91/beauty/000043.png
07319492b9fd5b2f9df469f2212b45d0c774d0e2958f88fcd652f7768af771fe 9e91/beauty/000089.png
3412542ef7c11faf8c4f8f82a68330066244cdd9296d91233914da2140f952a6 cbf6/beauty/000020.png
72943100da0aa9ce0ea9b4f708452a91d510728370e3fcd8baa75a1a356ae805 cbf6/beauty/000110.png
5e35481a16b998f6e6193ae5745bbb7be98556a4a2b1537100b4f3b30214ff75 0053/pane/000019.png
d57e12bca5e0d2aca2907d39a97c0bbb582b5d6988a1f291163288ee472d2564 10b7/fixed/000009.png
e98985cdd7ab8749b7d3f8a567f74e1b08dae6a4167af02c8e60b70bb7b8ab05 10b7/fixed/000055.png
3892d5236fbefa5e0de4d6693eefce90099fefecfa35bcac5b54725f85015c9f a671/rail/000117.png
c71487abdc53183adb14a11fa69803fbbd01e2c0d33123aa98a2d6ebf4c019b6 1ac5/side/000017.png
634efaf3bd31ed961f12c44d01aab69414618a193a250194c16d4e6fbbabc200 1ac5/side/000058.png
50edcc11949d676d5f9891a5837adfb985e353a51013f839fca704c9e680e0fe 1ac5/side/000102.png
```

The following 12-digit SHA-256 prefixes cover the 50 direct files and sources in this study, including the isolated review script. Transitive project resources remain at the stated Git revision. Paths are relative to the worktree.

```text
7737b6e6adf8 assets/client/greyline/breakage/Scale.res
7b94cb430dd9 assets/client/greyline/breakage/age.gdshaderinc
99625a685a5a assets/client/greyline/fittings/ClinkerRise.tres
92158c49a68e assets/client/greyline/fittings/ClinkerStacks.tres
638afff0991d assets/client/greyline/fittings/CoolingSaddles.tres
97ba127234bb assets/client/greyline/fittings/FreightBody.tres
ebf0f7ad617b assets/client/greyline/fittings/LeafRail.tres
f7fdbd91baa7 assets/client/greyline/fittings/MailBed.tres
02e09e70cbe6 assets/client/greyline/fittings/MailRails.tres
8e565c81e31a assets/client/greyline/fittings/MailTies.tres
6f0f28a8099d assets/client/greyline/fittings/PointsPost.tres
c640a3d9625f assets/client/greyline/fittings/WorksRib.tres
d303740159f0 assets/client/greyline/fittings/YardPortHead.tres
d9381f616e16 assets/client/greyline/fittings/YardPortLeaf.tres
6cd4a276919e assets/client/greyline/fittings/cast_enamel.gdshaderinc
16e4a032ea71 assets/models/V2-BOLTER/V2-BOLTER.tscn
f37850f72994 assets/v2_foundry/library/rock/roughness.jpg
f3699849f152 assets/v2_hall/textures/v2_ashlar_albedo.png
828a1b215a5d assets/v2_hall/textures/v2_iron_albedo.png
bbaf34edfcab assets/v2_hall/textures/v2_iron_normal.png
410458aa9501 assets/v2_hall/textures/v2_iron_roughness.png
2ab23a8b0498 assets/v2_hall/textures/v2_wet_mask.png
0832e55fab4a effects/grey_steam/Swirl.res
acf928c88c6a game/greyline/air/Suspension.tscn
1c22098fc4bc game/greyline/coach/Bay.res
5ed4c949692d game/greyline/coach/Bench.res
cda0c7bcb530 game/greyline/coach/Saloon.res
96eecb5b8719 game/greyline/coach/Satchel.res
252ff0b571ce game/greyline/coach/Strap.res
251d86678906 game/greyline/coach/Viaduct.res
fb0eb480fcba game/induction/cg/march/RifleHands.tscn
d26d8d74b244 game/induction/cg/march/Ward.tscn
36e2175159d3 game/seven/performance/limb_pose.gd
53675bc4240c tests/cinematics/mercer/coach/Coach.tscn
64ceb1c902b6 tests/cinematics/mercer/coach/cinders.gdshader
e2126db97ca1 tests/cinematics/mercer/coach/coach.gd
28fc9b318564 tests/cinematics/mercer/coach/crossing.gd
10228a48f441 tests/cinematics/mercer/coach/fracture.gd
ccb09f83860a tests/cinematics/mercer/coach/optic.gdshader
e750a6d1ad2a tests/cinematics/mercer/coach/panelling.gdshader
313c5dc25d09 tests/cinematics/mercer/coach/patina.gdshader
2c5c1d973ffd tests/cinematics/mercer/coach/post.gdshader
e73b470ac0f8 tests/cinematics/mercer/coach/rain.gdshader
b70de9a7eb2a tests/cinematics/mercer/coach/soot.gdshader
88f13b0a9bba tests/cinematics/mercer/coach/twill.gdshader
edbbb61216fa tests/cinematics/mercer/window/finish.gdshader
04d2e9b03625 tests/cinematics/mercer/window/ribbon.gd
57433390704a tests/doom/check_util.gd
be3d6667b8e5 tests/induction/cg_coach_check.gd
a52140a161c3 tests/induction/cg_march_check.gd
```
