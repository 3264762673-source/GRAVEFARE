# CG-GREET · R01–02 free hand

## Integration

Use `a5a023f0`, `8e3f1342` and `e6dc8257` in order above `552d721f`. The first change moves the free arm and delimits the support check. The second completes the gesture on the original skinned glove and its fittings. The third adds timing, geometry, reset and continuity assertions. This is a local source component. The lead handles the private continuous replacement, review and final adoption.

In `game/greyline/coach/seat_actor.gd`, `begin()` prepares one local pair of skinned surfaces alongside the seated pair. `sample()` applies the original scene time. The existing Ride modifier still computes the moving knee target from the authored contact vertices. Until 3.400 s, the two-link solve follows the shoulder into a bent elbow and rolls the forearm around its long axis while releasing the wrist. At and after 3.400 s, the original seating solve, meshes and skin bindings are in use. Reset releases both local bindings before the ordinary costume reset.

The original right-hand skeleton ended at the wrist. `game/greyline/coach/passenger/free_hand.gd` adds fourteen local child joints to that instance, three per long finger and two for the thumb. Its `JOINTS`, `FAN`, `RELAX` and `PLATES` tables are editable in original bind coordinates. The helper splits the wrist share on 383 glove vertices and reassigns it on 1,316 fitting vertices. The forearm weights, other joints, vertices, triangles and materials are retained. It reuses the original finger shells, rivets and leather. No second arm or detached glove is drawn. Nothing writes to the shared mesh, other characters, ticket hand, camera, light, sound, access, saves, SDK or event clock. No asset service, external transfer or paid operation was used.

## Motion and measurements

The first rehearsal foreshortened the fingers in the tracking lens. The next showed a straight, high palm. I chose a lower, oblique palm with a relaxed bend, already raised during the single descent. In the authored lens, the thumb, finger plates and separate token read independently. A side view showed the elbow carrying the cuff, and the closer views showed the grouped finger shells folding with the underlying glove. Still checks are local technical evidence. The lead retains responsibility for continuous playback, the final resolution and combined sound review.

| Check | Result |
| --- | --- |
| Opening | At 1.700 s the wrist was 1.101890 m above the carriage origin, 13.407 mm above the chest landmark. The knuckle was 604.234 mm from its knee target. The palm faced the lens obliquely. |
| Wrist lead | Wrist-to-forearm rotation fell from 42.480° at 1.700 s to 37.771° at 1.860 s before finger closure. The travel toward support begins at 1.860 s. The upper arm follows its moving socket and the elbow stays between 67.34° and 88.88° during the raised interval. |
| Digit timing | Thumb, index, middle, ring and little roots begin releasing at 1.910, 2.000, 2.090, 2.180 and 2.270 s. Each following joint trails by 33 ms. The last joint settles by 3.056 s. Each pad is compared with its folded position at the same live wrist transform. Half-closure frames were 68, 72, 74, 77 and 80. The fittings reached half-closure at 68, 71, 74, 76 and 79. |
| Actual surfaces | The projection and token clearance checks use 545 right-glove and 1,678 fitting vertices. Minimum separation from the token box was 119.482 mm. The minimum horizontal projection gap was 5.274% of the 16∶9 frame width. The lowest point of the glove reached 65.97% of frame height from the top during R01. Its bottom reached 87.44% only toward knee support. |
| Continuity | Maximum coordinate step across wrist, elbow, five pads and five plates was 25.753 mm per frame. Maximum second difference was 2.945 mm per frame squared. The two palm axes changed by at most 2.984° per frame. Across ±1 ms around 1.700 and 3.400 s, the largest adjacent position step was 0.102 mm. The wrist and knuckle returned monotonically. |
| Support | At exactly 3.400 s the original contact gap was 0.0102 mm. The 399 supported frame centres had a maximum gap of 0.03989 mm against the unchanged 0.5 mm limit. Both seated surfaces and skin bindings were checked. A direct seek from the raised hand to the later hold and a reset during the gesture both passed. |
| Preserved beats | Initial contact at 1.200 s, maximum load at 1.400 s, settled depth 16 mm at 1.700 s. Boot drift stayed under 0.00063 mm. The original token cleared the knee by at least 99.30 mm. The original single nod and timed light checks passed. |

The headless comparison used 501 frame centres at `(frame + 0.5) / 30` on the unchanged branch and again after the correction. In the 36 original fields, only `brace_mm` and `reach` changed before frame 102. At frames 102–500 every original value matched exactly. These are numeric scene measurements. They do not establish identical rendered pixels. All 38 extra clock instants were visited in ascending and descending order with zero maximum difference. Measurements are taken inside `skeleton_updated` before modifier rollback.

## Reproduction

Run from the prepared disposable project with its local overlays. Use the final command only during an exclusive native rendering slot. The isolated stage requires explicit opt-in and inherits the original test fixture’s omission of mission navigation. The game, platform admission and live profile are never started.

```sh
project="$PWD"
check="$project/tests/induction/cg_bench_check.gd"
helper="$project/game/greyline/coach/passenger/free_hand.gd"
bash tools/install_webrtc_native.sh
engine-cli check import --project "$project"
engine-cli code check --project "$project" --file "$helper" --json
engine-cli code lint --project "$project" --file "$helper" --file "$check" --file "$project/game/greyline/coach/seat_actor.gd" --json
engine-cli check scripts --project "$project"
engine-cli check run --project "$project" --script "$check" --label cg-greet-v001 --fps 30 --resolution 1280x720 --headless --timeout 180 -- --language=en opt_in=1
engine-cli check run --project "$project" --script "$check" --label cg-greet-v001 --fps 30 --resolution 1280x720 --timeout 180 -- --language=en opt_in=1 shot_ms=1700,2380,2570
```

- WebRTC 1.2.1 was installed before import. Studio used Godot `4.7.2.stable.editor_host.custom_build` with the existing compatibility renderer. The cold bootstrap logged 12 diagnostics before the strict import returned `status=ok` with zero errors. The subsequent helper import generated `uid://bh2kej4rkb4of` and returned zero errors.
- The helper's scoped offline format and lint checks completed. The offline project build reported `incomplete` because the existing native WebRTC extension has no class API documentation. Scoped lint returned `passed` with nonblocking declaration-order and width warnings in the existing actor script and a length warning for the extended test. The final Studio compile at `20261223-183359-scripts-1067` returned `status=ok scripts=1858 failed=[] errors=[]`.
- Baseline `20261223-181622-cg-greet-v001-01c1` passed the previous 3,744 checks. It held the right knuckle within 0.209 mm of the knee throughout the gesture.
- A temporary negative control held the digits folded with the arm moving. It produced `CG_BENCH_RESULT checks=4448 failures=10` and correctly rejected the fixed fist. The temporary override was removed before the final check.
- Final headless run `20261223-183326-cg-greet-v001-a11d` printed `CG_BENCH_RESULT checks=4615 failures=0`. Its numeric `physical.json` SHA-256 was `e19389f88accaa16de56136f4e20ef6a46e6861c6bc6ad1bebd35e0ccca56094`. The rendered exact-time check used three instants and six angles and printed `CG_BENCH_RESULT checks=27 failures=0`. The separate `shots` option continues to sample frame centres.
- The existing isolation and timing checks covered the local performance only. Hosted admission, exported clients, live skip controls, subtitle overlays, sound and target-device performance were outside this card.

## Source fingerprints

| Relative path | SHA-256 |
| --- | --- |
| `game/greyline/coach/seat_actor.gd` | `d0287fce33e5ee285b23f6712d599733c37607e482728d53905ed7c992838670` |
| `game/greyline/coach/passenger/free_hand.gd` | `13cb717921f08178fdacac31ba4ffff9d6e1f2eb038189f4558d37a1f9f97f8d` |
| `tests/induction/cg_bench_check.gd` | `d1aedf3c2d3affe4f1b8cfbe8395ef6fba0efcbf073a5888df2136a42ba2d794` |
| `assets/models/SeventhHarness/ReachBody.res` | `c88786c1893cb59b3c1bb405f847b4a0e37a8d846a794383a2fc51851bbbddb2` |
| `assets/models/Spanwatch/ReachFittings.res` | `20183c725e8ff3de42e7f1c2ad29024afcfa98cbeea98324a873b68467ef0ff7` |
| `game/seven/director/ride.gd` | `f95f459eefac4af5751a11f7ce0a3068ea3bcdaf3a5af0a0fa0a0990bd0172ab` |
| `game/seven/performance/limb_pose.gd` | `36e2175159d322d841314b3ad2f4cc6932db96d32a09fb61f2c07df1bc1e10a0` |
| `game/greyline/coach/LastSeat.tscn` | `10a7b0f5e3f3774ccd094ba6b1c813eacc9ea930637dc68463752afed8250f90` |
