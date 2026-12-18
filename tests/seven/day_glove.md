# Carrying the relay through the light

Seven's normal hands and the relay cuff followed the room. The skinned fingers holding the lamp still used the character's general finish. In the central stretch of both test walks the navigation badge also sat across the lamp.

## What changed

The [held rig](../../game/seven/impact/HandOff.tscn) now binds its fingers to the same local room receiver as the two wrist parts. The [liner shader](../../game/seven/alloy/liner.gdshader) accepts the glove's existing vertex paint and roughness. Its two smoothest bands describe exposed steel. High-roughness folds have a weaker return. The normal arms keep the texture path and their 0.6 depth scale. The held fingers retain full depth, so the lamp fits inside the grip. The lamp still owns its emissive paint, pulse limit and socket. The cinematic rig and its materials are unchanged.

The [navigation ticket](../../game/greyline/wayfinding/route_tag.gd) reserves the projected corners of the visible held lamp, with eight canvas units of clearance. The usual placement solver still handles the sight, stick, targets and safe areas. On cancellation or release the held lamp disappears and its reservation goes away. The trajectory, gestures and cooldown are unchanged.

The [covered sample](../../game/induction/orders.gd) uses the actual local glove material for one draw on the existing scout quad. It restores that quad's material immediately after draw four. The scout still draws on twelve. The opening retains 16 and 18 covered draws in the respective rooms. The hand itself stays idle.

## Reproduce the walk

Use a prepared desktop project with the script [day_glove.gd](day_glove.gd). Start one rendered process at a time. These are synthetic touches through the live controls, with the encounter controller stopped and the player's invulnerability flag set. The left thumb moves from the real entry around the crate or down the mill ramp. The other thumb holds Relay from before the first step to the end of the crossing and cancels. The two centre lines are x = 30.14 m in Belfry and x = 23.18 m in Foundry. Every draw with an active destination must keep the 116 × 116 canvas-unit badge clear of the lamp's projected bounding box. The fixture records the active direction count, missing anchors and intersections in `guidance`.

Use the [switch procedure](day_switch.md#reproduction) for isolated settings, with a new output directory and HOME for each case. Keep English, encounter seed 54 and the normal 63° lens. Replace its invocation with the following for each capture. Set `CHAPTER` to 1 or 2, `TIER` to the tier saved in that profile and `MODE` to one of the options below. Use `quiet` in every capture of the low comparison. Omit it across a full-flash group.

```bash
HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --windowed --resolution 844x390 \
  --position 50,60 --audio-driver Dummy --disable-vsync --fixed-fps 30 --quit-after 1450 \
  --script res://tests/seven/day_glove.gd -- --language=en --v2-seed=54 \
  width=844 height=390 chapter="$CHAPTER" tier="$TIER" variant="$MODE" hz=30 quiet \
  > "$CHECK_OUT/run.log" 2>&1
```

Require a positive `DAY_GLOVE_RESULT` count, no failures and a clean log. The first draft in `gripB_open` rejected the launch because the engine had consumed the fixed-rate option. It is excluded. The final script checks the elapsed time of the live hand against every expected draw. The optional `images=off` run measures placement and movement alone and has no image reference.

| Mode | Scope |
| --- | --- |
| `open` | Current glove and room |
| `dark` | Close only the aperture on the delivery hand. Keep the physical lamp, ambient return, HUD and world lighting. |
| `mask` | Flat green on the glove for its visible silhouette |
| `stock` | Original finger material, retaining current navigation |
| `stock_dark` | Original fingers with the same hand aperture closed |

[The comparator](day_glove.py) uses the full-resolution display output and checks the position, hand, socket, elapsed time, tier and mode before sampling. It removes the outer pixel of the mask, measures weighted RGB differences on visible fingers and checks the entrance and the far edge of the Belfry crossing. The signal is in eight-bit display values. It is a local image comparison, with no GPU, display or phone latency claim. Use the project's Python environment with NumPy and Pillow.

```bash
.venv/bin/python tests/seven/day_glove.py "$LIT" "$DARK" "$MASK"
.venv/bin/python tests/seven/day_glove.py "$STOCK" "$STOCK_DARK" "$MASK" --stock
```

## Selection and first use

All probe folders below are in `tmp/seven/day24`. These are serial fresh desktop processes on Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility with Dummy audio. Driver caches are shared between processes.

The original harness used the same shader for the lamp and the glove. A separate glove shader made the crossing visible but delayed the first Relay press. That prototype was discarded. The combined version uses the same shader as the other skinned hands. A separate trial of drawing the full mesh under the shutter offered no clear advantage over the existing quad.

| First preview interval, ms | Belfry low 30 Hz cap | Foundry medium 60 Hz cap |
| --- | ---: | ---: |
| Original, `rayClockOldB` and `rayClockOldF` | 35.16 | 18.43 |
| Separate program, `rayClockGloveB` and `rayClockGloveF` | 334.46 | 211.26 |
| First shared trial, `rayClockSharedB` and `rayClockSharedF` | 78.21 | 48.66 |
| Mesh sample, `rayMeshB` and `rayMeshF` | 39.64 | 18.67 |
| Quad sample, `rayQuadB` and `rayQuadF` | 36.14 | 15.19 |
| Integrated sample disabled, `rayOffB` and `rayOffF` | 37.28 | 18.35 |
| Integrated sample enabled, `rayOnB` and `rayOnF` | 32.45 | 17.55 |

The final two rows ran the [cast clock](day_cast.md) with the local observer `ray_time.gd` to disable or observe `prepare_relay_glove` before step four. The earlier unprepared peak did not recur in either control. The fourth covered draw grew by about 133 ms in Belfry and 121 ms in Foundry. The seventh fell by 133 and 134 ms respectively. The first through last covered intervals totalled 6,990 versus 6,991 ms and 7,286 versus 7,221 ms. These single pairs support moving the work away from the seventh draw. They do not establish a repeatable cold-cache speed improvement. With the quad enabled the second press intervals were 36.19 and 19.41 ms.

### Navigation

The scratch observer `ray_ticket.gd` used the [route tag](../../game/greyline/wayfinding/route_tag.gd) and the projected bounds of the live lamp. In `rayBlockB` the distance ticket crossed the bounds in 47 of 51 saved views. In `rayBlockF` all 49 available directions crossed the lamp in 55 saved views. In `rayClearB` and `rayClearF` the same 51 and 49 directions remained visible with zero intersections. Compare `rayBlockB/f064.png` with `rayClearB/f064.png` for placement. The finish also changed between those two pilots. Use the matched groups below to compare lighting.

### Reduced-flash reference

The two groups `gripBell_*` and `gripMill_*` used low quality, 844 × 390, 30 fixed frames per second, zero camera response and zero flash. Each suffix matches the option in the mode table. These walks retain the HUD, doorway lighting and normal room grade. Across the ten clients 1,314 checks passed and 530 images were saved. All 935 draws with active guidance had an anchor clear of the lamp. The warm-up checks found the local finish only on draw four and the original scout material again on draws five and twelve. The largest observed body step was 0.169 m. The original and current material runs reported the same draw call count at every saved position.

| Room and fingers | Images with a response | Peak frame | Visible samples there | Pixels gaining at least 1.95 | P95 gain |
| --- | ---: | --- | ---: | ---: | ---: |
| Belfry, original | 0 / 51 | f000 | 2,288 | 0 | 0.00 |
| Belfry, current | 16 / 51 | f069 | 2,288 | 465 | 6.73 |
| Foundry, original | 0 / 55 | f094 | 2,288 | 0 | 0.72 |
| Foundry, current | 49 / 55 | f127 | 2,293 | 749 | 11.29 |

A response requires at least 25 visible glove pixels gaining 1.95 or more. The peak frame has the largest 95th percentile of pixel gain. It can be an unlit control. The largest count above 238 in any one frame was eight in Belfry and five in Foundry. At least 2,242 visible samples remained per frame. The test reaches the shadow beyond the first pier in Belfry. The Foundry route ends **inside** the light strip, so only the unlit entrance acts as its negative control. The moving light measurement covers the glove, not the distant wall.

The comparator accepted 212 matched comparisons, including both original controls. It rejected a mask from the other room and an open image set in place of the closed receiver. The negative logs are `rayMismatch.log` and `raySame.log`.

### Normal flash and other tiers

The same pilot used default flash on medium in Belfry and high in Foundry. Each tier kept its normal grade and game HUD. The six processes in `gloveMid_*` and `gloveHigh_*` passed 786 checks. All 561 active bearings cleared the held lamp. The matched positions produced 106 comparisons at 30 fixed frames per second.

| Tier and room | Responsive samples | Peak frame | Changed pixels / interior | P95 gain |
| --- | ---: | --- | ---: | ---: |
| Medium Belfry | 17 / 51 | f069 | 454 / 2,256 | 6.60 |
| High Foundry | 49 / 55 | f128 | 733 / 2,318 | 10.45 |

Inspect `gloveMid_open/f069.png` where the hand crosses the runner and `gloveHigh_open/f127.png` where the steam moves behind the lamp. Compare with the same frame in the corresponding `_dark` folder. Neither comparison changes the shutter on the actual window, the background lights or the navigation clearance.

#### Opposite tiers after the objective adjustment

At `885cadcc`, repeat the same open, dark and mask passes with default flash, using high quality for `forgeBell_*` and medium for `forgeMill_*`. Both groups used the same seed, fixed 30 Hz and 844 × 390. The six clients passed 786 scene checks. Each of the 561 draws with active guidance retained its bearing clear of the held lamp. The image comparison passed 106 matched positions.

| Tier and room | Responsive samples | Peak frame | Changed pixels / interior | P95 gain | Maximum count above 238 |
| --- | ---: | --- | ---: | ---: | ---: |
| High Belfry | 17 / 51 | f067 | 452 / 2,240 | 6.58 | 10 |
| Medium Foundry | 49 / 55 | f128 | 733 / 2,318 | 10.45 | 5 |

The shadow controls passed on entry and at the far edge of the Belfry window. The Foundry glove still ended inside the opening. Inspect the matching peak frames with the HUD visible. The badge clears the glass even with steam behind the warm cuff. No change to exposure, the liner or the brightness cap was needed. These desktop walks do not measure handset performance.

### Narrow window and interruption

In `gloveSmallB` and `gloveSmallF` the desktop window and script arguments both used 640 × 360, with `images=off` and the default open material. Low reduced-flash Belfry and medium Foundry at fixed 30 Hz passed 156 checks. All 187 active direction draws had space for the ticket. These tests check geometry and touches without pixel measurements.

The [steel interruption test](day_steel.md#turning-the-display) in `gloveTiltF` at a 30 Hz cap used low Foundry with `rotate interrupt quiet`. The [rim test](day_rim.md) in `gloveTiltB` used low Belfry with `turn break=before` at the same cap. The two tests passed 248 checks. The former interrupts draw seven and performs six gear changes. The latter interrupts the same fourth draw that now also samples the glove, then reaches the gallery break and scan.

At fixed 60 Hz with both rate arguments set to 60, medium Belfry and low reduced-flash Foundry passed a further 260 checks in `gloveTallB` and `gloveTallF`. The same 640 × 360 landscape window kept all 373 active bearings clear.
