# Transit • native 3D review masters

Internal silent 480p previz, independent of the rejected trial. Direction and checks follow [the approved camera plan](../design.json), [the ten review criteria](../../../handoff/cg-1223/03-acceptance.md) and [the active task](../../CG-TRANSIT.md). The new camera uses existing GRAVEFARE scenes, Ward, his rifle and the game's materials in Godot 4.7.2 Compatibility. No gameplay trigger, package changes, external services, generated images or account access. The director owns package conversions and release decisions.

## Capture plan

Use tests/cinematics/transit for deterministic 30 Hz stage evaluation, tools/cinematics/transit for native camera output, this directory for silent T12, T23, T34 and T45 MP4 review files, traces, checks and selected frames. All three export presets exclude tests, tools and docs. Directly render F0–719 in each film, with cuts at 240 and 480. Lock the lens by F600. Match 60 phase pairs before encoding and examine the F719 to F660 splice independently. Observe all painted, lit and animated markers in the delivery camera. Holding muzzle clearance, wrist contact and sole plants use the original rig in metres.

## Reproduction and measurement

Use a fresh registered iteration identifier and replace T12-c below. The script loader has no dependency on docs. Capture a single chapter at a time. Query Studio for the active preview and agent window preference beforehand. The per-command user directory must be inside CHECK_OUT in the isolated project. These checks used the windowed agent, project Compatibility renderer on Apple M2 and Godot 4.7.2 with a separate 854×480 4× MSAA viewport and a fixed 30 Hz sample clock.

```sh
python3 -B tools/cinematics/transit/capture.py prepare T12-c
take="$PWD/tmp/checks/CG-TRANSIT-1226/engine-T12-c"
engine-cli check scripts --project "$take/project" --timeout 300
python3 -B tools/cinematics/transit/capture.py verify T12-c
engine-cli check run --project "$take/project" --script "$take/project/tests/cinematics/transit/camera.gd" --resolution 640x360 --label transit-t12-c-proof --fps 30 --timeout 595 -- T12 proof 0
engine-cli check run --project "$take/project" --script "$take/project/tests/cinematics/transit/camera.gd" --resolution 640x360 --label transit-t12-c-film --fps 30 --timeout 595 -- T12 film
swiftc -O -swift-version 5 tools/cinematics/transit/shutter.swift -o "$take/shutter"
"$take/shutter" "$take" T12
python3 -B tools/cinematics/transit/capture.py inspect T12-c
```

The optional proof run examines the actor with the field hidden from the review camera. The film pass keeps the authored field. The native writer submits BGRA at explicit CMTime values, then rereads both H.264 files, counting actual pictures, inspecting every compressed sample duration, comparing both sets of PTS, and checking the final interval against the track end. Apple emits four zero-sample edit and drain markers per track. The reader verifies that each has zero bytes, no image and zero duration before ignoring it. Three repeat traversals compare decoded video-range luma at the join. Compression can change corresponding pixels slightly. Exact repeat equality is established on the original sensor RGBA before recording.

The installed game-media-post 0.26.0 probe confirms each reported movie's parameters. Its optional content and contact sheet jobs on T12 were unavailable with this managed build. Missing filters include blackdetect, setpts, select and tile. No system encoder or alternate filter chain was used. Original Godot frames, the native reader and contact measurements provide separate evidence. The fast formatter/linter runs on new GDScript files only. The offline API phase is incomplete because the bundled native WebRTC extension has no class metadata. Godot's script compilation and rendered checks are recorded below.

After checking a new take, use `capture.py archive T12-c` to retain media and traces without replacing different files, copy only the useful Godot proof views and then use `capture.py finish T12-c`. A repeat take for inspection can skip archive. A later addition of a separate shot module does not change earlier trace hashes.

## T12 • low platform to pressure hall

[24 s master](T12.mp4) · [2 s heat cycle](T12_tail.mp4) · [measurements and SHA-256](T12/camera.json) · [camera](T12/lens.csv) · [contacts](T12/walk.csv)

Godot 20261226-023547-scripts-a86c compiled 1,918 scripts. The 20261226-023617-transit-t12-c-proof-e3de support pass checked 10 gait instants and both views. The 20261226-023624-transit-t12-c-film-9777 pass returned 1,484 checks, 720 frames, no errors and no warnings. The first angle clipped the helmet at F46 and included the waterline at the foot. A second view recovered the row of lights but left little space at F198. Moving the path origin 0.30 m forward, easing off the dolly and raising the line of sight during the exit preserved the original step timing. The isolated field's optional minimap was removed before entering the tree to omit a language lookup without a host.

- F0–239 • LastTrain after departure at z 38.5. The [35 mm view](T12/F105.png) follows Ward along +Z. The visor faces the direction of travel and the right hand remains behind the supporting left throughout. The shoulder badges and harness use the original mesh without a flip. The weapon constrains both arms. No free arm swing is expected. The gait has a double support through F1, [right load and left release](T12/side002.png), [left swing](T12/front008.png), then the [next double support](T12/side016.png) before the right foot lifts. The head drops with each weight transfer and the rack follows the spine with 1.15 radians of phase lag. The front and side passes show flexion toward travel, connected elbows and wrists, and original glove orientation. Palm orientation is visual only. Contact distances use the actual deformed sole groups and named glove vertices to the triangle surface. Worst plant height error 0.326 mm, loaded sole drift 0.003 mm, palm gap 0.925 mm, grip gap 1.565 mm, drift below 0.002 mm on each, forward clearance at least 92.728 mm. The trigger finger stays separate. Motion review passes for the filmed walk. No gameplay controller or in-game transition has been tested here.
- F240–479 • 65 mm on PressureHall/Branches. The [seep](T12/F420.png) starts on the surveyed lower lip at (12.5, 2.98956, 7.692). The first test had an opaque blue highlight. The final closed surface refracts the wall and catches the window edge. The bead separates after F427, rounds during its first 128 ms of flight, and accelerates down at 9.81 m/s². No repeated release.
- F480–719 • 40 mm on the [original kiln](T12/F600.png), hot with zero closed valves. Only its private light clock moves after F600. All 60 phase pairs were byte-identical, all 60 adjacent steps differed, and at most 30,588 pixels differed from the phase origin. Maximum raw channel change 42/255. The master had 720 exact intervals, the tail had 60. The master F719→660 mean luma step was 0.1775/255, compared with 0.3078/255 at F659→660. The separately encoded tail's intra-frame restart has a larger 0.9015/255 mean step. The stored tail remains a review source for the lead's playback checks.

## T23 • empty coach to mail vehicle

[24 s master](T23.mp4) · [2 s reflection cycle](T23_tail.mp4) · [measurements and SHA-256](T23/camera.json) · [camera](T23/lens.csv)

The source suite 20261226-025225-scripts-11db compiled 1,920 scripts. Subsequent local sky and camera lock adjustments were tested in the final rendered pass 20261226-025529-transit-t23-a-film-4f0a. It returned 1,484 checks, 720 frames, no errors or warnings. The isolated player and eye use the same settings described above, with `T23 film` and no character proof pass.

- F0–239 • The 50 mm view starts with [both original winged headrests](T23/F000.png) in Seat0. It rises to [Bay0](T23/F239.png), where one descending drop reaches y 1.060 m. The F11 frame-89 dressing retains the glass coordinate system. The bag and Crossing are hidden, mirror updates are disabled and outside reflections are off.
- F240–479 • The 40 mm view uses the original F10 frame-119 viaduct. Adjusting elevation and rightward travel revealed [both offset ends](T23/F479.png) on opposite sides of the lower bar. The camera stops before the last few cinders settle. The left-hand near rail rises to the right, matching [the first view of the mail track](T23/F480.png).
- F480–719 • The 28 mm low view settles on [the separate vehicle](T23/F600.png). Speed was zero at the authored 4 m stop. Both switches remained unthrown. The lamps at (±0.95, 1.658, 62.67766) m were already lit. The first ground shader test had an invalid camera built-in inside a helper, repaired by passing the camera from the fragment. First cycle checks found independent sky movement and then two single-frame edge differences. After freezing the sky, isolating the other live material clocks and ceasing all camera writes after F600, the new continuous take matched 60/60 raw phase pairs with 60 distinct adjacent steps. The entire motion area lies on the wet lane within x 217–456, y 321–479. The peak decoded change from the start of the cycle is 48 luma counts. Master and tail have 720 and 60 exact intervals. The F719→660 mean luma step is 0.0289/255 in the master and 0.7160/255 across the separately encoded tail.

## T34 • the last step and the lift

[24 s master](T34.mp4) · [2 s wire cycle](T34_tail.mp4) · [measurements and SHA-256](T34/camera.json) · [camera](T34/lens.csv)

The isolated suite 20261226-031158-scripts-c90f compiled 1,922 scripts. Frontal and side checks 20261226-031222-transit-t34-a-proof-691a returned 52 checks. The full pass 20261226-031235-transit-t34-a-film-d6b8 returned 1,523 checks and 720 frames with no script or render errors. Both rolls retain the settings and review limits above.

- F0–239 • 55 mm. The [loaded right boot](T34/F000.png) lifts the heel [first](T34/F020.png), then [rolls onto the toe](T34/F025.png) before the [final push](T34/F030.png). The [survey](T34/toe.csv) uses actual skinned vertices 11570 and 17654. Heel height at F15, F16 and F25 was 1.461, 9.700 and 332.705 mm respectively. The toe stayed within 5.471 mm of the ground and 0.400 mm of its pivot through F25, then rose to 69.634 mm at F30. The [front](T34/front008.png) and [side](T34/side023.png) witnesses show the other foot supporting the weight outside the film crop. No visibility cuts on the figure. In the first scout the injected reflection reused an existing shader name. The accepted pass uses a separate pool mask. [The delayed rings](T34/F072.png) are surface-normal and reflection changes on YardPad. A ray through (49,251) hits only its existing wet material. The near glint at (71,462) is Track/Bed/Rails, 1.048 m from the camera.
- F240–479 • 35 mm. [The planted stance](T34/F240.png) on LiftDeck uses the two measured sole centres for soft contact on its original steel. The legs remain braced while the thorax lowers and the rack settles. Across the [launch](T34/push.csv) and [lift](T34/deck.csv), worst flat planted error and drift were 0.329 and 0.012 mm. The support hand was within 0.932 mm of the fore-end with 0.011 mm drift, grip within 1.568 mm with 0.006 mm drift, forward clearance at least 92.720 mm.
- The first two survey rays through the signage hit NightStation/MailTerminal/Returns at 2.936 m and NightStation/MailTerminal/Cage at 17.111 m. The existing structural wall and cage were behind them at 3.177 m and 17.304 m. Only those two decorative mesh instances were excluded with camera layer 20 in this shot. The two detached leaves keep their authored post-break poses. The wall, cage, lift signal, lights and structure remain present. The real west wall [occludes the figure](T34/F298.png). Ruin/SouthExit blocked the middle bulb by 0.931 m, so the camera approaches from below and left. The final ray hits only [the high cell](T34/F479.png) at 1.289 m. The 13-frame standstill F467–479 is intentional.
- F480–719 • 32 mm. [The upper landing](T34/F480.png) remains in the initial descent state with zero travel. The third span of Ruin/Power has 424 copper vertices in the eligible height band, including 64 fixed end vertices. Its [small arc](T34/F615.png) is periodic over 60 frames. Only x 431–801, y 134–199 changed after lock. The maximum raw channel change was 77 and the decoded peak luma change was 34. All 60 corresponding phases matched byte for byte, with 60 distinct adjacent steps. The master and tail have 720 and 60 exact intervals. Across three replays of F719→660 the mean decoded luma step was 0.0282/255. The independent tail wrapped at 0.6745/255.

## Disposable checks

LOWBANK owns each exact directory below, including its isolated home, APFS project copy and native camera buffers. Each invocation runs to a timed exit. Wait for the matching engine check and writer to finish before disposal. Stop a stalled owned process by its session ID. Never stop the creator preview. All work started at main 39422f6c. The shared checks root and output of other jobs are outside the cleanup scope.

- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/engine-T12-a/` • staging, compile and framing. Closed.
- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/engine-T12-b/` • station camera and clamp reflection. Closed.
- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/engine-T12-c/` • first continuous pass and support views. Closed.
- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/engine-T23-a/` • coach and mail vehicle staging and full capture. Closed.
- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/engine-T34-a/` • boot release, lift and upper landing capture. Closed.
