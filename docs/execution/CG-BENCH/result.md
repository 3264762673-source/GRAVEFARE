# CG-BENCH · Internal motion and contact check

## Scope and recovery

Local validation passed. The actor and the cushion are committed on `cg1223-bench` as `10b12e90` and `97a7e399` above `ed25e3ab`. The affected runtime files are `game/greyline/coach/seat_actor.gd`, `last_seat.gd` and `carriage.gdshader`. The only additional files are this record and `tests/induction/cg_bench_check.gd` with its engine-generated UID. Resume with the commands below. The next integration step is the coordinator’s private continuous 501-frame render, inspection and sound sync on the combined branch.

This card covers the existing passenger performance in R01 and R04. It adds no art, dialogue, music, mission, entitlement, SDK calls, save access or exports. It uses the isolated stage from `tests/induction/cg_reel.gd`. As in that fixture, the inactive field-navigation script requiring a mission is detached before tree entry. No platform profile or purchase path is used. The authored camera, gaze, lights, window, fare mesh and art, story, fade clock and caption track remain the originals.

## Implementation and findings

The old bag pressure had already returned to zero when this event started. A diagnostic run loaded the original `ed25e3ab` actor into the isolated set and measured the same 501 frame centres. The skin crossed the unweighted cushion on frame 28 (0.950 s), reached 97.256 mm penetration on frame 99 and ended 82.110 mm below the plane. A planted boot sample moved 37.686 mm horizontally. The lowest heel fell 48.887 mm below the floorboard. A temporary grip survey also found fingers crossing the old ticket plane. That baseline run measured defects and disabled the new acceptance assertions.

The new take retains the authored `idle_look`, `Acting`, `Ride`, skeleton, materials, story and camera. The final solve runs inside the existing Ride modifier pass. It measures the loaded rear seam with its four actual skin influences, bends both legs with the shared two-link solver, keeps both toes at rest and follows the knee with a second hand target. The source tread blended up to 43% shin motion. The stage now shifts only that influence to the ankle below the cuff on an instance-local copy made once on first use. The original mesh, indices, bone assignments and materials are preserved. Reset restores the original actor and hand resources.

I chose a 1.200 s landing, a 23 mm load and a single 7 mm return for this 1.700 s action. `load_cushion(depth)` takes metres on the local Seat0 padding material. The shader affects the forward leather panel of the occupied place, leaves the neighbouring place, backrest and frame rigid, and adds a contact shadow. Other views and reset clear the passenger depth. The existing bag animation keeps control of its own separate pressure. The two original support feet remain at their authored height, 1 mm above the floorboard surface, with 12 mesh samples at the base on each side. There is no new brace or insert.

The hand correction keeps the existing lowering interval and the original ticket. Two finger pads hold the rim in palm space and the forearm carries most of the roll. The camera does not drive the hand. The first physical rehearsal showed the lower ticket corner leaving frame near the listening beat. The revised forearm roll and the opposite knuckle target correct the framing and the old knee-height mismatch. No new gesture or second nod was introduced.

## Measurements

The script measures `Skeleton3D.skeleton_updated` before modifier rollback. All 501 samples use `(frame + 0.5) / 30`. It also queries 27 separate clock instants, repeats seven in descending order and restarts after checking the four other carriage views. The maximum difference across the repeated queries was zero. The original and revised samples matched in camera height, FOV, cabin sun, key colour channel and the authored gaze, chest and shoulder offsets.

| Check | Measured result |
| --- | --- |
| Seated contact | The plane is triangle 3490 on the original bench, with a crown at 466.5 mm. The 241-vertex seam region was clear by at least 3.839 mm before loading. The measured contact vertex 4313 stayed on the loaded triangle within 0.001 mm of its displaced plane. |
| Exact contact | At 1.199 s the gap was 0.230 mm. At 1.200 s the seam touched at local x 0.386839 m and z 0.508420 m with zero depression. At 1.201 s depression reached 0.229 mm. First loaded frame 36. Place the spring sound after sample 57,600 at 48 kHz. The coordinator and sound owner received this cue. |
| Recovery | Maximum compression at 1.400 s. The 16 mm settled depth held from 1.700 s through 16.700 s. The helmet low was frame 41, deepest sampled pad frame 42 and the 112-vertex outlet group low frame 43. No further pad oscillation. |
| Knees and hips | Knee angles moved from 127.86° and 146.90° to 95.61° and 110.97° by first contact. Hips descended 194.53 mm by maximum load. |
| Boots | 301 weighted tread vertices. Maximum horizontal displacement 0.00063 mm. Lowest heel −0.237 mm and highest minimum heel 0.557 mm relative to the −1 mm deck. Highest minimum forefoot 1.009 mm. |
| Hands and ticket | 4,485 glove vertices and 788 ticket vertices. Signed thumb and index gaps at the curled rim were 0.420 and 0.509 mm. Remaining palm and fingers had at least 18.19 mm separating-plane clearance. The ticket box cleared sampled knee armour by at least 99.3 mm. Other knuckle distance from the selected right knee triangle stayed below 0.209 mm. Maximum arm reach was 92.35% of segment span. |
| Framing | Camera descent 220 mm. Maximum lower ticket coordinate was 77.29% of frame height in R01 and 89.48% in R04. Across the entire take the extreme was 96.49% on frame 128. |
| Reply and look | Listen 4.70–6.95 s. Exactly one nod 8.88–9.92 s. Lowest sampled pitch on frame 277. The measured head-to-front vector held 24.418° and 24.415° at 9.24 and 9.38 s. Shoulder release from 9.57 s. Light follows the answer. Head leads at 11.58 s, torso follows at 12.03 s, reaching their marks at 13.73 and 14.40 s. The original shutter opens by 0.52 s and closes over 15.30–16.70 s. |

These are sampled skin and mesh measurements. The CPU test evaluates the shader displacement on the loaded triangle and the ticket bend at its rim. It checks the other fingers using a plane fitted in ticket space and measures knee clearance on selected vertices. It does not certify every triangle pair or simulate seat springs. The side rehearsal is a diagnostic angle that can see outside the carriage shell. The rendered observations cover the original boot profile, knee flex, contact, wrist descent, ticket silhouette and nod at selected phases. Actual subtitle overlap, sound mix, complete 501-frame visual review and platform admission remain outside this isolated check.

## Reproduction and private evidence

Run at the root of the prepared checkout with the local Studio CLI. Use the rendered invocation only during an exclusive GPU slot. The check writes a private `physical.json` for numeric mode or original frames for the selected diagnostic angles. There is no public review card or spoiler image in this delivery.

```sh
bash tools/install_webrtc_native.sh
engine-cli check import --project "$PWD"
engine-cli code check --project "$PWD" --file tests/induction/cg_bench_check.gd --write --json
engine-cli check scripts --project "$PWD"
engine-cli check run --project "$PWD" --script "$PWD/tests/induction/cg_bench_check.gd" --label cg-bench-v001 --fps 30 --resolution 1280x720 --headless --timeout 150 -- --language=en opt_in=1
engine-cli check run --project "$PWD" --script "$PWD/tests/induction/cg_bench_check.gd" --label cg-bench-v001 --fps 30 --resolution 1280x720 --timeout 150 -- --language=en opt_in=1 shots=0,16,35,36,42,43,51,79,92,102,128,141,210,266,277,281,298,360,431,500
```

Godot 4.7.2.stable.editor_host.custom_build ran with GameWave World 1.5.12. Rendered samples used OpenGL 4.1 Metal Compatibility on Apple M2. The local validation selection was `2569118c1e2e4520a423da3d972bc090`. The new test UID is `uid://d3o247tvy7hd8`.

| Run | Outcome |
| --- | --- |
| `20261223-171859-import-528d` and `20261223-174958-import-dc39` | Both strict imports returned `status=ok errors=[]`. The initial cold bootstrap separately reported 12 diagnostics from missing generated font data and the dependent UI theme. Those were absent in both strict passes. |
| Code check | Formatting and lint completed for the new script. The API stage returned `incomplete` because bundled WebRTC has no class API metadata. |
| `20261223-175019-scripts-e675` | `status=ok scripts=1843 failed=[] errors=[]` |
| `20261223-174815-cg-bench-v001-31f3` | Original actor survey on the same camera. 501 samples. Raw numerical SHA-256 `c375688530e589f2c7fd063d97e04df175905bc952e57282a6e0c921b464dbec`. |
| `20261223-175036-cg-bench-v001-23a3` | `CG_BENCH_RESULT checks=3744 failures=0`. 501 exact frame centres, independent instants, branch and reset checks. Raw numerical SHA-256 `a56a539cfa8b471050c287785387752de286012c65d5baf43b6af59009e29198`. |
| `20261223-174007-cg-bench-v001-8fdd` | Initial diagnostic `CG_BENCH_RESULT checks=90 failures=0` for 17 frames in four views. The visual finding on the ticket prompted the wrist correction. |
| `20261223-174617-cg-bench-v001-cb14` | Revised `CG_BENCH_RESULT checks=105 failures=0`, 20 selected frames in front, side, near and original views. SHA-256 over each sorted filename followed by its binary SHA-256 digest was `588523bda04229b5b2e6ba8fb80c0c85d0d930b3dedbe615fd4feb05b50d18fc`. |

The owner of the integrated review will render the complete take. All files needed for compilation and resampling are in the project. Disposable probe outputs and private stills are excluded from Git and release dependencies.

## Runtime sources and new test

Paths use the prepared project root. Existing scene dependencies remain at their original paths and revision. The following SHA-256 values cover the direct inputs to this fit, the changed files and the sampling fixture.

```text
06ca5a641ac9e85e81e44c58f6df651d541f06aff653958b74308ede8a31a1a2  game/greyline/coach/seat_actor.gd
73f5b71f30fca2da879a7c9a0290983eea83f75adeae9248c5bb2f3d5b22c284  game/greyline/coach/last_seat.gd
fdc9560744ad21efc60526e80c75c9a2b1d2aeaa145fe257a1515697de132a0e  game/greyline/coach/carriage.gdshader
10a7b0f5e3f3774ccd094ba6b1c813eacc9ea930637dc68463752afed8250f90  game/greyline/coach/LastSeat.tscn
5ed4c949692d98b17b468b8e6a490be31e81f410ef5e95d1db94924402b8b97f  game/greyline/coach/Bench.res
cda0c7bcb53070c1afd02a9b8d612d5f2da0ac358b4c06d7379cd972499c3bac  game/greyline/coach/Saloon.res
68dd798e67654c02384becee650269f26d1fd66c059419f26b4b267fc13d8177  game/greyline/coach/Ticket.res
c7138c3331a903e8dce7759027c5386371f86af0d93b5b005dda691e2ed2a7b8  game/greyline/through/ThroughOrders.tscn
dc69814ef69c45c1f5613d0bda97370f2887229a1eee45db565ec5db8885fe0c  game/greyline/through/mail_run.gd
e0e4bcbe3ad245e374695bfa63de8c179bab456f140aea73f686da5f384d7430  game/induction/orders.gd
17b1154e76cb03c93c6514e91944b036e22cd1d3163f7123db6f532d6dc96b04  game/induction/acting.gd
f95f459eefac4af5751a11f7ce0a3068ea3bcdaf3a5af0a0fa0a0990bd0172ab  game/seven/director/ride.gd
36e2175159d322d841314b3ad2f4cc6932db96d32a09fb61f2c07df1bc1e10a0  game/seven/performance/limb_pose.gd
995897a61e1c7b09176c85e3800471a9666afc29361b301f4bdd1d20510782c5  game/seven/harness/HandAct.tscn
019fb6626c472cd73c69eb822df7476f1f1dc5852d0d82cff9cca1f944fa3bb5  game/seven/harness/HandRig.tscn
aeed336f3db601b10022c343fc7ee2b72fa9344646e1de89e423237c3d679184  game/seven/harness/hand_act.gd
a306060ea4df3c541ee8dfa9fce0aadb26f9de8a6bebed4a712ef6c79eb80077  assets/models/V2-MARINE/V2-MARINE.tscn
06d6ed53bce5a3f28c712fdd10cd883a58b580d35c1e6f421f5c889eb2a9f37d  assets/models/V2-MARINE-HD/V2-MARINE-HD--33a2ae8d/V2-MARINE-HD--33a2ae8d.glb
41ec58d67c1e0b93d1632ff036655d66dae0ecdd817cf05516835d036a21ecb7  assets/models/V2-MARINE-HD/v2_marine_anims.tres
c88786c1893cb59b3c1bb405f847b4a0e37a8d846a794383a2fc51851bbbddb2  assets/models/SeventhHarness/ReachBody.res
20183c725e8ff3de42e7f1c2ad29024afcfa98cbeea98324a873b68467ef0ff7  assets/models/Spanwatch/ReachFittings.res
4ba5b0a3f634460d17a1b61709f78208152867c6361861f5df3f4d1905d41909  assets/models/Spanwatch/Glove.res
4858ebd080e1cda53cce04208c3371ac3ac2467a431a6f6d53903fe2b6ebe25a  tests/induction/cg_reel.gd
4e62b16a1627a2cd00087b843236d7f8de638a190ca177a4dba5ba6fc16bd6db  tests/induction/cg_bench_check.gd
```
