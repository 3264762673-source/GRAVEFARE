# CG-STRIKE • South Bank, P03 to P06

Local integration component, authored on `cg1223-strike` from `7f57f08d`. Runtime in `fd3db37a` and `4411ac3e`. Native Apple M2, OpenGL 4.1 Metal Compatibility, GameWave World 1.5.12, Godot 4.7.2.stable.editor_host.custom_build. Local technical review covers this effect and performance. The lead owns the continuous 1,914-frame take, sound mix and final release decision. No external services, billed jobs, new GLB, sound takes or uploads.

[Game, M357](photo/M0357.png) · [Same camera, added effect off](photo/noFX0357.png) · [Zero flash at 11.910](photo/dim11910.png) · [Visor off](photo/clean0357.jpg)

| M355 | M356 | M357 | M358 | M359 |
|---|---|---|---|---|
| ![Last gunfire](photo/M0355.jpg) | ![Blade enters](photo/M0356.jpg) | ![Grazing contact](photo/M0357.png) | ![Release](photo/M0358.jpg) | ![Clear](photo/M0359.jpg) |

## Hookup and release

Keep `game/induction/Orders.tscn` → `RailDrama/Defence` → `game/induction/FrontLine.tscn` → `ImpactFX`. The editable instance is [Impact.tscn](../../../effects/cg_shore/Impact.tscn) with [impact.gd](../../../effects/cg_shore/impact.gd), [crossfire.gd](../../../effects/cg_shore/crossfire.gd), [splinter.gdshader](../../../effects/cg_shore/splinter.gdshader) and [sweep_contact.gd](../../../effects/cg_shore/sweep_contact.gd). Keep the original film clock as the sole sampler. No scene-specific process, extra lights, shadow emitters, camera assignment, HUD control, input, profile or service registration. The existing player settings are read only. Scene sampling clears and stamps the pooled layers every call. Stop also clears the original firelight and hides the defence. Imported and game dependencies, script and resource hashes are in [dependencies.sha256](dependencies.sha256), relative to the project root.

The real `attack_sweep` still begins at 10.960. Following the lead's resolution of the conflicting cue, the four original late reports at 11.170, 11.330, 11.650 and 11.810 remain in `BURSTS`. One 0.950 s swing meets the lens at 11.910. The first-person rig and both camera cuts stay as authored. [M93](photo/M0093.jpg), [M165](photo/M0165.jpg), [M166](photo/M0166.jpg) and [M1610](photo/M1610.jpg) are boundary samples. P06 hand contact, the original P15 response, scene length of 63.8 s and the single return to player control remain wired to the same clock.

## Blade and optical reference

The existing POV has no helmet collider or visible head. The reference is a reconstruction from Ward's actual cyan glass on `assets/models/Spanwatch/Head.res`, vertex 5024. Pupil assumed at (−1.15, 8.15, 8.40) in authored units, scale 0.012941176 m per unit, +Z face registered to the camera's −Z, level eye (0, 1.62, 0) at yaw 0.26 rad. The small animated roll remains on the real camera. Measured distances are to this reference. They do not establish a simulated collision with an invisible game object.

Before correction the fully weighted right blade vertex 3683 at impact was (−0.005, +0.008, −0.106) m in camera space, screen (0.481, 0.447). The old overlay centre was (0.982, 0.280). The replacement rotates the right wrist about the current clip's hand and solves the two existing links only inside −122 to +96 ms. The same tip now measures (+0.10487, +0.03758, −0.08714) m, screen (0.9658, 0.2033). A single white contact glint stays on the world mark. `visor_telemetry.gd` draws a thin edge nick there in the existing visor pass. No full-frame colour fill remains. Setting the whole visor invisible omits the hairlines as well as its instrumentation. The world effect remains.

| Measurement | Observed |
|---|---|
| Tip to edge at −1 ms, contact, +1 ms | 6.504 mm, 0.021 mm, 3.720 mm |
| Closest blade sample to any of 346 recovered lens vertices outside impact | 3.545 mm |
| Step coverage | Every 20 ms through the windup, then every 1 ms at 11.783–12.012 inclusive |
| Worst change from rest length, both links | 0.00111 mm |
| Peak wrist rotation and tip step over 1 ms | 1.581° and 20.525 mm |
| M357 frame centre | 11.916667 s, tip (0.97973, 0.15580), already moving off the mark |
| M356 through M360 visible metal pieces | 0, 9, 9, 5, 0 |
| Shutter | Alpha 0.038 at M363, 0.399 at M370, 1.000 at M383, M400 and M414, 0.032 at M462 |

[tip.csv](tip.csv) has camera-space points and normalized coordinates. [sweep.csv](sweep.csv) has defence-local metres and link lengths. [Side movement](photo/side11700.jpg), [approach](photo/side11850.jpg) and [contact](photo/side11910.jpg) are inspection views captured after production plates. The first-person hands and gun are separate from Ward's hidden body in this angle. They belong in the eye camera only. [Slump](photo/M0370.jpg), [black with existing skip control](photo/M0383.jpg) and [recovery](photo/M0462.jpg) show the original handoff.

## Contacts, accessibility and rendering

The [shot witness](anchors.csv) samples the real muzzle at each original shot and follows the authored aim line to the first skinned face at +46 ms, the original spent-mark onset. It evaluates the displaced Tideline triangle mesh for downward misses. The shipped table keeps absolute marks stable during seeks without reskinning the crowd at runtime. Normal camera travel is the reference for this cinematic tracer path. The visible muzzle flare follows the live socket at every motion setting. If a clip, route or gun changes, rerun the witness and update the baked marks before accepting a new take.

- Eleven of eighteen POV rounds reach visible actor geometry. Two rising misses at 11.170 and 11.330 receive no impact flare. Five low shots at 7.540, 7.700, 8.160, 8.330 and 8.490 reach sea triangles. Their fans share the droplet pool for 300 ms. Foreground soldiers can occlude a distant contact. No water appears on dry hits.
- The 6.440 s shell hits exposed shingle at (7.5, −0.062112, −8.1). The 9.130 s shell hits the wash at (−4.5, 0.071098, −8.9). The existing surf shader's wash plus fringe term is approximately −0.55 and +1.18 respectively, outside the blend interval [−0.09, 0.18]. The first gives [low debris](photo/M0198.jpg), the second [spray](photo/M0280.jpg). Four original detached debris cues bind to sampled skin vertices.
- The [muzzle](photo/M0335.jpg) uses the project's D54 atlas and true depth. The isolated glint uses the existing D54 spark cell's green channel to avoid pink fringes, with its optical centre over the mark. The final spent flare ends at 11.904. No muzzle light, live tracer or spent hot spot carries into the hit.
- [Normal](photo/normal11910.jpg), [half flash](photo/half11910.jpg), [zero flash](photo/dim11910.png) and [reduced motion](photo/still11917.jpg) exercise the existing settings. At zero flash the new additive elements and impulsive gun lights disappear. The light-free [battery sample](photo/battery0.jpg) retains smoke. At zero movement or disabled impact detail the pooled debris and spray are suppressed. The original roll floor and split between scene lighting and the unrelated existing actor materials remain.
- At high detail the three pools hold 72 drops, 32 dark grains and 9 metal slivers. Medium and low use 66% and 33% of the budgets. The three depth-tested textured planes are active only in their timing windows. No HMD overlay plane, full-screen post pass or new light budget. [film.csv](film.csv) records total viewport draws including the HUD and per-layer visible counts. The Apple Compatibility viewport's GPU timer returned zero throughout. GPU milliseconds and a frame-rate budget therefore remain unverified.
- In [delta.csv](delta.csv) a pixel counts if any RGB channel differs by more than 15 of 255 between matching images. At M357, 7,446 of 2,073,600 pixels changed above this threshold, bounded by x 1728–1919 and y 132–318. The jump from M1610 back to M357 has only one pixel above threshold. Full-frame comparisons include incidental simulation and UI differences. The reduced-motion camera intentionally differs.
- The audio probe stops the crash player after each observed start. A jump 11.806 → 11.948, repeated sampling, and backward seek produced one start. A 11.500 → 12.500 skip marked the event consumed, with no late sound. Both paths consumed every original burst. The unchanged sound mix and complete playback are the lead's review.

## Checks and recovery

Run from the isolated checkout. The main preview and user profile are outside this route. Native execution uses a private check home, save disabled and settings restored before the skip. The script under test is [cg_strike_check.gd](../../../tests/induction/cg_strike_check.gd).

```sh
P="$PWD"
T="$P/tests/induction/cg_strike_check.gd"
bash tools/install_webrtc_native.sh
engine-cli check import --project "$P" --timeout 180
engine-cli check scripts --project "$P" --timeout 180
engine-cli check run --project "$P" --script "$T" --label cg-strike-v001 --timeout 180 --fps 30 --headless
engine-cli check run --project "$P" --script "$T" --label cg-strike-v001 --timeout 180 --fps 30 --resolution 1920x1080
engine-cli check run --project "$P" --script "$T" --label cg-strike-v001 --timeout 180 --fps 30 --resolution 1920x1080 -- anchors
```

| Receipt | Outcome |
|---|---|
| Strict import 20261223-181212-import-026d | ok, no errors |
| Scripts 20261223-181851-scripts-df37 | 1,852 scripts, no failed or stale imports, no errors |
| [Real game 20261223-181302-cg-strike-v001-0f0b](live.json) | CG_STRIKE_RESULT checks=142 failures=0, 82 native 1920×1080 PNGs |
| [Geometry 20261223-181844-cg-strike-v001-439d](geometry.json) | CG_STRIKE_RESULT checks=202 failures=0 |
| [Image pairs 20261223-181419-cg-strike-v001-e266](pairs.json) | CG_STRIKE_RESULT checks=15 failures=0 |
| [Live emitter readback 20261223-182127-cg-strike-v001-ab4b](emitters.json) | CG_STRIKE_RESULT checks=15 failures=0, 8 native 1920×1080 PNGs |

The full live receipt preceded adding the emitter readback to the running check. Its [native image signatures](native.sha256) identify those original 82 exposures. [plates.sha256](plates.sha256) covers the selected deliverables, with full-size original M357, paired effect-off and zero-flash PNGs and 960×540 inspection copies. The archived subset is for integrated review.

The final [live readback](emitters.json) queried the first transform of the actual rendered batches. At 6.440, 7.586, 9.130 and 11.910 the local origin error was 0 mm at engine precision. Each corresponding layer was off 1 ms before its event. [Emitter pass signatures](emitter-pass.sha256) identify the eight confirmatory game frames.

An initial in-scene MultiMesh buffer-size error was removed by allocating the per-scene instance counts once in ready. The headless dummy rasterizer returned identity transforms, so the headless check verifies the computed spawn positions against the displaced mesh and the live route reads the instance buffers. The barrage retains its actual single-precision Vector3 timestamps. A missing host locale emits the existing English fallback warning. Fast code check on the four new scripts completed formatting and lint without diagnostics, while static API discovery remained incomplete because the bundled WebRTC GDExtension exposes no class documentation. The strict compiler and real execution results above are the gates. The isolated AST root was rejected by the native caller, so the two existing scene insertions used worktree-scoped patches. All 73 overlaid creator inputs matched their starting SHA-256 values. No service dispatch, paid asset work, platform acceptance, or independent release is claimed.
