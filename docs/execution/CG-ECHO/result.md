# CG-ECHO · E11 · two taps on the moving rail

**Independent hand previsualization ready for direction review.** The same left hand from P15 touches twice. On the second touch the fingers uncurl, the heel comes down and the forearm absorbs the pull of the departing carriage. The original track ties move behind the hand. [First touch](beauty_002.png) · [Second touch](beauty_033.png) · [Settled palm](beauty_056.png)

The live game keeps the weapon, input and camera with the player. The only addition on the real carriage is the rear rail fitting with a shallow ripple and up to three water beads per impact, followed by a steady warmer reflection. Its visibility depends on the player's aim. The close-up exists only in the separate `RailStudy.tscn` and its check. The images here are local 960×540 technical samples for a 57-frame, 30 fps window. Licensed gameplay footage, the native-size film, audible synchronization, director approval and release review remain outside this check.

## Departure and continuity

- E10 retains its first boarding message. The original live hold is 2.35 s. A cancelled hold produces no reply or rail reaction. In `game/greyline/dawn/field_dawn.gd`, the existing guarded `_depart()` owns the 1.9 s `field.taps` message, starts the cart and calls `SeatRail.depart()` once. Its code, checks, timing and the E12 rider condition remain unchanged. The live rail clock follows the radio's time-scale compensation and pause behavior. It stops at 1.900 s. Restoring the rail clears both the clock and its active water.
- `Rail/Knock` retains `audio/field_takes/reply.wav` with the existing 2.50 s source offset. The brief's 10 ms waveform windows place the peaks 80 and 1,090 ms into the reply. The separation is 1.010 s as in P15. There is no new voice or sound cue. At the end the rider is still on the moving cart. The study adds no E12 message.
- The real [boarding fixture](boarding.json) runs in a local debug editor using the existing `dawn_route.gd` traversal and its isolated combat setup. The test walks away during a partial hold, boards again, pauses during the reply, changes aim, restores the existing checkpoint and boards a second time. It stops before completion. File writes are disabled. The only checkpoints observed were `core` and `bridge`. Each 145-tick post-departure observation measured 7.886667 m of cart motion, one `field.taps` transition, the original playing stream, two water bursts, an unchanged camera owner, live aim and a warm endpoint of 1. No account, permission, save or unlock operation is involved. This fixture establishes local behavior only.

## Review frames

Frame numbers start at zero. Frame centres use (frame + 0.5) / 30 seconds. The geometric probe also samples the exact event times and the 1.900 s boundary. The full 240 Hz [motion record](motion.json), [camera projections and local poses](poses.json), [render result](result.json), [effects-off result](clean.json) and [file digests](review.sha256) accompany the selected unmodified draws.

| Action | Frame | Tip gap in mm | Palm gap in mm | Draws |
|---|---:|---:|---:|---|
| Initial downswing | 0 | 25.828 | 49.571 | [Carriage](beauty_000.png) · [Side](side_000.png) |
| First approach | 1 | 16.453 | 43.380 | [Side](side_001.png) |
| First impact | 2 | 0.000 | 32.493 | [Carriage](beauty_002.png) · [Dry](clean_002.png) · [Side](side_002.png) · [Front](front_002.png) |
| Three beads and a small ripple | 4 | 0.000 | 32.493 | [Carriage](beauty_004.png) · [Side 3](side_003.png) · [Side 4](side_004.png) |
| Rebound with slight rearward lag | 18 | 24.003 | 47.977 | [Carriage](beauty_018.png) · [Side](side_018.png) |
| Approach to second touch | 32 | 3.696 | 34.975 | [Carriage](beauty_032.png) · [Side 31](side_031.png) · [Side 32](side_032.png) |
| Second impact | 33 | 0.000 | 32.493 | [Carriage](beauty_033.png) · [Dry](clean_033.png) · [Side](side_033.png) · [Front](front_033.png) · [Clay](clay_033.png) |
| Last droplet clears | 35 | 0.000 | 32.493 | [Carriage](beauty_035.png) · [Side 34](side_034.png) · [Side 35](side_035.png) |
| Weight transfers to the heel | 47 | 0.000 | 10.855 | [Carriage](beauty_047.png) · [Side](side_047.png) |
| Hand rests on the rail | 56 | 0.000 | 0.034 | [Carriage](beauty_056.png) · [Dry](clean_056.png) · [Side](side_056.png) · [Front](front_056.png) |

## Pose, camera and contact checks

1. The shot uses the existing P15 glove, seal, sleeve, paint, wear and 16-bone rig. The original hand remains at a fixed 0.01 scale. The 27 mm initial hover and 32 mm maximum second lift give a lighter response than the P15 rise. The index releases at 0.154 s after the first touch. The second touch continues as the hand opens from 1.180 to 1.743 s. The palm then stays planted. The wrist moves rearward by about 13.3 mm between frames 2 and 18. The sleeve can still rotate slightly as the heel holds.
2. The 222 × 248 mm, 11 mm thick cap sits at cart coordinates (−1.230, 1.7343, 3.003) m, rotated 180° about Y. The lower rim lands on the last 103 × 250 mm rail slot at Y = 1.7175 m. The first version used the previous slot, where an existing high bolt obscured the fingertip. Moving the fitting one pitch toward the tail cleared the sightline while preserving the vehicle geometry. The visible carriage and the study use the same fitting. No collision or standing range changed.
3. `rail_hand.gd` derives the support height from the distal steel surface. Horizontal weighting over the curved tip keeps the wrist smooth as different facets take the load. The inherited independent probe then skins all 4,485 glove positions and transforms all 1,740 sleeve and 138 seal positions. At each exact impact the minimum is Index3 vertex 1768 at local XZ (52.612, 21.794) mm. The camera projection at both impacts is (621.45, 435.38) px in this reduced view. The final support heel lies at (−97.058, −1.992) mm in XZ.
4. Across 457 evenly spaced measurements the most negative signed gap is −0.000030 mm, within floating-point precision. The minimum sleeve or seal clearance is 0.859 mm. Maximum contact displacement from the mark is 2.871 mm. The largest pairwise separation across all contacting facets is 4.370 mm. Final heel height is 0.034 mm and heel drift during the hold is below 0.000022 mm. The probe checks the cap plane and its finite extents at the supports. These are sampled geometric observations. They do not measure forces or prove continuous collision between samples.
5. `RailStudy` uses a cart-mounted 65 mm equivalent camera with a 36 × 20.25 mm gate. Its position in the cart is (−1.495, 2.143, 2.275) m. The original dawn sky, sun, lamp settings, bed, track, deck, afterdeck and yard come from the local project. Only the scenery enters the study tree. Both bogies follow the actual track starting at 7 m. Continuous acceleration of 2.8 m/s² reaches 5.32 m/s and 5.054 m travel by 1.900 s. The original cruise setting is 5.6 m/s. The study samples the smooth trajectory at absolute times. Gameplay still uses the original physics ticks.
6. The inspection views isolate the assembly with the P15 neutral materials. The orthographic cameras show a gap before each impact and a continuous fingertip contact through the transfer. The moving rail and camera have no relative wobble. The effects-off view removes the ripple, droplets and contact shadows. Comparing all 57 centre poses yielded identical tip coordinates with and without these effects. The effects-off run's separate baseline probe still counts two sprays before it turns them off for capture. Lighting warms monotonically. No third pulse occurs.

## Reproduction and recovery

The source branch is `cg1223-echo`, starting at `73f1177e`. Runtime integration is in `2b8b9a0f`. The final mounting location, separate motion study and checks are in `b49b6f73`. Source SHA-256 prefixes match the supplied brief for `FieldDawn.tscn` (4c018e7f7fa0), `field_dawn.gd` (e033fc135bfb), `HandRig.tscn` (019fb6626c47), the original `SeatRail.tscn` (2d7e67300da0) and `reply.wav` (fd49d01a1600). The mounted `SeatRail.tscn` now starts with 68e247aeba3a. The original P15 `KnockStudy.tscn` and `knock_study.gd` remain at 8302d2c0690e and 53ce59433013.

Run from this checkout. Each engine command is independent.

```sh
P="/Users/kl/Documents/类似doom/tmp/wt/CG-ECHO"
bash tools/install_webrtc_native.sh
engine-cli check import --project "$P"
engine-cli check scripts --project "$P"
engine-cli check run --project "$P" --script "$P/tests/seven/cg_rail_check.gd" --label cg-echo-v001 --timeout 220 --headless
engine-cli check run --project "$P" --script "$P/tests/seven/cg_rail_study.gd" --label cg-echo-v001 --fps 30 --resolution 640x360 -- size=960x540 views=beauty,side,front frames=0,1,2,3,4,18,31,32,33,34,35,47,53,56
engine-cli check run --project "$P" --script "$P/tests/seven/cg_rail_study.gd" --label cg-echo-v001 --fps 30 --resolution 640x360 -- size=960x540 views=beauty,clay frames=0,1,2,3,4,18,31,32,33,34,35,47,53,56 impacts=off
```

| Local check | Run under `.godot/checks/` | Observed result |
|---|---|---|
| Native preparation then cold import | `20261223-153626-import-cf30` | ok |
| Final incremental import | `20261223-155353-import-088f` | ok |
| Project scripts | `20261223-155300-scripts-4c7e` | 1,833 scripts, no failures |
| Local boarding and restore | `20261223-155328-cg-echo-v001-e86b` | `CG_RAIL_RESULT checks=1237 failures=0` |
| Three views, 42 images | `20261223-155206-cg-echo-v001-12cc` | `CG_RAIL_STUDY_RESULT checks=327 failures=0` |
| Dry and neutral lens, 28 images | `20261223-155226-cg-echo-v001-5125` | `CG_RAIL_STUDY_RESULT checks=305 failures=0` |

The first rendered run reported two 349,524-byte texture leaks on OpenGL teardown. Extra waiting alone did not fix them. Retaining the source PackedScene for the viewport lifetime fixed both while preserving the original light and vehicle data. The two final rendered checks exited cleanly. Frames 2, 33 and 56 have identical SHA-256 digests before and after this lifetime change. The scoped fast code check completed formatting and lint on the new scripts. Its API stage remains incomplete because the bundled WebRTC extension has no class API description. The engine's script compilation and the explicit runtime markers above supply separate checks.

For a native-size hand review, omit `frames` and use `size=2560x1440 views=beauty`. The offscreen viewport sets the image size independently of the 640×360 host window, with 4× MSAA. Each requested view has a separate `CHECK_OUT` directory for `000000.png` through `000056.png`. The independent study never plays the reply. The lead handles integration, sound, the full 57-frame review and any approved presentation.
