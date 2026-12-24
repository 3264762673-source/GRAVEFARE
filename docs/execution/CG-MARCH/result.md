# CG-MARCH • Jack Ward at South Bank

The internal performance passed local checks on Godot 4.7.2 Compatibility. The lead owns the integrated film, final visual decision and publication. Base `668fd7d8`, identity `02378e33`, implementation `d66e490818a09882acaf635a10d154cb0c1aeac9`. The card and the lead's cut-specific instructions authorize the two local crane paths and a right-shoulder solve toward the original targets. No game input, HUD, sound, save, mission, ending, enemy or world logic changed.

## Compare the shots

| Shot | Before | Measured revision |
|---|---|---|
| P01 sea to line | [M93](before/000093.png) | [Approach](after/M0078.png) and [M93](after/M0093.png). The shoulder, helm and pack enter at lower right. |
| P02 shoulder | [M94](before/000094.png) | [M94](after/M0094.png), [stride](after/M0117.png). The running body pulls ahead of the camera. |
| Identity at 3.90 s | [Front](before/Ward_front.png), [right](before/Ward_right.png), [helmet reference](before/Stage_helmet.png) | [Front](after/Ward_Front.png), [right](after/Ward_Right.png), [helmet](after/Ward_Helmet.png). Both original sevens, closed teal brow and harness remain on the original 24-bone marine. |
| Support and trigger | [Open palm](before/SevenGun_grip.png) | [Support side](after/Ward_Support.png), [trigger side](after/Ward_Trigger.png), [underside](after/Ward_Under.png). |
| Shoulder load | [Old centreline](before/track.csv) | [High angle](after/Ward_Stock.png), [side](after/Ward_Shoulder.png), [front three-quarter](after/Ward_Butt.png). |
| P02 into P03 | [M165](before/000165.png) and [M166](before/000166.png) | [M165](after/M0165.png) and [M166](after/M0166.png). The bore stays on the same screen point through the 61° to 72° cut. |
| P16 recovery | The support hand was missing. | [M1740](after/M1740.png) shows the returning left hand below the rail. |

The original grey views come from CG-GEO `20261223-163604-cg-geo-v001-dd62` at 1920×1080 and the original gameplay angles from the lead's `20261223-163917-ci-looks-71b1` at 1280×720. Revised plates are original 1920×1080 engine draws. The M frames use the real game entry and production lens with the HUD hidden. Ward views use that same posed actor at 3.90 s under diagnostic grey fill after the game frames. The original environment and later integrated lighting may differ. [Source fingerprints](sources.sha256) and [plate fingerprints](plates.sha256) preserve the distinction.

## Findings and corrections

- The local Ward scene inherits the original marine and uses the same `char1` mesh override, Porcelain, helmet, collar, bridge, signed enamel, harness, pack and pennant mounts as ThroughOrders. All original finish files and shared skins remain unchanged. Only this instance omits the two baked open palms and redirects shin influence on the rigid tread to its ankle. Two existing 16-bone gloves fit the original bolter. Only the trigger glove reverses the thumb axis. The separate first-person sleeves stay hidden whenever the full body supplies them.
- Finn's actual second activity window starts at 1.020 s. The helmet turns at 1.020 s and the shoulder drops from 1.280 s. The body retains 0.31 s alternating steps and its original lane. The upper back follows the hip phase with lag. The original pennant rail, shader and cloth use a fixed-length, stride-sampled hanging profile. This removed the flip seen when the carriage solver was driven across nonconsecutive frame samples.
- [M99](after/M0099.png), [M103](after/M0103.png) and [M107](after/M0107.png) keep the same cloth material instance. Firelight energies are 2.880, 4.000 and 0.000. The three pin distances are 1.624, 1.644 and 1.633 m inside the 3.7 m light. The orange lift follows the 3.28 and 3.44 s bursts. No extra light or material transition was added.
- The old lateral offset from the right upper-arm pivot to the bore was 497–621 mm. At M93, M94, M117 and M165 it measured 551, 538, 588 and 608 mm. The new values are 19, 20, 26 and 8 mm. This bone-centre offset is distinct from the direct surface measurement. At **all 166 frame centres** the closest tested right gorget vertex to the heel triangles measures **0.056–0.177 mm** in world units, within the 3 mm budget. The new stock bears on the moving outer plate. It pivots about that contact, with the original shot and kick clocks. This changes the pre-visor world origin and preserves the existing subjects. A baseline probe at `20261223-164526-cg-march-v001-7cae` and matched Orders samples found zero muzzle-position change at the recorded precision for M166–379 and M1680–1791.
- [Contact probes](probes.txt) evaluate weighted glove vertices against the actual gun triangles. In gun coordinates the supporting palm and five digits lie within 0.714 mm, and the right palm, thumb and three lower fingers within 1.198 mm. The right index is 0.0015 mm from the trigger under pressure, 3.961 mm on release. Multiply these local distances by the original 1.32 for the external view. Both wrist errors stay below 0.035 mm in world space. These are sampled pad-to-surface checks, with no claim of continuous whole-hand collision detection or pressure simulation.
- The first contact tests exposed up to 19.36 mm of boot drift from residual shin influence and 54.86 mm of stock separation during the warning. The corrected pass measures 204 right and 195 left tread vertices. Maximum planted centre drift is **0.027 mm**, and maximum sole-height error from the dry SouthSurf plane at −28 mm is **0.330 mm**. The contact windows exclude airborne foot travel. [Full joint results](joints.json) and [track](march.csv) include trigger, position, light, wrist, camera and shoulder measurements. M166 has no third-person body.
- The [separate diagnostic silhouette](camera.json) isolates the animated Ward instance without the gun. At M93 and M94 it fills **25.55% and 29.47%** of the frame, with 73.75% and 71.23% of those pixels inside the lower-right quadrant. These percentages include the pack and helm. The FOV cut remains at 3.120 s. A preliminary path reversed by 0.172 m between M94 and M117. The final camera moves forward 0.518 m there and keeps positive forward speed throughout P02, 0.352–5.424 m/s.
- The old projected muzzle centre changed from (0.452942, 0.525225) to (0.552423, 0.594880). It now changes from (0.552425, 0.594882) to (0.552423, 0.594880). The camera axis changes 1.833° at the original 5.530 s cut. [Clearances](clearance.csv) pair sampled helmet vertices and stock triangles, and project the camera onto helmet triangles through M145–165. The closest camera distance is 76.319 mm at M163, above the 40 mm near plane. The closest sampled helmet vertex to the butt is 99.779 mm. The separate triangle pass uses the same Ward poses captured under `20261223-170932-cg-march-v001-b5b8` and the final lens positions in the track. It excludes intermediate subframes. The external 1.32 rifle fills more of the frame than the original 1.0 first-person rifle. Retaining those sizes and both fields of view leaves a visible width change.
- The original P05 cut, 11.910 s strike, 13.800 s wake and P06–P15 hand track remain intact. The new support hand stays hidden until the breaker hand leaves at 56.930 s. [Reach](reach.json) tests both missed reaches. [Knock](p15.json) produced the same 1,399 samples and header as the archived P15 CSV, SHA-256 `b9624c9b52332d260b48719803e0e7d5a8555024a44766352add33c04d69a47c`. A live skip cleared the rifle and returned the player camera. The film mix, natural P17 end and other cards' final assembled scene remain in the lead's review.

## Reproduce

Run from the isolated card worktree. The commands use the same native preparation, scratch-home launcher and 30 Hz frame centres. The CLI runs muted.

```sh
P="$PWD"
bash tools/install_webrtc_native.sh
engine-cli check import --project "$P"
engine-cli code check --project "$P" --file "$P/game/induction/cg/march/rifle_hands.gd" --file "$P/game/induction/cg/march/running_standard.gd" --file "$P/tests/induction/cg_march_check.gd" --write --json
engine-cli check scripts --project "$P" --timeout 180
engine-cli check run --project "$P" --script "$P/tests/induction/cg_march_check.gd" --label cg-march-v001 --timeout 180 --fps 30 --headless
engine-cli check run --project "$P" --script "$P/tests/induction/cg_march_check.gd" --label cg-march-v001 --timeout 180 --fps 30 --resolution 1920x1080
engine-cli check run --project "$P" --script "$P/tests/induction/cg_reach_check.gd" --label cg-march-v001 --timeout 180 --fps 30 --headless -- quick
engine-cli check run --project "$P" --script "$P/tests/induction/cg_knock_check.gd" --label cg-march-v001 --timeout 180 --fps 30 --headless
```

| Run on 2026-12-23 | Result |
|---|---|
| 164302-import-10e2, 170511-import-9f6a | Both imports returned `ok` |
| Offline batch, three new scripts | Formatting and lint finished. Native WebRTC supplies no class API metadata, so the offline build is incomplete. |
| 171221-scripts-8577 | `ok`, 1,844 scripts, zero errors |
| 171248-cg-march-v001-b357 | `CG_MARCH_RESULT checks=553 failures=0` |
| 171109-cg-march-v001-4e7c | `CG_MARCH_RESULT checks=54 failures=0` |
| 171256-cg-march-v001-1e85 | `CG_REACH_RESULT checks=5 failures=0` |
| 171302-cg-march-v001-5c4d | `CG_KNOCK_RESULT checks=706 failures=0` |

Earlier diagnostic attempts hit a reserved identifier and an unavailable triangle helper. Renaming the local and implementing a point-to-triangle projection fixed both. A later test exposed the shoulder gap and boot slip described above. Rechecking the moving plate fixed the contact and required a final small camera adjustment. All listed final runs completed without engine errors. The production uses existing project assets. No external generation, paid operation, save or publication occurred.
