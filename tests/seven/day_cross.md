# Reading a relay scan through armour loss

[The touch check](day_cross.gd) reaches the first fight in each chapter with the mission, enemies and presentation still running. It uses the real movement pad, hold button, release, lamp flight, scan, explosion event and pooled effect. The camera is aimed by the test. A single incoming hit is injected through the player's damage method to place the loss on a precise side of the pulse in the same physics tick. This lets the check exercise ordering independently of enemy attack timing. The test does not inject a scan, damage an enemy, override the clock or change the charge duration.

In Belfry the pilot walks to Gallery Mouth, skips the fire lesson and casts toward the gallery. The check requires live enemies. In Foundry it walks toward the first group below the ramp and maintains left-thumb input until the second thumb lets go. The Foundry check also requires the signal to mark at least one live target.

## Reproduce

Use a fresh home directory and a visible, unobstructed window for every client. Start with the [switch setup](day_switch.md#reproduction). Replace the script with `res://tests/seven/day_cross.gd`. Keep the profile quality and the tier argument identical. Use the real clock with a cap and run one client at a time. Use English, encounter seed 54, 844 × 390 and Dummy audio. Check the log for `DAY_CROSS_RESULT`, positive checks and zero failures. Any missed draw invalidates the sample.

| Client | Clock | User arguments after the seed and language |
| --- | ---: | --- |
| Foundry | 30 | `width=844 height=390 chapter=2 tier=low break=before` |
| Belfry | 60 | `width=844 height=390 chapter=1 tier=medium break=after` |

Use `break=before` for loss inside the scan callback before the explosion. Use `break=after` for the opposite order, immediately after the normal effect listener receives the explosion. Use `break=alone` to omit the hit entirely. Append `quiet` for disabled flash and camera response. Check `data.trace` and the single entry with `halo` in `data.rows` in each `result.json`. The relay pulse arrives exactly 77 physics ticks after release. The first corresponding image can contain a later tick when one draw covers two physics updates. The logged interval ends at the post-draw callback.

The overlap should attenuate the hot halo to 0.25. Low keeps the contact mesh with no positional pulse light. Medium uses the light when flashes are enabled. In quiet mode the material's flash weight is zero and there is no local light to attenuate. The neutral halo multiplier remains one. The check also verifies the light deadline, the return to a neutral halo and the retirement of the reusable slot.

## Desktop checks

The early scratch client `crossFirst` ended 0.88 seconds after the pulse and failed the retirement check. The effect holds debris for 1.5 seconds. The final observer stays until 183 physics ticks after release and checks the short light and halo clocks separately. No lifetime was shortened. The stationary Belfry sample `crossFirstBell` failed because the initial room contained no enemies. The final pilot enters the gallery before starting the cast. Both failed samples are excluded.

The timing passes used fresh serial processes on Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility. Each passed 22 checks. The first four are the same Foundry route. The lamp landed within 6 cm of the other landings, each scan marked one target among eight live enemies and all four retained the deck contact. The Belfry cast encountered two enemies and marked neither. These are separate rooms and quality settings. Only Foundry has a pulse-alone timing control in this pass.

| Folder in `tmp/seven/day24` | Condition | Halo | Positional light | Post-draw interval, ms | Inside draw, ms |
| --- | --- | ---: | --- | ---: | ---: |
| `crossValveA` | Foundry, fracture before | 0.25 | off | 47.83 | 15.38 |
| `crossValveB` | Foundry, fracture after | 0.25 | off | 45.59 | 14.67 |
| `crossValveC` | Foundry, pulse alone | 1.00 | off | 34.99 | 8.64 |
| `crossValveD` | Foundry, fracture before, quiet | 1.00 | off | 37.83 | 7.69 |
| `crossGalleryA` | Belfry, fracture after | 0.25 | on | 29.15 | 15.55 |

The Foundry overlap intervals were 10.60 and 12.84 ms longer than the single pulse-alone sample. This small study tests the event order, light budget and cleanup. It does not establish stable pacing or phone performance. Retest those intervals in separate processes before changing the effects.

Separate readback runs in `crossValveLook` and `crossBellLook` saved five images each and passed 27 checks per client. Exclude these runs from all timing comparisons. The local observer `tmp/seven/day24/cross_image.gd` takes the image immediately after the measured callback on draws 0, 1, 3, 8 and 16 of the pulse. In Foundry the left-hand fracture and the two loss numbers read separately in `shown_00.png` and `shown_01.png`. The directional mark has faded by `shown_03.png`. The far landing does not read clearly from this angle. A pillar occupies the line of sight and the first-person model covers the lower right. The active mesh and successful scan cannot demonstrate visible return pixels. Check the segment to the landing and repeat from an unobstructed angle with matched controls.

## Follow-up

At Gallery Mouth the initial cast bounced to (14.43, 0.08, 40.72), to the left of the camera and below the visible area. In `crossBellLook` the directional split is visible in the first two samples, the plume brushes the lower left in the second sample and the numbers have faded by the last sample. There is no evidence of a visible centre in that view. In Foundry, `arcShotMill` and the [paired views](day_pier.md) identify the player model as the main obstruction at the original landing.

The following independent desktop samples are from before the reflection change. All six used the same conditions as above, one client at a time. Each passed 22 checks. The first number is the interval containing the pulse in milliseconds. The second is the pre-draw through post-draw portion.

| Folder prefix | Alone (`None`) | Before (`First`) | After (`Last`) |
| --- | ---: | ---: | ---: |
| `arcBell` · Belfry medium, 60 Hz | 16.63 / 8.39 | 26.67 / 15.02 | 29.36 / 17.66 |
| `arcMill` · Foundry low, 30 Hz | 35.90 / 7.58 | 51.15 / 17.90 | 50.08 / 18.31 |

The combined event still costs more. A test exposing the idle red edge during the fourth opaque title draw failed to improve it reliably. `arcPreMill` and `arcPreLast` took 50.35 and 50.16 ms on the pulse. Moving the visibility change one callback earlier yielded 49.13 versus 48.97 ms in `arcEdgeFirst` and `arcEdgeOff`. In `arcEdgeBell` and `arcEdgeBellOff` the intervals were 27.63 and 22.05 ms. No edge warm-up was retained. These visibility trials do not isolate a single GPU cost. A shader or pipeline compile remains unproven.

## After the taller reflection

The desktop runs below repeat the 30 Hz low Foundry and 60 Hz medium Belfry cases using the [new wall response](day_pier.md) at `ab008449`. The clocks ran continuously with no image reads. Each of the six clients passed 22 checks. Times are in milliseconds. Peak includes the pulse draw and two neighbouring draws on either side. The simulation emitted every scan on tick 77. The displayed tick can be 78 at 30 Hz.

| Folder | Room and order | Displayed tick | Interval | Inside draw | Peak |
| --- | --- | ---: | ---: | ---: | ---: |
| `pierAloneBell` | Belfry, alone | 77 | 17.91 | 8.03 | 17.91 |
| `pierEarlyBell` | Belfry, loss before | 77 | 20.78 | 12.80 | 20.78 |
| `pierTimeBell` | Belfry, loss after | 77 | 22.19 | 12.91 | 22.19 |
| `pierAloneMill` | Foundry, alone | 78 | 33.14 | 5.27 | 38.01 |
| `pierTimeMill` | Foundry, loss before | 78 | 50.17 | 19.82 | 50.17 |
| `pierLateMill` | Foundry, loss after | 78 | 51.59 | 19.25 | 51.59 |

The overlap still needs work, especially in Foundry. These are single samples of a whole encounter. The timing differences do not isolate the cost of the wall shader. Keep the taller return for visibility and use the same approach to separate the first damage response from the pulse.
