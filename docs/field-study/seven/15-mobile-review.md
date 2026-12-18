# Spanwatch • Mobile brief review for the 16 December build

The [playable build](06-acceptance.md) contains Belfry and Foundry.
The strongest visual improvements are on the lamp frame at the Belfry
entrance, the shaded fingers around the relay, and the rounded metal
rims on the Foundry controls. **Both sustained frame budgets were
missed on the Mac. Physical phone acceptance is still open.**

## What to inspect first

| Location | Result | Remaining issue |
| --- | --- | --- |
| [Belfry lamp](08-web.md#paired-browser-views) | The bright end of the sampled patch fell from 159.36 to 126.86. The dark end rose from 33.26 to 40.90. | At the left lamp in Foundry the bright end barely changed, from 238.83 to 238.68. These browser samples include other changes in each crop. |
| [Hand and room light](13-sightlines.md#separating-paint-from-room-light) | With matching poses, median finger P10 rose from 25.52 to 31.60 in Belfry and 28.01 to 31.74 in Foundry. The strip behind the pillar stayed shaded. | The brighter end of the glove also rose slightly in most poses. Check the contrast in sunlight on a phone display. |
| [Geometry](09-installed.md#what-changed-in-the-packages) | The same 26 mesh resources grew from 43,104 to 104,076 triangles. New edges catch light on the crates, dials, valve housings and carriage. Nine new resources are counted separately. | Counts include alternate states. The cab operator still appears simpler than Seven. |
| [Story shots](../../../export/Spanwatch-Before-After.html) | Compare 16 pairs of original views, including the darker panels and reflected light. [Ten more pairs](field-review.html) cover moving hands, approaching creatures, the relay and the floor. | More of the subject still falls into deep shadow in the reunion shot. |

The [continuous gameplay film](../../../export/Spanwatch-Gameplay-EN.mp4)
runs 4 min 10.30 s with English audio. Look at the driver near 00:08,
the first contact at 00:23, the hall at 01:56, the call at 02:39 and
the pump floor at 03:12. The fixed 30 fps movie records a scripted
route through the exported Mac game. Use the separate clock runs below
for timing.

## Five impact comparisons

| Scenario | Desktop result | Evidence and open questions |
| --- | --- | --- |
| Miss, one target, six targets | The air sound starts once. Surface feedback requires contact. Six hits produced one wrist check, six local responses and a single vibration request. | [Sound events](14-controls.md#what-a-miss-sounds-like) and [single contacts](12-overlap.md). Physical vibration, speaker clarity and the earliest comfortable follow-up still need hands-on review. |
| Tap, hold, turn, switch and cut | Dragging across another button kept the original action. Lifting stopped fire while the left thumb kept moving. All 18 early follow-ups occurred once. | [First draw](14-controls.md#when-the-new-grip-arrives) and [control recovery](08-web.md#mounted-control-and-recovery-checks). The first blade draw ran slower than the repeat. The [older fixed-distance test](turn-test.md) remains below its threshold on this layout. |
| Cancel, release, bounce and cover | Interrupted previews spent no charge. A valid release survived a midair pause and a switch and scanned once. The core was hidden behind the pillar. | [Pause and focus](14-controls.md#an-interrupted-gesture), [bounce](../../../tests/seven/cinder_overlap.md) and [cover](13-sightlines.md#behind-the-foundry-pillar). Test real OS suspension. |
| Incoming loss during a crowd hit | A directional tip, armour crack and local hit survived overlapping events. With the camera held still, plate and soft targets produced different hand positions. | [Overlap](12-overlap.md), [approaching actors](13-sightlines.md#two-approaching-enemies) and [sound priority](../../../tests/seven/day_audio.md). Ask a player to identify the direction and material without coaching. |
| First and repeated crowds | Both 96-round runs delivered all scripted attack poses. Both exceeded the P95 target. | [Short peaks](09-installed.md#retesting-the-two-delays) and [long runs](10-sustained.md). Device temperatures and capture-free phone timings are open. |

## Six lighting comparisons

| Scenario | Desktop result | Evidence and open questions |
| --- | --- | --- |
| Fast turn to the west window | A 66.31° turn returned to the starting direction within 0.000001 radian. All four reticle arms remained visible across 121 samples. | [Start](sightlines/sight-start.png), [window](sightlines/sight-window.png) and [return](sightlines/sight-return.png). Recheck the steps on a reflective display. |
| Hand passes through the window light | The shader comparison covered 106 poses. The shadow improved and the strongest direct window contribution decreased. | [Glove movement](13-sightlines.md), [material response](05-light.md) and [surface wear](../../../tests/seven/alloy.md). Confirm fine scratches at the player's preferred brightness. |
| Sweep while turning | Each of six contacts used its own world position. The moving miss left no local mark. Turning and overlapping damage preserved the separate wrist poses. | [Local response](14-controls.md#local-light-on-a-moving-character) and [moving sweep](../../../tests/seven/day_sweep.md). The six stationary targets and the moving single contact are separate fixtures. |
| Pulse and armour break behind cover | The core stayed occluded. The added reflection vanished with flashes off. At 600 ms the measured gap between two approaching actors was 98.67% clear in Belfry and 99.69% in Foundry. | [Pillar and legs](13-sightlines.md). Check direction recognition on the small screen. |
| Low relay without glow, vibration or sound | Standby, ready and active used a slit, two vanes and a cap. All three margins exceeded 0.68 on the 0–1 scale. | [Standby](readers/01_standby.png), [ready](readers/03_ready.png), [completed](readers/10_full.png) and [valve recovery](11-readers.md). |
| Crowds, pause and restart | The control, light and checkpoint tests found no persistent halo, surface mark or delayed vibration. Sustained pacing exceeded the target. | [Restart](09-installed.md), [resource retirement](05-light.md#what-the-tests-establish) and [focus simulation](14-controls.md#an-interrupted-gesture). Recheck after genuine app backgrounding. |

## Where the frame budget went

These [96-round measurements per tier](10-sustained.md) used the
native Apple Silicon build on Apple M2, macOS 26.5.2, Godot 4.7.2
Compatibility, 844 × 390, VSync off and Dummy audio. The runs used a
real clock with no video capture. Low requested 0.75 render scale
and no MSAA. Medium requested full scale and 2× MSAA. The internal
texture dimensions were not measured. All intervals below are in ms.

| Tier | Target | Median | P95 | P99 | Slowest | P95 above budget |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Low](pacing-low.tsv) | 33.333 | 33.408 | 35.683 | 37.724 | 47.713 | 2.350 |
| [Medium](pacing-medium.tsv) | 16.667 | 16.646 | 20.473 | 21.035 | 32.554 | 3.806 |

For the first burst, first melee and first pulse, the largest of the
three intervals starting at each cue measured 36.79, 43.80 and 38.73 ms
on Low. Medium measured 19.06, 23.88 and 17.05 ms. The burst and
pulse measurements are separate from the [first accepted switch](14-controls.md)
and the opening transition. In the Low run, 11 of 13 intervals above
45 ms occurred near the six-enemy arrival. This is a useful place to
profile on a phone.

Separate short runs recorded peaks of 111.220 ms on preview and
89.099 ms at simultaneous pulse and armour loss. Both merit follow-up
even though the short repeats did not reproduce the peaks. The
[first paused quality redraw](07-build.md#changing-quality-during-a-mission)
reached 138.695 ms.

## Reproduce and reset

- Start at the [build and launch instructions](06-acceptance.md).
  The [touch layout](14-controls.md#touch-travel-safe-area-and-cancellation)
  supports a reset. The [impact table](04-impact.md#decisions-and-tradeoffs)
  records the original values, experiments and choices.
- The [lighting guide](05-light.md) lists the three presets, materials,
  masks and reversible changes. The [changed paths](changes.tsv),
  [mesh inventory](geometry.tsv) and [delivery checksums](delivery.sha256)
  identify what was inspected. Only one edition is installed.
- Test the [Web build](08-web.md) separately from the native runs.
  The Chromium trials covered simulated cutouts. The English stereo
  sample stayed below full scale. A separate mono conversion exceeded
  full scale on twelve samples. Recheck dialogue over combat through
  an actual phone speaker.
- On hardware repeat the same path with both landscape orientations.
  Start with natural thumb movement, then replay the same traces
  without capture. Repeat with camera response, flashes, vibration
  and audio off. Record device, OS, backend, actual 3D buffer size,
  temperatures and frame percentiles. The [local delivery](06-acceptance.md)
  has no Android or iOS installable and no hosted verification.
