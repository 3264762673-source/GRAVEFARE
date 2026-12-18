# Keeping the route visible during a hit

At 100 ms in the [narrow Foundry turn](day_flank.md#narrow-turn-after-entry), a 28 m destination ticket hid most of the left health arc. The other direction led to a second problem. When the preferred centre crossed the stick's top edge, the ticket jumped 315 canvas units. In Belfry, the 16 m destination was behind the player and flipped from above to below the sight during a short turn.

## Repeat

Use the [isolated launch procedure](day_wake.md#repeat) with [day_way.gd](day_way.gd) and a fresh profile per run. Prepare native WebRTC first. Keep the 844 × 390 starting resolution, English, seed 54 and one rendered client at a time. The observer resizes the live window to 640 × 360 after entry unless given `wide`. It uses a 68-unit horizontal inset on the selected side and 24 below. Start the right thumb 200 units right and 85 down from the centre. With the cutout on the right, use `line=18` because the original point then belongs to Melee. The left thumb and 80-unit turning gesture follow the [two-source check](day_flank.md#setup).

| Run suffix | Extra user arguments | Destination | Incoming arcs |
| --- | --- | --- | --- |
| `_view` | none | visible | visible |
| `_noarc` | `clean` | visible | hidden |
| `_bare` | `bare` | hidden | visible |
| `_plain` | `bare clean` | hidden | hidden |

Run all four exposures on `04f5ddac` under a common prefix, then repeat the first two on the current HUD with a new prefix. A control changes only the visibility of the designated ink. It keeps the event, mission, light, pose, loss, camera, layout and thumb movement. Each log must have a positive `DAY_WAKE_RESULT` count with zero failures and no engine diagnostics. Run the [analysis](day_way.py) using the prefixes, without suffixes.

```sh
.venv/bin/python -B tests/seven/day_way.py tmp/seven/day24/wayMill \
  --candidate tmp/seven/day24/markMill --check
```

The comparison rejects unmatched timelines, arc data, destination kind, projected point, distance, direction and geometry. Only ticket placement may change between revisions. Each mask uses a mean absolute difference of at least 16 RGB levels. Intersection counts shared pixels in the two isolated layers. Loss counts pixels present in the isolated arc that no longer reach threshold with the ticket visible. Antialiasing and background contrast can make the totals differ. `--check` rejects either kind of overlap in the final sample. The [arc check](day_flank.py) also checks sight, action faces and retirement. The coloured count excludes the two diagnostic thumb discs.

Each turn has an independent starting point. Travel is the largest distance between successive sampled centres within a turn, in canvas units. At 640 × 360 the canvas is 1280 × 720. A separate synthetic check rotates a unit direction in 1° increments with the stick resting and held. It tests all 720 anchors for room around the controls, text and sight, and checks the side for a lateral bearing. The synthetic rays include directions a world target behind the camera cannot take. Their steps are a geometry diagnostic, separate from captured turns.

## Comparison design

Join either `way` (original) or `mark` (installed) to the following names. All runs include L and R turns and both orders of the armour break and pulse. First and last refer to the armour break.

| Name | Chapter | Tier | Fixed Hz | User arguments |
| --- | --- | --- | ---: | --- |
| Mill | Foundry | low | 30 | `notch=left` |
| Bell | Belfry | low | 30 | `notch=left` |
| Quay | Foundry | low | 30 | `notch=right line=18` |
| Tower | Belfry | low | 30 | `notch=right line=18` |
| Deck | Foundry | low | 15 | `notch=left` |
| Dark | Foundry | low | 30 | `notch=left quiet` |
| Gate | Belfry | medium | 60 | `wide notch=both` |

The first four original sets use the early observer `tmp/seven/day24/way_probe.gd`. It has the same layer controls and frame records. The committed observer adds a bearing check, clearance checks and two synthetic sweeps. Deck, Dark and Gate already include these in the control. The original 28 launches passed 21,620 checks. A separate right-cutout trial in `wayMillR_view` failed thumb ownership on all four turns at the old starting height. The first version of the extended observer reused a parent's function name with an incompatible signature. Its failed log is in `first_way_parse`. Neither counts as a pass.

The left-side trial compared two placements at the Foundry pillar. Simply lifting a destination above the stick reduced the largest step from 285.53 to 220.49 canvas units over synthetic angles 110° to 220° with the stick resting. Following the top and inner edge in proportion to horizontal travel reduced it to 33.10. The sharp corner remains outside the stick and the same solver still accounts for an active thumb, moving lamp, handoff, prompt and lesson banner.

The right-side trial kept a rear marker in the lower gap when the button cluster left too little room beside the sight. In `shelfBell` travel during the four turns fell from 324.07 to 17.63 units, but the largest one-degree step at the lateral boundary increased to 353.15 units. The installed placement reduces the horizontal excursion and varies the vertical offset with bearing. It uses the existing 145-unit threshold for space beside the buttons. The ticket turns independently of its centre. Projected targets, visible world objects, keyboard layout and gameplay input use their original paths.

## Installed comparison

At 100 ms on `first_R_002.png` in Mill the isolated direction mask had 896 pixels. Previously 242 of them intersected the destination ink and 255 fell below threshold. In the revision both counts were zero. The left health stroke had 256 coloured pixels outside the hands, up from 88. Its measured centroid error fell from 6.82° to 0.34°. The distance stayed at 28.38 m. On that turn the direction vector still changed from (−1.000, −0.009) to (−0.929, 0.370) while the ticket centre stayed at (140, 262).

The 15.54 m destination in Bell now follows the turn below the reticle. Its centre starts near (664, 507). Turning left brings it to (640, 508) as the objective comes directly behind the player. Turning right takes it to (687, 501). In the inspected views the pointer clears the sprint lesson and the upper part of each creature remains visible.

| Run | Draws | Overlap draws | Shared pixels | Lost pixels | Peak travel | Peak left error through 170 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Mill | 40 | 16 → 0 | 2306 → 0 | 2536 → 0 | 314.6 → 0.0 | 6.82° → 1.19° |
| Bell | 40 | 0 | 0 | 0 | 324.07 → 8.96 | 0.79° |
| Quay | 40 | 0 | 0 | 0 | 314.6 → 0.0 | 1.23° |
| Tower | 40 | 0 | 0 | 0 | 324.07 → 8.96 | 0.84° |
| Deck | 24 | 6 → 0 | 758 → 0 | 814 → 0 | 320.2 → 0.0 | 3.43° → 0.34° |
| Dark | 40 | 16 → 0 | 2588 → 0 | 2896 → 0 | 314.66 → 0.0 | 7.76° → 0.99° |
| Gate | 76 | 14 → 0 | 110 → 0 | 70 → 0 | 575.3 → 3.75 | 0.47° |

Across the 300 matched draw times, 52 had overlap in the original and zero did in `34a39a1f`. The 14 revision clients passed 12,146 checks. All seven paired image checks passed with `--check`. The minimum detected ticket area increased from 832 to 1,088 pixels. The narrow gesture turned 25.77° and the wide one 21.83°. The pulse and two hits shared one camera response, limited to 0.60° and absent in Dark. Each turn still cost 100 armour and 23 health.

## Lateral boundary

The right-side buttons still divide the available space. In the one-degree geometry sweep, zero points right and 90° points down. With the stick held in Deck, the peak step in 110°–220° fell from 314.98 to 33.10 units. Over 35°–110° it fell from 346.44 to 26.68. The largest step over the full circle shifted from 76° to 0° and changed from 346.44 to 346.22. In Gate the corresponding sector peaks fell from 348.95 to 44.22 and from 566.23 to 26.68. However, the maximum over the full circle rose from 566.23 at 69° to 601.70 at 0°. The tested turns benefit from the steadier rear marker. A real turn through a right-side target close to eye height still needs a separate check before claiming continuous movement around the whole display.

All measurements use Godot 4.7.2 Compatibility on Apple M2 with synthetic touches and Dummy audio. They provide no physical phone, frame-rate or hosted acceptance result.

## Bridge and held relay

The independent [route test](../induction/field_markers.gd) initially caught a failure outside these combat turns. In `wayMarkerSmall/return.png`, the bridge prompt closed the gap under the reticle. The closest legal centre was (514, 377) on the left, while the arrow pointed right. One of 215 checks failed. The final guard tries the upper gap when projecting the rear ticket onto the available area would send it across the centre. The original solver still applies to both attempts.

Use the same isolated launch function with the route test, fixed 60 Hz, low, `touch=on notch=on`, and both the window size and the user arguments set to 640 × 360. In `wayBridge` all 215 checks passed, with 1,092 anchor samples. Only the return record changed, to (689, 234). Its distance remained 15 m. The pointer and the prompt are both visible in the new view.

[Two held relay walks](day_glove.md#narrow-window-and-interruption) in `wayGloveB` and `wayGloveF` preceded the prompt guard. They passed 156 checks in the narrow window. All 98 active Belfry and 89 active Foundry draws kept the marker clear of the lamp. Both used 30 Hz and `images=off`, with low and quiet in Belfry and medium with the normal flash in Foundry.

After the guard in `2658bf5b`, the same route test at 844 × 390 in `wayBridgeWide` passed 215 checks on another 1,092 anchor samples. The return moved to (840, 234) with a 15 m reading. The visible Bell and Gate replays in `bridgeBell_view` and `bridgeGate_view` passed 2,334 checks. Their 116 sampled PNGs were byte-identical to the corresponding `mark` images. The recorded turns, bearings, distances, pads, held and resting sweeps also matched exactly. The [touch regression](../induction/field_touch.gd) in `wayTouch` passed 90 checks at low, 844 × 390 and 60 fixed Hz.

## Lateral turn with a world target

The [side test](day_side.gd) uses the same staged pressure as the route test. After each reset it starts with the target 0.18 radians in front of or behind the player's right side. The player then traverses that boundary with the normal 80-unit look gesture, in both directions and both event orders. The observer checks the actual camera-space depth on both sides. It also checks the sign of the horizontal component of the world target and its displayed marker.

Use the Gate, Bell and Mill rows above with the side observer. The original controls are `seam` at `4b6a1383` and the revised prefix is `bend`. The three early visible passes use `tmp/seven/day24/side_turn.gd` with the same initial orientation and turn, checking the projected point for a change of side. The later observer also checks the right side on each draw. In addition to overlap, test a maximum centre displacement of one 62-unit ticket radius between samples during this short gesture.

```sh
.venv/bin/python -B tests/seven/day_way.py tmp/seven/day24/seamGate \
  --candidate tmp/seven/day24/bendGate --check --step-limit 62
```

The first visible discrepancy was between `first_L_004.png` and `first_L_005.png` in Gate. The world target passed beside the player, the chevron still pointed right and the 16 m distance stayed the same. The ticket moved from near Pause to underneath the sight. Previously the HUD used a different gap depending on whether the camera could project the destination. It now uses the lower gap for a level rightward bearing on either side of the camera. The upper gap still handles steep upward directions and a blocked lower path. The change applies to offscreen guidance with constrained touch controls.

| Run | Matched draws | Largest live step before → after | Largest 1° step before → after | Minimum ticket pixels before → after |
| --- | ---: | ---: | ---: | ---: |
| Gate | 76 | 601.82 → 0.80 | 601.70 → 252.00 | 1,132 → 1,132 |
| Bell | 40 | 325.11 → 2.47 | 324.23 → 252.00 | 642 → 946 |
| Mill | 40 | 347.09 → 2.47 | 346.22 → 252.00 | 693 → 666 |

The 12 controls and six revised passes completed 19,746 checks. The matched turns showed no overlap in either revision. The loss of 27 detected ticket pixels in Mill was over the moving right arm. The inspected 28 m reading and pointer were intact. Time, hand traces, loss, heading, route data and camera response matched. The largest step of the full synthetic circle moved to the boundary near 315°, where an upward direction becomes predominantly rightward. The two legal gaps remain separate. The figures describe desktop rendering under synthetic input.

After the lateral change `bendSmall` and `bendWide` repeated both mission tests. Both passed 215 checks and 1,092 proposed centres. In each record the only change against the prior guarded version was the bell's horizontal centre by less than 0.002 canvas units. The bridge return still cleared the prompt on the right at both resolutions.
