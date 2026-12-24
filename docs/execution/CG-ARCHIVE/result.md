# D04 and D06 • Central Dispatch studies

Independent local insert studies at ed25e3ab. Production renders, audio, bilingual lettering and any public use are outside this card. No executable game, mission, journal, platform or player data is changed. This setup must never be described as gameplay footage.

## D04 • load path

- D03 establishes a sightline through the upper grille. Use this proposal only if descent really reaches the lower deck. D05 owns the actionable pickup. No extraction, hand on the spanner or motor restart is present here.
- The real ArchiveDrive, ArchiveReader, VoiceCylinder and FieldReliquary are distinct sources. The drive and protruding drum are 12.681 m apart in the original. The local close-up uses an original 1× ArchiveDrive without its motor script and one original 1× VoiceCylinder. A new short linkage and a pinned open wrench bridge these in an independent study. No claim that the wrench was present in the game.
- The frozen 0.45 m pitch-radius wheel has a 30 × 50 × 26 mm tooth at index 24. OffsetJaw is an open, bevelled 30.20 mm die with a 0.10 mm allowance at each side and the closed face. At the heel, a 15.50 mm radius fixed pin takes the load with 0.10 mm clearance. The forward socket sits on the actual crown key. Six static curls sit on the catch. The tooth carries a shallow oil bead and three short drag marks.
- New geometry is deterministic offline Python, following the project's Foundry conventions. Rebuild only local mesh resources with `python3 -B tests/cinematics/dispatch/forge.py`. Add `--check` for a byte check. Material families and wear use UV2. The same exposure controls cover, metallic, roughness and height. Metric texture islands, pixel-filtered grain and view-space slope use the existing iron texture on the new metal. No time source or post effect moves the residue.
- Frame zero is the loaded heel and Ward’s hovering glove. Approach from outside the handle and stop by frame 16. Trace the jam at 37–43, the clevis by 56, forward stem by 69, and one crown at 79. Fingers advance only towards the rim from camera left. Keep the source room low and leave a single leather rub near the reach. No added voice.
- 36 × 20.25 mm gate, 70 mm, 99 frames. Position is solved at the original brass rim's left tangent. Per-vertex checks use the four original skin influences, 16 original bones and bind poses of the Spanwatch glove. Tool clearance is a conservative depth over its projected bounding strip. Drum clearance uses the radial/axial envelope. Checks cover all vertices at 60 Hz. No cloth or physics simulation. Reach gap is 5.56 mm at f95, 2.66 mm at f96, 0.83 mm at f97 and 0.22 mm at f98, via Index3 vertex 1432. Minimum projected hand-to-tool clearance is 26.61 mm. Gear, support, wrench and drum stayed fixed.

## D06 • held and deliberately read

- D05 owns retrieval. D06 can be skipped entirely before D07. The real quest binding in `game/seven/quest/quest_log.gd` connects the HUD tab to `_open_from_hud` and the log entry to `_show_page`. The fourth-chapter branch of `_mail_run` selects `quest.dispatch` only when `mission.core_taken` is true. The source strings below were compared directly to the supplied D06 brief and `localization/messages.json`. The study adds no words, caption, UI, sound, prompt or timestamp.
  - EN “Lowbank pickup and garrison recovery canceled. An hour later, they told us to hold ten more minutes.”
  - ZH “调度单上，低岸接运和守军接回都早已取消。那道多守十分钟的命令，是一小时后才来的。”
- `field_reliquary.gd` and the measured `Machines/CarriedCore/Cylinder` use the same VoiceCylinder asset as the static prop, at the original carried scale of 0.64. The hand study reuses one node and aligns its crown to Held, independent of the physical carrying pose in the campaign. It does not claim the game has this hand insert.
- 36 × 20.25 mm gate, 65 mm, 126 editorial frames. The localized journal belongs on its own layer to camera right. Carrying supplies a stable neutral grip between palm, little finger and thumb around the twelve-sided key. Only a new explicit read can begin the single asymmetric squeeze. Index, middle and ring finger approach the seal with separate delays, reach near f80, then ease slightly without letting go. The camera and drum stay fixed. Leaving or closing cancels immediately, with possession retained on close. Waiting after 4.2 s has no timer consequence. Reopening requires a new action.
- Six skin probes are measured against the actual indexed triangles in the crown frame at 60 Hz. The three held contacts, in order, are 231, 3454 and 4444. Three finger landings are 1773, 2433 and 3101. Bounds use a dodecagonal frustum and conservative circular envelopes of the torus, cap and hub, swept across all 4,485 skin vertices. This tests vertices, not continuous triangle–triangle collision. Measured maximum sustained gap 2.00 mm, maximum sustained drift 2.10 mm, peak finger travel 20.11 mm, minimum simultaneous maximum landing gap 1.51 mm, minimum envelope clearance 0.59 mm. The original rig and bind poses are unchanged.

## Reproduce

Use the isolated worktree or an approved integration tree with all project inputs. The renderer is the existing compatibility backend. Use Studio's selected engine. Keep a dedicated GPU slot for rendered checks and Studio's existing display preference. The checker does not launch gameplay or read a game save.

```sh
W="$PWD"
D=/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.55.9
bash tools/install_webrtc_native.sh
python3 -B tests/cinematics/dispatch/forge.py --check
engine-cli check import --project "$W" --timeout 240
engine-cli check scripts --project "$W" --timeout 240
check_archive() {
  engine-cli check run --project "$W" --label cg-archive-v001 --timeout 180 "$@"
}
check_archive --headless --script "$D/scripts/check_procedural_asset.gd" -- --require-markers=Grip,WorkTip,Bearing res://tests/cinematics/dispatch/Spanner.tscn
check_archive --headless --script "$D/scripts/check_procedural_asset.gd" -- --require-markers=Spindle res://tests/cinematics/dispatch/Coupling.tscn
check_archive --script "$D/scripts/check_scene_surfaces.gd" -- --enclosed-interior --no-ground res://tests/cinematics/dispatch/Archive.tscn
check_archive --script "$D/scripts/check_lookdev_baseline.gd" -- res://tests/cinematics/dispatch/Archive.tscn
plate() {
  check_archive --script "$W/tests/induction/cg_archive_check.gd" --fps 30 --resolution 800x450 -- --language=en "$@"
}
plate shot=D04 width=2560 view=beauty frames=0,16,55,98
plate shot=D06 reading=on width=2560 view=beauty frames=0,45,78,79,80,81,82,125
plate shot=D06 width=960 view=beauty frames=0,80
plate shot=D06 held=off reading=on width=960 view=beauty frames=0,80
```

- Omit frames for the full local sequence. For editorial handles use explicit frame numbers, -8 through shot length +7. Each requested output is a 16:9 native RGB image from a 4× MSAA private SubViewport at 1.0 scale. The small outer window is independent of capture dimensions. Sample phase is (n + 0.5) / 30. The marker `CG_ARCHIVE_RESULT` and isolated `result.json` are both required. Each view writes to `CHECK_OUT/<view>/<six-digit frame>.png`. A refused reading must report rendered false and write no stills.
- Shared views include beauty, clay, front, side, wide, contact, no_rim, hand, body and cylinder. D04 also includes jaw, tool, rear, edge, no_fx, fx and tool_layer. D06 also includes reverse. Body, hand, cylinder, fx and tool_layer are switchable same-camera RGB review passes, not transparent mattes. Material, light and mesh sources remain independently editable. Isolated turnarounds have a rear inspection light.

## Verification and integration

- Local Godot 4.7.2 on Apple M2, engine-cli 0.1.38. Native WebRTC prepared. `check import` ok, corrected candidate `check scripts` ok, 1,844 scripts, no failures or project drift. Scoped `engine-cli code check --file tests/cinematics/dispatch/archive.gd --file tests/induction/cg_archive_check.gd --write --json` has no authored-code diagnostics. API build remains incomplete because the bundled WebRTC extension supplies no class API metadata. The actual script gate passed independently.
- `forge.py --check` reproduced OffsetJaw 6,016 vertices / 3,810 triangles, Stop 830 / 1,242, Coupling 2,904 / 3,458 and Residue 680 / 528. Procedural checks aa21 and 01e7 both passed. Zero degenerate triangles, non-finite values, solid surfaces, disabled culling, exempt nodes or stray viewers. Grip, WorkTip, Toe, Bearing and Spindle present. Changing the die’s wear leaves the collar unchanged.
- Rendered surface check 5145 passed. Closed dispatch housing is an interior macro insert with no floor in frame, so the test requests `--enclosed-interior --no-ground`. One textured rear surface, no exemptions, no uncovered candidates, directional light down_y −0.5446. MultiMesh check ran, no MultiMesh instances. Rendered lookdev 59ef passed with zero warnings, mean luma 0.246, white clipping ratio 0.007, black clipping ratio 0.024 at the baseline camera. These are not all-shot statistics.
- The first D04 beauty review (3339) and clay stage (3126) established the stress line. The opening’s lower-right metal edge was the joint alone. Separate cylinder/body layers confirmed this. In the revised first frame the actual crown now occupies the lower right, with a shoulder point at UV (0.537, 0.859). The 70 mm trajectory at the lock is preserved, with reduced shoulder glare. Numeric eye, hand and axis samples from f37 through f98 match the prior take exactly. The closing frame is byte-identical. The glove briefly overlaps the handle in projection near f16. The 3D probes above show no grab. Views f0 and f37 were compared side by side against the previous take with `ui_art.gd compare` (b2a1 and 1b5a). The coordinator reviewed the revised framing.
- D06’s camera-right 36% is clear of the hand and cylinder. On-axis, reverse, profile, neutral-clay, no-rim, separated hand, cylinder and body passes were visually inspected. The glow ring is the game material. The pre-existing design of the mannequin forearm ends at its bracer. The fixed side and front views are diagnostic, outside the beauty frame.
- Initial refused-take probes returned clean check markers but two GL texture release errors during process exit. The viewport now stays disabled until permitted and queued uploads settle before teardown. Refused-take reruns below emitted no images and no diagnostics. The positive f0, f80 and f125 control was rechecked against the earlier D06 render and all three PNGs matched byte for byte.
- The checker traverses every frame even when saving a sparse image selection. Full local paths are summarized below. Full-resolution sequence capture, independent motion review, mobile viewing, sound, caption, store and gameplay checks remain separate responsibilities. No application of this study to the campaign or public publication is authorized by these checks.

### Exact plate parameters

For the production pass after integration, the two full draws use separate check directories. Do not interleave handles into the 99 or 126 frames. Request alternate views in separate passes at the required size.

```sh
plate shot=D04 width=2560 view=beauty
plate shot=D06 reading=on width=2560 view=beauty
plate shot=D04 width=1024 view=beauty,clay,front,side,contact,jaw,no_rim,no_fx,body,cylinder frames=0,5,10,16,27,37,56,69,98
plate shot=D04 width=1024 view=contact,hand,tool_layer,fx frames=96,97,98,99,100
plate shot=D06 reading=on width=960 view=beauty,clay,front,side,contact,reverse,no_rim,body,cylinder,hand frames=0,16,45,68,78,79,80,81,82,100,125
plate shot=D06 reading=on width=960 view=beauty frames=0,80,125
```

### Local run receipts

Runs from 2026-12-23, identified by suffix and launch time in Asia/Shanghai. All rows have CLI status `passed`, zero engine errors, `result.ok=true`, and `CG_ARCHIVE_RESULT` with failures=0. PNG counts were independently checked in each isolated output. A dash indicates a non-applicable control.

| Time and suffix | Take | Held | Manual read | Rendered | Checks | PNGs | Full path rows |
| --- | --- | --- | --- | --- | ---: | ---: | ---: |
| 175512 2ec0 | D04 | – | – | true | 118 | 90 | 99 |
| 175534 e450 | D06 | true | true | true | 150 | 110 | 126 |
| 175634 ecd1 | D06 | true | false | false | 13 | 0 | 0 |
| 175640 2172 | D06 | false | true | false | 13 | 0 | 0 |
| 175646 e831 | D06 | true | true | true | 34 | 3 | 126 |

Inactive D06 controls were `no_cylinder, read_refused, carry_neutral`. The positive path additionally exercised `manual_read, duplicate_ignored, close_mid, reopen, leave_mid, return_neutral, complete, wait, close`. Neither declined case exposed image data. The anchored camera and held pose stayed unchanged on return. The sample clock does not open, close or replay a journal by itself.

The following SHA-256 values identify local receipts. The original engine check directories are disposable once the lead completes integration. These paths are not dependencies.

```text
5271a266e2263921d5fd9681d1eb35f00456f4c2e47669b97d952db24cc65ad6  .godot/checks/20261223-175534-cg-archive-v001-e450/result.json
357ea9711a70b925b10ac04b7b7183a896b044b58e19a25b259147a032ddb12e  .godot/checks/20261223-175512-cg-archive-v001-2ec0/result.json
e1a0aa0a36eb6a11c2ce7cc8557d232929010f29ea825b75b90be205dd693adb  .godot/checks/20261223-175634-cg-archive-v001-ecd1/result.json
14e0f508ff733a1cd3afe27203a18f027a939a8a23e6cef75eaf33e6a830e55f  .godot/checks/20261223-175640-cg-archive-v001-2172/result.json
31cf6673d0e49976bd362e0faedfcf1e9a73ab5b7cbba2e77261d098e4582654  .godot/checks/20261223-175646-cg-archive-v001-e831/result.json
11eb310a0e05c1e4adad24b899ead0e8172ffac70c894e2fad0bbca70409c905  .godot/checks/20261223-175556-cg-archive-v001-5145/result.json
7ab4b1e572af4a322f7b82392c678b515db407f94be6c9938cfa50ebfb992fd0  .godot/checks/20261223-175603-cg-archive-v001-59ef/result.json
b61b4c723a09e3a03ad02bf76a7dc006c3cf315a7b950429ca031b215eb411cb  .godot/checks/20261223-175512-cg-archive-v001-2ec0/beauty/000000.png
d9936ffa587f1492054f2d68b3b103c2b60db88294e28eec7fce6dcb9ec504de  .godot/checks/20261223-175534-cg-archive-v001-e450/beauty/000080.png
```

### Recovery

Apply local commits 1266d4c0, 17338025, c77e1f1e and the subsequent verification update in order. The shared source is the editable `tests/cinematics/dispatch/Archive.tscn`, hand rig instance, material, mesh files and sampler in that directory. `tests/induction/cg_archive_check.gd` is the only checker. No quest state import, external asset, paid service, SDK replacement, account action or unpublished executable is needed. The lead keeps the release-independent rendered masters and review evidence under the main CG output. The temporary vertex probe directory was removed. Read-only asset scratch inventory reported no proposed items.

### Local sample ledger

<details>
<summary>D04 · 99 frame centres. XYZ and gaps in mm.</summary>

The repeated target point is (−276, −440, 382). The last column is empty when the hand no longer overlaps the expanded tool strip. Full precision samples, camera axes, contact handles and coordinates are reproducible from `result.json` of an isolated plate check.

```csv
frame,time_s,wrist_x,wrist_y,wrist_z,tip_x,tip_y,tip_z,eye_x,eye_y,eye_z,gap_to_rim,drum_envelope,tool_depth
0,0.016667,-469.892,-116.038,204.935,-293.055,-159.528,160.246,-309.691,-507.369,1529.987,357.953,134.485,94.070
1,0.050000,-469.068,-116.326,204.441,-292.219,-159.941,159.922,-299.259,-495.939,1517.789,357.791,134.072,92.949
2,0.083333,-467.523,-116.867,203.514,-290.482,-160.546,159.411,-286.195,-481.060,1502.767,357.561,133.428,92.382
3,0.116667,-465.364,-117.623,202.218,-287.818,-161.148,158.840,-270.937,-463.094,1484.993,357.349,132.715,91.670
4,0.150000,-462.697,-118.556,200.618,-284.392,-161.743,158.237,-253.940,-442.417,1464.530,357.166,131.950,69.235
5,0.183333,-459.630,-119.630,198.778,-280.372,-162.327,157.629,-235.658,-419.415,1441.449,357.021,131.151,64.101
6,0.216667,-456.268,-120.806,196.761,-275.924,-162.897,157.045,-216.537,-394.476,1415.830,356.919,130.334,56.293
7,0.250000,-452.720,-122.048,194.632,-271.215,-163.449,156.510,-197.004,-367.986,1387.775,356.860,129.498,52.897
8,0.283333,-449.091,-123.318,192.455,-266.404,-163.984,156.047,-177.457,-340.322,1357.407,356.836,128.571,51.529
9,0.316667,-445.489,-124.579,190.294,-261.648,-164.503,155.673,-158.259,-311.851,1324.872,356.831,127.156,49.749
10,0.350000,-442.021,-125.793,188.213,-257.096,-165.011,155.405,-139.729,-282.923,1290.341,356.822,124.296,48.573
11,0.383333,-438.793,-126.922,186.276,-252.893,-165.513,155.252,-122.139,-253.867,1254.010,356.780,122.998,47.577
12,0.416667,-435.913,-127.931,184.548,-249.175,-166.019,155.223,-105.708,-224.989,1216.091,356.669,121.621,39.991
13,0.450000,-433.486,-128.780,183.092,-246.077,-166.539,155.327,-90.606,-196.572,1176.817,356.451,119.474,36.286
14,0.483333,-431.621,-129.433,181.972,-243.728,-167.082,155.571,-76.947,-168.868,1136.432,356.085,118.070,32.013
15,0.516667,-430.423,-129.852,181.254,-242.257,-167.659,155.961,-64.793,-142.100,1095.190,355.530,117.327,29.052
16,0.550000,-430.000,-130.000,181.000,-241.785,-168.260,156.521,-54.163,-116.460,1053.351,354.759,116.762,26.613
17,0.583333,-430.000,-130.000,181.000,-241.799,-168.739,157.174,-45.027,-92.109,1011.176,353.976,116.241,27.005
18,0.616667,-430.000,-130.000,181.000,-241.813,-169.128,157.708,-37.322,-69.176,968.928,353.337,115.763,27.364
19,0.650000,-430.000,-130.000,181.000,-241.825,-169.416,158.102,-30.952,-47.760,926.864,352.866,115.411,27.644
20,0.683333,-430.000,-130.000,181.000,-241.832,-169.587,158.336,-25.797,-27.928,885.240,352.585,115.202,27.811
21,0.716667,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-21.722,-9.719,844.305,352.513,115.149,27.854
22,0.750000,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-18.580,6.855,804.303,352.513,115.149,27.854
23,0.783333,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-16.224,21.807,765.473,352.513,115.149,27.854
24,0.816667,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-14.508,35.172,728.048,352.513,115.149,27.854
25,0.850000,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-13.298,47.005,692.257,352.513,115.149,27.854
26,0.883333,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-12.473,57.377,658.324,352.513,115.149,27.854
27,0.916667,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-11.929,66.372,626.469,352.513,115.149,27.854
28,0.950000,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-11.583,74.085,596.910,352.513,115.149,27.854
29,0.983333,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-11.374,80.614,569.862,352.513,115.149,27.854
30,1.016667,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-11.262,86.062,545.538,352.513,115.149,27.854
31,1.050000,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-11.230,90.526,524.149,352.513,115.149,27.854
32,1.083333,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-11.278,94.098,505.907,352.513,115.149,27.854
33,1.116667,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-11.425,96.861,491.021,352.513,115.149,27.854
34,1.150000,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-11.700,98.876,479.703,352.513,115.149,27.854
35,1.183333,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-12.144,100.188,472.167,352.513,115.149,27.854
36,1.216667,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-12.808,100.845,468.458,352.513,115.149,27.854
37,1.250000,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-13.809,101.231,466.742,352.513,115.149,27.854
38,1.283333,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-15.174,101.467,466.397,352.513,115.149,27.854
39,1.316667,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-16.621,101.674,466.322,352.513,115.149,27.854
40,1.350000,-430.000,-130.000,181.000,-241.834,-169.631,158.397,-18.077,101.882,466.242,352.513,115.149,27.854
41,1.383333,-430.191,-130.099,181.273,-242.025,-169.730,158.670,-19.540,102.091,466.157,352.244,115.049,28.128
42,1.416667,-431.083,-130.565,182.553,-242.917,-170.196,159.950,-21.011,102.301,466.066,350.991,114.584,29.407
43,1.450000,-432.627,-131.370,184.768,-244.545,-171.138,162.084,-22.475,102.385,466.438,348.768,113.778,31.623
44,1.483333,-434.737,-132.471,187.796,-247.146,-173.030,164.649,-23.889,101.844,469.112,345.466,112.622,34.650
45,1.516667,-437.327,-133.823,191.513,-250.637,-175.777,167.557,-25.267,100.681,474.110,341.237,112.058,38.377
46,1.550000,-440.312,-135.380,195.796,-254.907,-179.217,170.770,-26.628,98.965,481.242,336.260,110.556,42.750
47,1.583333,-443.606,-137.099,200.522,-259.846,-183.185,174.249,-27.988,96.769,490.312,330.720,108.990,48.282
48,1.616667,-447.123,-138.934,205.568,-265.333,-187.518,177.958,-29.362,94.168,501.127,324.798,105.272,58.501
49,1.650000,-450.777,-140.840,210.811,-271.264,-192.213,181.943,-30.762,91.239,513.491,318.502,101.288,64.150
50,1.683333,-454.483,-142.774,216.128,-277.505,-197.164,186.173,-32.201,88.055,527.209,311.961,97.047,70.001
51,1.716667,-458.154,-144.689,221.395,-283.887,-202.193,190.553,-33.686,84.691,542.085,305.395,92.800,75.955
52,1.750000,-461.706,-146.542,226.491,-290.222,-207.135,194.975,-35.225,81.215,557.926,299.010,88.683,87.467
53,1.783333,-465.051,-148.287,231.291,-296.306,-211.839,199.318,-36.824,77.692,574.539,292.988,85.521,93.175
54,1.816667,-468.105,-149.881,235.672,-301.920,-216.176,203.456,-38.486,74.181,591.733,287.484,84.900,102.432
55,1.850000,-470.781,-151.277,239.512,-306.834,-220.030,207.256,-40.213,70.737,609.320,282.618,84.074,108.384
56,1.883333,-473.211,-153.069,243.306,-311.036,-223.938,211.211,-42.005,67.407,627.113,277.631,81.568,112.776
57,1.916667,-475.485,-155.781,247.462,-314.469,-228.377,215.735,-43.861,64.230,644.930,271.861,79.131,117.493
58,1.950000,-477.475,-159.274,251.758,-317.026,-233.254,220.583,-45.778,61.241,662.590,265.486,77.880,121.703
59,1.983333,-479.087,-163.427,256.013,-319.178,-238.798,225.404,-48.056,58.298,680.406,258.590,76.527,122.655
60,2.016667,-480.706,-168.371,260.740,-321.370,-245.163,230.678,-51.559,55.010,699.548,250.835,75.544,131.679
61,2.050000,-482.608,-174.177,266.291,-323.874,-252.404,236.750,-56.315,51.500,719.784,242.036,74.055,131.263
62,2.083333,-484.763,-180.759,272.584,-326.655,-260.422,243.528,-62.291,47.904,740.803,232.354,73.326,131.249
63,2.116667,-487.145,-188.031,279.536,-329.679,-269.115,250.924,-69.451,44.328,762.305,221.955,73.754,141.533
64,2.150000,-489.724,-195.906,287.066,-332.808,-278.332,258.889,-77.750,40.854,784.006,210.997,74.335,155.245
65,2.183333,-492.472,-204.299,295.090,-335.864,-287.909,267.398,-87.140,37.532,805.634,199.622,74.963,166.058
66,2.216667,-495.362,-213.123,303.526,-338.829,-297.766,276.374,-97.563,34.382,826.937,187.975,75.760,181.619
67,2.250000,-498.364,-222.291,312.292,-341.688,-307.822,285.739,-108.953,31.397,847.674,176.216,76.503,198.057
68,2.283333,-501.452,-231.719,321.306,-344.431,-317.997,295.418,-121.240,28.536,867.622,164.511,77.448,224.968
69,2.316667,-504.595,-241.319,330.484,-347.044,-328.207,305.335,-134.340,25.731,886.575,153.044,78.612,
70,2.350000,-507.767,-251.005,339.745,-349.518,-338.372,315.413,-148.164,22.888,904.339,142.011,79.513,
71,2.383333,-510.940,-260.691,349.006,-351.845,-348.408,325.576,-162.614,19.885,920.745,131.626,80.341,
72,2.416667,-514.083,-270.291,358.184,-354.017,-358.233,335.745,-177.679,16.696,936.948,122.115,80.916,
73,2.450000,-517.171,-279.718,367.197,-356.025,-367.765,345.839,-193.356,13.370,953.741,113.709,81.530,
74,2.483333,-520.173,-288.887,375.964,-357.819,-376.832,355.754,-209.587,9.926,971.035,106.646,82.256,
75,2.516667,-523.063,-297.711,384.400,-359.351,-385.278,365.387,-226.311,6.381,988.740,101.083,83.040,
76,2.550000,-525.811,-306.103,392.424,-360.622,-393.030,374.652,-243.466,2.752,1006.766,97.062,83.858,
77,2.583333,-528.386,-313.984,399.953,-361.626,-400.019,383.453,-260.985,-0.942,1025.027,94.512,84.669,
78,2.616667,-530.258,-321.808,406.800,-361.855,-406.701,391.585,-278.803,-4.685,1043.436,92.584,84.928,
79,2.650000,-531.058,-329.613,412.652,-360.959,-413.118,398.712,-296.848,-8.459,1061.908,90.664,84.223,
80,2.683333,-530.781,-337.048,417.274,-358.950,-418.914,404.568,-315.048,-12.246,1080.359,88.514,82.497,
81,2.716667,-529.456,-343.850,420.520,-355.870,-423.820,408.975,-333.327,-16.031,1098.706,85.841,79.720,
82,2.750000,-527.138,-349.845,422.326,-351.788,-427.656,411.832,-351.610,-19.796,1116.868,82.378,75.899,
83,2.783333,-523.911,-354.944,422.711,-346.798,-430.329,413.119,-369.816,-23.523,1134.767,77.938,71.091,
84,2.816667,-519.885,-359.137,421.769,-341.062,-431.925,412.920,-387.863,-27.196,1152.323,72.487,65.438,
85,2.850000,-515.192,-362.484,419.660,-334.756,-432.601,411.397,-405.668,-30.798,1169.462,66.115,59.118,
86,2.883333,-510.115,-365.503,416.985,-328.175,-432.913,409.140,-423.146,-34.312,1186.108,59.237,52.481,
87,2.916667,-504.901,-368.603,414.237,-321.580,-433.315,406.641,-440.208,-37.722,1202.187,52.244,45.827,
88,2.950000,-499.644,-371.728,411.466,-315.078,-433.799,403.950,-456.765,-41.009,1217.628,45.248,39.268,
89,2.983333,-494.440,-374.823,408.723,-308.772,-434.358,401.122,-472.728,-44.159,1232.360,38.359,32.915,
90,3.016667,-489.382,-377.831,406.058,-302.764,-434.992,398.214,-488.005,-47.154,1246.313,31.690,26.876,
91,3.050000,-484.564,-380.695,403.519,-297.157,-435.698,395.288,-502.502,-49.977,1259.419,25.351,21.257,
92,3.083333,-480.083,-383.359,401.157,-292.050,-436.477,392.410,-516.128,-52.612,1271.611,19.452,16.159,
93,3.116667,-476.032,-385.768,399.022,-287.545,-437.329,389.645,-528.788,-55.043,1282.822,14.102,11.647,
94,3.150000,-472.505,-387.865,397.163,-283.722,-438.213,387.095,-540.388,-57.251,1292.985,9.422,7.768,
95,3.183333,-469.597,-389.594,395.631,-280.587,-438.957,384.973,-550.834,-59.221,1302.034,5.564,4.602,
96,3.216667,-467.404,-390.899,394.475,-278.226,-439.519,383.368,-560.034,-60.937,1309.903,2.657,2.230,
97,3.250000,-466.018,-391.722,393.744,-276.738,-439.875,382.353,-567.894,-62.381,1316.525,0.828,0.738,
98,3.283333,-465.535,-392.010,393.490,-276.220,-440.000,382.000,-574.323,-63.536,1321.832,0.220,0.220,
```

</details>

<details>
<summary>D06 · 126 frame centres. Point-to-triangle and drift values in mm.</summary>

The first three gaps are the held key contacts. The next three measure the finger approach to the ring. The largest of those three gaps first reaches its minimum at f81. Drift is measured relative to the three neutral contact points in the rigid frame, without camera movement.

```csv
frame,time_s,palm,little,thumb,index,middle,ring,worst_drift,envelope
0,0.016667,0.617,1.998,1.900,18.216,17.757,8.401,0.000,0.610
1,0.050000,0.617,1.997,1.899,18.208,17.749,8.396,0.001,0.610
2,0.083333,0.617,1.996,1.898,18.193,17.733,8.385,0.003,0.610
3,0.116667,0.617,1.995,1.897,18.171,17.711,8.370,0.005,0.610
4,0.150000,0.617,1.993,1.896,18.144,17.682,8.352,0.008,0.610
5,0.183333,0.617,1.991,1.894,18.110,17.648,8.329,0.011,0.610
6,0.216667,0.617,1.989,1.892,18.073,17.610,8.304,0.015,0.610
7,0.250000,0.617,1.986,1.890,18.031,17.567,8.276,0.020,0.610
8,0.283333,0.617,1.983,1.888,17.985,17.521,8.246,0.025,0.610
9,0.316667,0.617,1.980,1.886,17.937,17.473,8.215,0.030,0.610
10,0.350000,0.617,1.977,1.883,17.887,17.423,8.182,0.035,0.610
11,0.383333,0.617,1.974,1.880,17.835,17.371,8.150,0.041,0.610
12,0.416667,0.617,1.971,1.878,17.782,17.319,8.117,0.046,0.610
13,0.450000,0.617,1.967,1.875,17.729,17.267,8.085,0.052,0.610
14,0.483333,0.617,1.964,1.872,17.676,17.216,8.054,0.058,0.610
15,0.516667,0.617,1.961,1.869,17.624,17.166,8.024,0.064,0.610
16,0.550000,0.617,1.958,1.867,17.574,17.119,7.996,0.069,0.610
17,0.583333,0.617,1.955,1.864,17.526,17.074,7.971,0.074,0.610
18,0.616667,0.617,1.952,1.862,17.481,17.034,7.948,0.079,0.610
19,0.650000,0.617,1.949,1.859,17.440,16.997,7.929,0.084,0.610
20,0.683333,0.617,1.946,1.857,17.403,16.966,7.914,0.088,0.610
21,0.716667,0.617,1.944,1.855,17.370,16.940,7.898,0.092,0.610
22,0.750000,0.617,1.942,1.854,17.343,16.919,7.869,0.095,0.610
23,0.783333,0.617,1.941,1.852,17.322,16.880,7.828,0.098,0.610
24,0.816667,0.617,1.940,1.851,17.291,16.820,7.772,0.100,0.610
25,0.850000,0.617,1.937,1.850,17.235,16.736,7.700,0.105,0.610
26,0.883333,0.617,1.933,1.847,17.155,16.625,7.614,0.112,0.610
27,0.916667,0.617,1.927,1.843,17.046,16.487,7.514,0.122,0.610
28,0.950000,0.617,1.919,1.837,16.908,16.325,7.400,0.136,0.610
29,0.983333,0.617,1.909,1.830,16.743,16.138,7.275,0.152,0.610
30,1.016667,0.617,1.898,1.822,16.552,15.928,7.138,0.172,0.610
31,1.050000,0.617,1.885,1.811,16.336,15.697,6.992,0.194,0.610
32,1.083333,0.617,1.870,1.800,16.096,15.445,6.835,0.219,0.610
33,1.116667,0.617,1.854,1.787,15.834,15.173,6.671,0.247,0.610
34,1.150000,0.617,1.836,1.773,15.551,14.883,6.499,0.277,0.610
35,1.183333,0.617,1.817,1.758,15.247,14.576,6.322,0.309,0.610
36,1.216667,0.617,1.797,1.742,14.925,14.252,6.139,0.344,0.610
37,1.250000,0.617,1.776,1.724,14.586,13.912,5.953,0.381,0.610
38,1.283333,0.617,1.753,1.706,14.230,13.559,5.765,0.419,0.610
39,1.316667,0.617,1.730,1.687,13.859,13.193,5.577,0.460,0.610
40,1.350000,0.617,1.705,1.667,13.474,12.815,5.389,0.502,0.610
41,1.383333,0.617,1.679,1.646,13.076,12.426,5.203,0.546,0.610
42,1.416667,0.617,1.653,1.624,12.667,12.027,5.022,0.591,0.610
43,1.450000,0.617,1.626,1.602,12.248,11.620,4.848,0.637,0.610
44,1.483333,0.617,1.598,1.579,11.820,11.206,4.677,0.685,0.610
45,1.516667,0.617,1.570,1.555,11.385,10.785,4.507,0.733,0.610
46,1.550000,0.617,1.541,1.531,10.943,10.358,4.335,0.783,0.610
47,1.583333,0.617,1.511,1.507,10.496,9.928,4.163,0.833,0.610
48,1.616667,0.617,1.481,1.482,10.045,9.495,3.991,0.884,0.610
49,1.650000,0.617,1.451,1.457,9.592,9.060,3.820,0.936,0.610
50,1.683333,0.617,1.421,1.432,9.138,8.624,3.650,0.988,0.610
51,1.716667,0.617,1.390,1.407,8.683,8.189,3.481,1.040,0.610
52,1.750000,0.617,1.359,1.381,8.231,7.755,3.314,1.092,0.610
53,1.783333,0.617,1.329,1.356,7.781,7.323,3.149,1.144,0.610
54,1.816667,0.617,1.298,1.330,7.335,6.896,2.987,1.196,0.610
55,1.850000,0.617,1.268,1.305,6.896,6.473,2.828,1.248,0.610
56,1.883333,0.617,1.238,1.280,6.463,6.057,2.672,1.300,0.610
57,1.916667,0.617,1.210,1.254,6.040,5.648,2.520,1.351,0.610
58,1.950000,0.617,1.184,1.230,5.628,5.248,2.372,1.401,0.610
59,1.983333,0.617,1.159,1.205,5.228,4.858,2.228,1.451,0.610
60,2.016667,0.617,1.137,1.181,4.843,4.479,2.089,1.500,0.610
61,2.050000,0.617,1.117,1.158,4.481,4.113,1.955,1.548,0.610
62,2.083333,0.617,1.099,1.134,4.146,3.761,1.827,1.594,0.610
63,2.116667,0.617,1.083,1.112,3.831,3.424,1.704,1.640,0.610
64,2.150000,0.617,1.069,1.090,3.536,3.105,1.587,1.684,0.610
65,2.183333,0.617,1.057,1.069,3.262,2.805,1.477,1.726,0.610
66,2.216667,0.617,1.047,1.049,3.012,2.526,1.373,1.767,0.610
67,2.250000,0.617,1.038,1.029,2.788,2.271,1.276,1.806,0.610
68,2.283333,0.617,1.032,1.010,2.592,2.041,1.187,1.844,0.610
69,2.316667,0.617,1.027,0.993,2.425,1.839,1.105,1.879,0.610
70,2.350000,0.617,1.023,0.976,2.277,1.666,1.030,1.912,0.610
71,2.383333,0.617,1.019,0.960,2.141,1.525,0.964,1.943,0.610
72,2.416667,0.617,1.016,0.946,2.017,1.414,0.907,1.971,0.610
73,2.450000,0.617,1.013,0.932,1.906,1.328,0.858,1.997,0.610
74,2.483333,0.617,1.010,0.920,1.807,1.255,0.818,2.020,0.609
75,2.516667,0.617,1.008,0.909,1.722,1.194,0.788,2.041,0.601
76,2.550000,0.617,1.006,0.900,1.651,1.146,0.767,2.059,0.596
77,2.583333,0.617,1.004,0.892,1.593,1.111,0.757,2.073,0.594
78,2.616667,0.617,1.002,0.885,1.550,1.090,0.755,2.085,0.594
79,2.650000,0.617,1.002,0.880,1.522,1.084,0.755,2.093,0.594
80,2.683333,0.617,1.001,0.877,1.509,1.084,0.755,2.098,0.594
81,2.716667,0.617,1.001,0.875,1.509,1.084,0.758,2.099,0.594
82,2.750000,0.617,1.001,0.875,1.509,1.085,0.770,2.099,0.597
83,2.783333,0.617,1.001,0.875,1.509,1.096,0.791,2.099,0.602
84,2.816667,0.617,1.001,0.875,1.516,1.119,0.820,2.099,0.609
85,2.850000,0.617,1.001,0.875,1.537,1.155,0.858,2.096,0.610
86,2.883333,0.617,1.002,0.877,1.571,1.202,0.903,2.090,0.610
87,2.916667,0.617,1.003,0.881,1.618,1.260,0.955,2.081,0.610
88,2.950000,0.617,1.004,0.886,1.678,1.328,1.014,2.069,0.610
89,2.983333,0.617,1.006,0.892,1.748,1.407,1.079,2.055,0.610
90,3.016667,0.617,1.008,0.899,1.831,1.504,1.151,2.038,0.610
91,3.050000,0.617,1.010,0.908,1.923,1.627,1.229,2.019,0.610
92,3.083333,0.617,1.013,0.917,2.026,1.774,1.312,1.998,0.610
93,3.116667,0.617,1.016,0.928,2.138,1.945,1.400,1.974,0.610
94,3.150000,0.617,1.019,0.940,2.260,2.138,1.493,1.949,0.610
95,3.183333,0.617,1.022,0.953,2.390,2.350,1.590,1.922,0.610
96,3.216667,0.617,1.025,0.966,2.532,2.580,1.691,1.893,0.610
97,3.250000,0.617,1.029,0.980,2.695,2.826,1.796,1.862,0.610
98,3.283333,0.617,1.034,0.995,2.879,3.085,1.904,1.831,0.610
99,3.316667,0.617,1.040,1.011,3.081,3.356,2.015,1.798,0.610
100,3.350000,0.617,1.047,1.027,3.300,3.637,2.128,1.764,0.610
101,3.383333,0.617,1.056,1.044,3.534,3.926,2.243,1.729,0.610
102,3.416667,0.617,1.066,1.061,3.781,4.223,2.359,1.693,0.610
103,3.450000,0.617,1.077,1.079,4.038,4.524,2.477,1.657,0.610
104,3.483333,0.617,1.089,1.097,4.305,4.829,2.596,1.620,0.610
105,3.516667,0.617,1.103,1.115,4.585,5.137,2.714,1.582,0.610
106,3.550000,0.617,1.118,1.133,4.877,5.446,2.833,1.544,0.610
107,3.583333,0.617,1.134,1.151,5.179,5.755,2.951,1.507,0.610
108,3.616667,0.617,1.151,1.170,5.484,6.062,3.068,1.469,0.610
109,3.650000,0.617,1.169,1.188,5.791,6.366,3.183,1.431,0.610
110,3.683333,0.617,1.187,1.206,6.098,6.666,3.296,1.394,0.610
111,3.716667,0.617,1.207,1.225,6.404,6.961,3.407,1.357,0.610
112,3.750000,0.617,1.226,1.242,6.706,7.250,3.515,1.321,0.610
113,3.783333,0.617,1.246,1.260,7.003,7.530,3.619,1.285,0.610
114,3.816667,0.617,1.266,1.277,7.293,7.802,3.719,1.250,0.610
115,3.850000,0.617,1.286,1.294,7.576,8.063,3.815,1.217,0.610
116,3.883333,0.617,1.305,1.310,7.850,8.313,3.905,1.184,0.610
117,3.916667,0.617,1.324,1.326,8.112,8.550,3.990,1.153,0.610
118,3.950000,0.617,1.341,1.341,8.363,8.773,4.069,1.123,0.610
119,3.983333,0.617,1.358,1.355,8.600,8.980,4.142,1.094,0.610
120,4.016667,0.617,1.374,1.369,8.822,9.172,4.207,1.068,0.610
121,4.050000,0.617,1.388,1.382,9.028,9.346,4.265,1.043,0.610
122,4.083333,0.617,1.401,1.393,9.216,9.501,4.315,1.020,0.610
123,4.116667,0.617,1.414,1.404,9.385,9.636,4.357,1.000,0.610
124,4.150000,0.617,1.424,1.414,9.533,9.750,4.389,0.981,0.610
125,4.183333,0.617,1.434,1.422,9.661,9.841,4.412,0.965,0.610
```

</details>
