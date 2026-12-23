# CG-KNOCK · P15 · two replies

**Motion review passed on the local South Bank rig.** The first-person camera sees the left index touch the cover twice, at 53.680 and 54.690 seconds. The second impact settles onto the forearm. The planted arm carries the start of the rise into P16. The measured hand and the two water bursts share the Orders clock. The audio and the visor keep their own existing tracks.

This review covers the internal game component through `545f4ffb6c4ef753ad423ee995b6186609e7a31e` on top of `74798717`, based on `fa89fdee`. It uses the supplied P15 brief, the P14 and P16 transitions, the acceptance guide and the project’s original rig. The lead owns final film approval, sound review and integrated playback.

## Review frames

All retained images are original 1920×1080 Compatibility draws. Numbers below refer to local 30 fps frame centres in the half-open window [51.100, 56.000). Add 1533 for the source frame. Exact event times are sampled separately.

| Moment | Local frame | Finger gap | Arm gap | Evidence |
|---|---:|---:|---:|---|
| The hovering hand enters from the left | 0 | 47.108 mm | 73.947 mm | [Measured samples](contacts.csv) |
| First downswing | 76 | 42.379 mm | 46.066 mm | [Side](Side_076.png) |
| First tap at master frame 1610 | 77 | 0.000 mm | 25.575 mm | [POV](pov_077.png) · [Side](Side_077.png) |
| Lift between taps | 99 | 76.344 mm | 61.959 mm | [Side](Side_099.png) |
| Second downswing | 107 | 7.995 mm | 29.906 mm | [Side](Side_107.png) |
| Second tap at master frame 1641 | 108 | 0.0000075 mm | 25.575 mm | [POV](pov_108.png) · [Side](Side_108.png) · [Front](Front_108.png) |
| Silent visor echo at 54.740 s | 109 | 0.0000075 mm | 25.575 mm | [Exact times and checks](result.json) |
| Forearm takes the load | 136 | 8.844 mm | 0.000 mm | [Front](Front_136.png) |
| Finger clear as the eye begins to lift | 146 | 11.219 mm | 0.000 mm | [Side](Side_146.png) |

I checked all three views at both contacts and two frames to either side, as well as the hover, lift, transfer and exit. The first study left the thumb across the impact and the inspection cameras drew flat silhouettes. The second test moved the thumb up along the side of the index, lit the inspection views with a dedicated three-light shader and used a level plate edge. In the final test I could see the dark lower edge of the fingertip, the gap just before each hit, the closing shadow and the subsequent spray. The wrist remained connected as the arm rolled onto its lower rim. The check cameras isolate the first-person assembly, including its capped rear end. The player camera crops the rear end. Palm orientation is a visual check against both fixed views. No mirrored pose, retarget, rest-scale change during motion or substitute body was used.

## Geometry, timing and feedback

- The editable scene is `game/induction/cg/KnockStudy.tscn` under `Orders/RailDrama/Defence`. Its root is the upper surface of the breaker cover at (−0.092, 0.338, 0.794) metres in Defence space. The load-bearing face is 590 × 398 mm, 23 mm thick. Its casing reaches the ground. The original 16-bone HandRig keeps its centimetre-to-metre scale of 0.01. Both the glove and the rigid bracer share the moving wrist socket.
- `knock_study.gd` poses the finger joints from absolute time. The calibrated Index3 pad vertex 1432 meets the two local marks (62, −21) and (71, −13) mm in XZ. The first downward stroke starts at 53.586 s, following the reported voice tail at 53.583 s. The first release begins at 53.739 s. The second tap holds as the bracer rolls onto vertex 656 at 55.377 s. The finger unloads from 55.405 to 55.751 s. The planted rim stays at (−192.947, 156.103) mm in XZ through 56.335 s.
- **Contact evidence is measured.** `contact_snapshot()` independently skins 4,485 glove vertices with the original bind poses and weights, transforms all 1,740 bracer vertices and the cuff, then reports the minima in plate space. It runs only on request. At both hits the lowest point lies inside the actual face. The probe also checks low vertices against the raised hardware’s bounding boxes. The 1,399 samples cover 240 Hz from 50.8333 through 56.6000 s plus 14 exact samples. A millisecond before each impact the gaps were 1.672 and 1.225 mm. The minimum for any other part of the glove was 10.355 mm. The worst signed clearance was −0.000030 mm, within floating-point precision. Maximum measured movement during the finger and arm holds was 0.01162 and 0.00071 mm respectively. These figures are sampled geometric measurements. They do not estimate forces or continuous collision between samples.
- `FrontLine.sample` drives the study. `Orders._front_frame` retains the 66° field of view throughout the window. The 0.37° pitch response scales with camera strength, starts after contact and ends 206 ms later. The normalized film contacts were (0.472, 0.700) and (0.481, 0.705). All 147 centres and eight extra frames on each side kept the same camera owner. The maximum step across those samples was 15.17 mm and 0.498°. The two orthographic cameras remain inactive in gameplay.
- Each impact launches a single seekable spray from the contact mark under 9.81 m/s² gravity. At 54.740 s the previous droplets were still airborne. The test counted two bursts, with six high-quality and three low-quality instances at that time. `water_drops` and `contact_shadows` bypass independently. `penumbra.gdshader` fades both shadows with clearance. `salt.gdshader` attaches weathering to the existing glove and cuff. `bench.gdshader` provides neutral inspection lighting only in `review_mode(true, false)`. Restore normal presentation with `review_mode(false, true)`.
- The skip test cleared the active spray, stopped the study, cleared the visor and returned the player camera and control. Replaying at low quality reproduced the same contact. The study hides on exit, and completing the original track restored the player camera. Repeated reset is safe. There are no new audio nodes, timers, physics bodies, input paths or save writes.
- The existing `Rail/Knock` reply starts at 51.100 s. The separate child cue starts at 51.210 s under the lead’s timing correction. The visor receives the unchanged knockback time and fades in its existing response after 54.740 s. These checks use muted, seekable captures. They establish the visual timing and absence of a third strike in this component. CG-SOUND and the lead own waveform, audible synchronization and full master review.

## Inputs and reproduction

The [SHA-256 list](review.sha256) covers source, original appearance and timing references, the effect dependencies, the test, the result files and selected captures. The reused 512² iron albedo, normal and wet mask retain mipmapped S3TC imports of 174,828, 349,604 and 174,828 bytes. The original OBJ retains tangent, LOD and shadow mesh generation and imports to 151,455 bytes. No new GLB, texture, external service, paid request, publication or asset adoption transaction was involved.

Run the following from the project root. The recorded worktree was `/Users/kl/Documents/类似doom/tmp/wt/CG-KNOCK`. Use the integrated checkout path when repeating the tests there.

```sh
project="$(pwd)"
bash tools/install_webrtc_native.sh
engine-cli check import --project "$project"
engine-cli code check --project "$project" --file game/induction/cg/knock_study.gd --file tests/induction/cg_knock_check.gd --write --json
engine-cli check scripts --project "$project"
engine-cli check run --project "$project" --script "$project/tests/induction/cg_knock_check.gd" --label cg-knock-v001 --headless
engine-cli check run --project "$project" --script "$project/tests/induction/cg_knock_check.gd" --label cg-knock-v001 --resolution 1920x1080
shasum -a 256 -c docs/execution/CG-KNOCK/review.sha256
```

- Godot 4.7.2 Studio, engine-cli 0.1.38, GameWave 1.5.12, Apple M2, OpenGL 4.1 Metal Compatibility. Formal cold import passed in `20261223-144954-import-cf1d`. A preliminary dummy renderer reported an incompatible MultiMesh buffer size. Allocating the six slots on readiness resolved it.
- Rendered drafts `20261223-145952-cg-knock-v001-1ae0` and `20261223-150408-cg-knock-v001-d008` each printed `CG_KNOCK_RESULT checks=37 failures=0`. The numerical run `20261223-150710-cg-knock-v001-5b78` printed `CG_KNOCK_RESULT checks=19 failures=0` before the additional pre-impact assertions.
- Final rendered run `20261223-150748-cg-knock-v001-850e` produced 51 screenshots, [contacts.csv](contacts.csv), [result.json](result.json) and `CG_KNOCK_RESULT checks=1467 failures=0`. Status was `passed`, with zero engine errors. The isolated launch warned of an empty host language.
- The final headless replay `20261223-151224-cg-knock-v001-da70` printed `CG_KNOCK_RESULT checks=706 failures=0`. Its 1,399-row measurement table was byte-identical to the one produced during real rendering. All 42 entries in the digest list verified.
- Offline code check completed formatting and linting with nonblocking style warnings. The API build reported `incomplete` because the bundled WebRTC extension has no class API description. Whole-branch script compilation in `20261223-151027-scripts-ae09` examined 1,822 scripts and failed in two inherited tests only. `tests/induction/field_echo_route.gd` lines 89 and 100 and `tests/seven/pressure_drive.gd` line 214 reference missing `_first_cut()` or `_core_cut()` methods in the branch's foundry fixture. The lead owns those separate main-checkout changes. No inherited tests were edited here.
- Re-run the script on the integrated project to regenerate any omitted frame in its isolated check output. The checked-in captures are review evidence only. The runtime has no path dependency on this directory. The game-wide compile gate, continuous master, mix and final adoption remain with the lead.
