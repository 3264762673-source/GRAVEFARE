# A moving cut across the service lane

Two physical floors in Belfry have a thin visible runner. The deck collider is at y = 0, the top of the weave is at 22 mm, and the strike and lamp used to put their reflections 12 and 11 mm above the collider. Both lights disappeared under the cloth. The host still counted one strike accent. Counting effects alone missed this defect.

[GlassHall](../../game/greyline/nave/finishes.gd) keeps the two meshes that already carry its service lane material. It takes the world footprint of the flat light quad and checks for an intersection with the visible fabric. A reflection cutting through the weave sits 4 mm above its top. The [strike](../../effects/seven_strike/rack.gd) keeps its original single ground query and winner. The [lamp](../../game/seven/impact/signal_spill.gd) keeps the original body, four support checks, glass, flight, clock and cancellation. Neither adjustment adds a light, ray, draw or tap. These checks also cover the north runner, a footprint crossing the seam, an adjacent bare panel, the bridge gap and a raised deck. The measurements take place on the south runner.

A footprint crossing the seam uses one horizontal quad at the higher plane. Its edge can sit 14 to 15 mm above the old plane over the neighbouring floor. A fully bare patch retains its original bias. Both real runners are horizontal, axis-aligned and static. A sloped or moving covering would need a separate treatment.

## Repeat

Start in a prepared project with [isolated settings](day_switch.md#reproduction), English speech, seed 54 and a fresh home for each process. Keep the saved tier and requested tier identical. The local runs used Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility and Dummy audio. These are desktop images with simulated touch packets. They do not measure handset latency, frame cost or thermal behaviour.

The [fixture](day_sweep.gd) enters either real chapter, skips the opening, freezes mission progression and disables player damage and camera kick. It walks from the entrance with the left thumb, adds a stationary witness outside the arc and optionally stages a target from the normal enemy factory. It presses and releases the quick Melee button with the other thumb and strafes left through recovery. It checks the combat event, local material selection, return to the prior weapon, one or zero deck responses, and retirement. There is no synthetic hit. The first attack is the rising cut. The optional `reverse` flag makes one empty swing before the walk to get the opposite diagonal.

Set `CHAPTER` to 1 or 2, `MODE` to `miss`, `soft` or `plate`, `HZ` to 15, 30 or 60, and `TIER` to the prepared quality. Replace the switch command with the following. Run clients in sequence.

```bash
HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --windowed --position 50,60 \
  --resolution 844x390 --disable-vsync --audio-driver Dummy --fixed-fps "$HZ" \
  --quit-after 1450 --script res://tests/seven/day_sweep.gd -- --language=en \
  --v2-seed=54 width=844 height=390 chapter="$CHAPTER" mode="$MODE" \
  tier="$TIER" hz="$HZ" > "$CHECK_OUT/run.log" 2>&1
.venv/bin/python tests/seven/day_sweep.py "$CHECK_OUT"
```

Use `quiet` to mute flash or `simple` to disable additional impact detail. Use `pitch=0.67` for the shallower view. Pitch is the vertical drop of the test aim over 4.2 m. The regular test uses 1.31 m so the deck clears the wrist. Use `images=off` only for a state check. Require a positive `DAY_SWEEP_RESULT` with zero failures and a clean log. Image runs also require a positive `DAY_SWEEP_PIXELS` result. The [comparator](day_sweep.py) checks the recorded state against each expected control, the centre, the distance from the projected floor anchor, early light and the untouched side.

## Why the controls share a single frame

Positions matched between independent clients, but the poses did not always match. In an early pilot, disabling the ribbon in a separate process produced apparent differences even before the strip became visible. A second trial waited until the following process callback, by which time the next physics step could have delivered a hit. Both methods were discarded.

Each `fNN` image is the displayed frame. Before the next physics update, the fixture repeats the draw without presenting it, first fully lit, then once per isolated change, then fully restored. Compare only the matching `sNN` images within this bracket. Dynamic particles can differ from the earlier displayed frame. The restored and lit views must agree within one eight-bit step. The prior deck transform is flushed to the renderer before drawing. Merely changing the node position before a forced draw had no effect in the first height trial.

The normal difference threshold is 0.045 in weighted display RGB. The central check uses three of 255, inside a circle with diameter 18 percent of the image height. It measures the additive layers. The moving blade itself can briefly cross the sight. The local chip is allowed to cross. The room comparisons turn off the window on just the hands or one shell. The seal comparison removes just the local overlay from that actor.

## First diagonal at 30 Hz on low

Each entry below is the largest number of changed pixels in a single draw for the indicated layer. The floor column lists all three draws. The two rooms have different lighting and backgrounds. Compare the paired controls inside a room.

| Run | Hand | Shell | Ribbon | Surface | Chip | Floor |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| `swBPlate` | 1,974 | 17,896 | 862 | 2,437 | 105 | 2,256 / 2,580 / 0 |
| `swBSoft` | 1,801 | — | 849 | 0 | 36 | 1,655 / 0 / 0 |
| `swBMiss` | 1,978 | — | 860 | — | — | — |
| `swFPlate` | 658 | 722 | 877 | 2,195 | 26 | 2,165 / 2,536 / 0 |
| `swFSoft` | 574 | — | 876 | 0 | 37 | 1,529 / 0 / 0 |
| `swFMiss` | 577 | — | 780 | — | — | — |

The six processes passed 606 checks and 66 image brackets. All restored brackets were byte-stable. No monitored edge, deck, room or skin layer entered the central circle at the three-step threshold. The contact arrived on draw four, counting the press as draw zero. The strongest ribbon area was on approach. The gain rose from 0.27 to 0.56 only on confirmed contact. The soft actor died on the first hit, so only a point and a shorter, weaker deck response remained. This comparison does not isolate material alone from the difference between a lethal and surviving hit.

The old `swRawB` and new `swBPlate` runs agreed across all 22 motion samples including actor and camera-relative contact positions, swing progress, strip gain, deck visibility and event timing. The old image test failed on missing deck return. Its three masked differences were zero. The prior-height control in the new client reproduced those zeros. The simulated touch path and profile are identical. Evidence is under `tmp/seven/day24/`.

## Resting lamp

Use the [lamp procedure](day_lamp.md#inspection) with `chapter=1 tier=low runner` at 30 Hz. This case moves the starting pose to the right by the entrance, then throws through the usual touch controls. The first diagnostic in `swFloorOld` found the same fault. Its successive paused images differed by up to 11 steps, so it is excluded from quantitative comparison. The accepted test holds one render time and requires byte-identical restored and live images and byte-identical old and hidden images.

In `swLampB` the lit reflection sat at (30.59638, 0.026, 40.55796). The visible area increased from zero to 1,137 pixels. The glass stayed put. Flash reduction, cancellation, clearing the director, the three scans and the return to idle passed. The runner case passed 38 checks. `swLampF` on the normal Foundry landing at 60 Hz medium passed 29. The standalone support fixture `swDeck` passed 32 checks at 30 Hz.

## Follow-up checks

The alternate diagonal on medium at fixed 60 Hz in Belfry passed 224 checks and 22 image brackets in `swBReverse60`. Draw nine received the hit. The six deck samples contained 2,116, 2,021, 1,353, 979, zero and zero bright pixels. The prior placement showed none. The brightening followed the single hit. The Foundry high run `swFReverse60` passed 212 scene checks but **failed the image comparison**. Bracket 18 drifted by up to ten steps over 6,522 pixels, mostly in the upper left. In that bracket the last unmodified draw matched the hand control exactly and the first unmodified draw differed. The cause is unconfirmed. Exclude those high-tier images from paired results.

With flashes disabled, `swBQuiet` and `swFQuiet` passed 102 and 96 checks plus eleven brackets each. Neither showed a lit ribbon or a floor accent. The armoured impact still had five draws with a receiver. Its peak area above threshold was 172 and 87 pixels respectively. The Foundry case used the opposite diagonal, so these values cannot rank the two rooms.

The [pillar control](day_pier.md) in `swPier` passed 162 scene checks and 108 image checks with the actual level, low tier and the 30 Hz cap. The 18 and 35 ms rear views had no exposed pulse pixels. Later debris was identical to the original wall response behind the pillar at every sampled age. The front play view retained 356 and 329 visible pixels. This separate study exercises a relay pulse after armour loss, outside the staged melee case.

The disabled-detail Belfry run `swBSimple` passed 87 checks and eleven brackets. It delivered one hit and restored the prior weapon. It allocated no active contact, illuminated edge or deck response. Room light still reached the hands and armour.

The unobstructed view is essential to the floor result. In `swShallow` at fixed 30 Hz the wrist and the bottom caption still covered the mark. Only 26 pixels reached three steps on the second deck draw and the peak was eight steps. None reached the normal threshold. That case passed 123 checks and eleven brackets because it checks alignment and isolation with the hand in view. It supplies no evidence of a clearly visible deck glint at that angle. The local surface and chip remained visible.

At fixed 15 Hz on low, both armoured cuts began showing the ribbon on the same draw as the hit, with no visible approach. In `swBP15` and `swFP15` the peak ribbon areas were only 46 and 45 pixels. The floor still showed 1,852 and 1,612 pixels in Belfry, and 2,252 and 2,507 in Foundry. These runs passed 144 checks and twelve image brackets. A miss and the reverse cut need a separate low-cadence study before changing the sampling window. The [recycling control](day_strike.md) in `swStrikeB` and `swStrikeF` passed all 40 checks across both chapters. Recycled actors generated no deferred accents or lingering gain.

In Foundry `swFSimple` used the soft target at 30 Hz with extra impact detail disabled. It passed 70 checks and eleven image brackets. There was one hit with no added contact or deck response. The hand still picked up the window.

## Slow frames on both diagonals

The approach used to start at 60.2 ms and the last allowed sample was at 246.4 ms. On this fixed 15 Hz walk the first four real poses were at 50, 117, 183 and 250 ms. The original strip kept only the middle two. The second one already had a hit, so there was no visible wind-up. The miss was often more obvious than a good connection.

[The edge](../../effects/seven_edge/field_edge.gd) can now retain a hidden sample on the issue frame, up to one physics tick before the opening, when a render interval exceeds the opening delay. A long interval can also include a real tip up to half a physics tick past the closing threshold. Every sample keeps its original brightness. The normal 80 ms lifetime, 32 vertices, centre mask, input and contact clock remain in place. At 15 Hz the six draws should show a hidden seed, a weak approach, the strike or miss, follow-through, a fading tail and no remaining strip.

The table gives all six ribbon pixel counts in order. Use low quality and the normal pitch. The first six old captures failed the new temporal check. A plus sign in the old column means no matching old set was taken.

| Room and contact | Prior folder | Prior counts | New folder | New counts |
| --- | --- | --- | --- | --- |
| Belfry, plate | swBP15 | 0 0 46 4 0 0 | arcBP | 0 461 50 1079 37 0 |
| Foundry, plate | swFP15 | 0 0 45 4 0 0 | arcFP | 0 487 47 1058 38 0 |
| Belfry, plate reverse | arcB15Back0 | 0 0 40 0 0 0 | arcBPrev | 0 107 40 856 0 0 |
| Foundry, plate reverse | arcF15Back0 | 0 0 41 0 0 0 | arcFPrev | 0 137 40 897 0 0 |
| Belfry, miss | arcB15Miss0 | 0 0 182 0 0 0 | arcBM | 0 484 184 729 0 0 |
| Foundry, miss reverse | arcF15Miss0 | 0 0 165 0 0 0 | arcFMrev | 0 140 165 259 0 0 |
| Foundry, soft | + | + | arcFSoft | 0 511 58 705 22 0 |
| Belfry, soft reverse | + | + | arcBSoft | 0 107 43 661 10 0 |

The eight new runs passed 744 scene checks and 48 image brackets. All six pairs agreed on hit timing, victim, player travel, remaining time, witness, effect seat and floor position across 72 records. A miss produced neither a contact nor a ground return. The old approach sample on a connected strike retained its low gain. No ribbon or floor light entered the protected circle. These are desktop measurements with simulated touch. The impact draw itself still has a short projected edge. Most of the increased coverage occurs on the next pose.

The high Foundry reverse run was repeated at 60 Hz in `arcF60Repeat`. A separate diagnostic in `arcF60Settle` discarded one unmodified draw before each bracket. Both passed 212 checks and 22 brackets each with zero drift. The reason for the earlier drift remains unknown. Keep the original sampling sequence and tolerance.

The final zero-flash Belfry hit (`arcBQuiet`) and reduced-detail Foundry reverse miss (`arcFSimple`) at 15 Hz passed 121 checks and twelve brackets. Neither drew an edge or a floor highlight. The Belfry hit retained its surface response. The 30 Hz low Belfry run `arcB30` and 60 Hz high reverse Foundry run `arcF60` passed 335 checks and 33 brackets. Their paths, event and placement records matched `swBPlate` and `arcF60Repeat` across 64 samples. The number of lit edge pixels on corresponding draws differed by at most five and two respectively. The draws on which the ribbon appeared or disappeared were unchanged.
